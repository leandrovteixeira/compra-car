import { NextResponse } from 'next/server';
import { safeAgentSourceUrl, reconciledReviewPresentation } from '@compra-car/core/agent-platform';
import { suggestVocabularyMatches27 } from '@compra-car/core/agents';
import { loadAgentFinding } from '@/application/admin/agent-platform';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import {
  PriceFindingReviewSupabaseAdapter,
  ActionableReviewSupabaseAdapter,
} from '@compra-car/adapter-supabase';

/** On-demand detail only; no mutations and no service-role credential in browser. */
export async function GET(
  _request: Request,
  { params }: { readonly params: Promise<{ id: string }> },
) {
  const { id } = await params;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu.test(id))
    return NextResponse.json({ error: 'ID_INVALIDO' }, { status: 400 });
  // loadAgentFinding enforces admin authorization and executes on the server.
  const detail = await loadAgentFinding(id);
  if (!detail) return NextResponse.json({ error: 'NAO_ENCONTRADO' }, { status: 404 });
  const priceReview =
    detail.run.agentType === 'PRICE_INTELLIGENCE' &&
    ['NEW_PRICE', 'PRICE_CHANGE'].includes(detail.finding.findingType)
      ? ((
          await new PriceFindingReviewSupabaseAdapter(createPrivilegedAdminClient()).resolve([
            detail.finding,
          ])
        ).get(id) ?? null)
      : null;
  const contracts = await new ActionableReviewSupabaseAdapter(
    createPrivilegedAdminClient(),
  ).resolve([{ kind: 'FINDING', id }]);
  const current = reconciledReviewPresentation(contracts.get('FINDING:' + id));
  let canonicalOptions: {
    id: number;
    code: string;
    label: string;
    type: string;
    group: string;
    unit: string | null;
  }[] = [];
  let specReviewHints: {
    code: string;
    label: string;
    score: number;
    reasons: readonly string[];
  }[] = [];
  let semanticSuggestions: { version: string; action: string; codes: string[] } | null = null;
  let existingMmvOptions: { id: string; label: string }[] = [];
  if (
    detail.run.agentType === 'MMV_DISCOVERY' ||
    detail.finding.findingType === 'POSSIBLE_NEW_MMV' ||
    detail.finding.findingType === 'PRODUCT_YEAR_CONFLICT'
  ) {
    const subject = detail.finding.subject;
    const brand = typeof subject.brand === 'string' ? subject.brand : '';
    const model = typeof subject.model === 'string' ? subject.model : '';
    if (brand && model) {
      const { data: found, error: lookupError } = await createPrivilegedAdminClient()
        .from('catalog_mmvs')
        .select('id,brand,model,official_version_label,powertrain_label')
        .eq('market', 'BR')
        .eq('status', 'ACTIVE')
        .eq('brand', brand)
        .eq('model', model)
        .limit(100);
      if (!lookupError && found)
        existingMmvOptions = found.map((row) => ({
          id: String(row.id),
          label: [row.brand, row.model, row.official_version_label, row.powertrain_label]
            .filter(Boolean)
            .join(' · '),
        }));
    }
  }

  if (detail.run.agentType === 'SPEC_INTELLIGENCE') {
    const { data: hint } = await createPrivilegedAdminClient()
      .from('agent_finding_semantic_hints')
      .select('algorithm_version,suggested_action,candidate_codes')
      .eq('finding_id', id)
      .order('generated_at', { ascending: false })
      .limit(1)
      .maybeSingle();
    if (hint && Array.isArray(hint.candidate_codes)) {
      const originalLabel = detail.finding.proposal?.sourceLabel;
      semanticSuggestions = {
        version: String(hint.algorithm_version),
        action: String(hint.suggested_action),
        codes: hint.candidate_codes.filter(
          (x: unknown): x is string =>
            typeof x === 'string' &&
            !(
              x === 'EX_0003' &&
              typeof originalLabel === 'string' &&
              /largura.*sem espelhos/iu.test(originalLabel)
            ),
        ),
      };
    }
  }
  if (detail.run.agentType === 'SPEC_INTELLIGENCE') {
    const kind = detail.finding.proposal?.kind;
    if (kind === 'binary' || kind === 'numeric' || kind === 'scale') {
      const { data: catalog, error } = await createPrivilegedAdminClient()
        .from('specs')
        .select('id,code,display_pt,detail_pt,detail,type,group_name_pt,group_name,unit')
        .eq('type', kind)
        .eq('is_active', true)
        .order('code')
        .limit(600);
      if (error || !catalog)
        return NextResponse.json({ error: 'SPEC_CATALOG_UNAVAILABLE' }, { status: 503 });
      canonicalOptions = catalog.map((c) => ({
        id: Number(c.id),
        code: String(c.code),
        // Some legacy spec labels collide; the English technical definition
        // disambiguates car body width from tire section width.
        label:
          c.code === 'DM_0002'
            ? 'Largura da carroceria / veículo (mm)'
            : c.code === 'EX_0003'
              ? 'Largura dos pneus (mm)'
              : String(c.display_pt ?? c.detail_pt ?? c.detail ?? c.code),
        group: String(c.group_name_pt ?? c.group_name ?? ''),
        type: String(c.type),
        unit: typeof c.unit === 'string' ? c.unit : null,
      }));
      const sourceLabel = detail.finding.proposal?.sourceLabel;
      const rawLabel = detail.finding.proposal?.rawLabel;
      const unit = detail.finding.proposal?.observedUnit;
      if (typeof sourceLabel === 'string' && sourceLabel.trim()) {
        specReviewHints = [
          ...suggestVocabularyMatches27({
            label: sourceLabel,
            rawLabel: typeof rawLabel === 'string' ? rawLabel : undefined,
            kind,
            unit: typeof unit === 'string' ? unit : null,
            catalog: canonicalOptions.map((option) => ({
              code: option.code,
              label: option.label,
              kind,
              unit: option.unit,
            })),
            limit: 5,
          }),
        ];
      }
      // A body-width measurement must never recommend the tire-width spec.
      // This is a UI review hint, not a canonical data mutation.
      if (typeof sourceLabel === 'string' && /largura.*sem espelhos/iu.test(sourceLabel)) {
        specReviewHints = specReviewHints.filter((h) => h.code !== 'EX_0003');
      }
    }
  }
  let verifiedConfiguratorAliasSpecId: number | null = null;
  const candidateCodes = detail.finding.proposal?.candidateCodes;
  if (
    detail.run.runMode === 'OPERATOR_DOCUMENT_CONFIGURATOR_REVIEW' &&
    Array.isArray(candidateCodes) &&
    candidateCodes.length === 1 &&
    candidateCodes[0] === 'SF_0023'
  ) {
    const target = canonicalOptions.find(
      (option) => option.code === candidateCodes[0] && option.type === 'binary',
    );
    if (target) {
      const { data: eligible } = await createPrivilegedAdminClient().rpc(
        's27_configurator_alias_can_learn',
        {
          p_finding: detail.finding.id,
          p_spec: target.id,
        },
      );
      if (eligible === true) verifiedConfiguratorAliasSpecId = target.id;
    }
  }
  const { error: extractionStorageError } =
    process.env.APP_ENV === 'qa' && detail.run.agentType === 'SPEC_INTELLIGENCE'
      ? await createPrivilegedAdminClient().from('spec_extraction_rules').select('id').limit(0)
      : { error: true };
  return NextResponse.json(
    {
      findingId: detail.finding.id,
      priceReview,
      canonicalOptions,
      specReviewHints,
      semanticSuggestions,
      existingMmvOptions,
      // Capability follows the current shared proof contract; SQL still validates every decision.
      aliasTeachingAvailable:
        detail.run.agentType === 'SPEC_INTELLIGENCE' &&
        current.contract?.actions.includes('CANONICALIZE_SPEC') === true &&
        detail.finding.findingType === 'UNMATCHED_SPEC' &&
        ['SPEC_NEW', 'SPEC_AMBIGUOUS'].includes(String(detail.finding.proposal?.action ?? '')) &&
        detail.finding.proposal?.reviewOnly === true,
      title: detail.finding.title,
      summary: current.recommendation,
      reviewContract: current.contract,
      sourceAgent: detail.run.agentType,
      sourceRunMode: detail.run.runMode,
      verifiedConfiguratorAliasSpecId,
      subject: priceReview?.identity
        ? {
            ...detail.finding.subject,
            brand: priceReview.identity.brand,
            model: priceReview.identity.model,
            officialVersionLabel: priceReview.identity.version,
            modelYear: priceReview.identity.modelYear,
          }
        : detail.finding.subject,
      proposal: detail.finding.proposal,
      reasonCode: current.reasonCode,
      evidenceAssessment: current.evidenceAssessment,
      technicalPayload: {
        ...detail.finding.payload,
        reasonCode: current.reasonCode,
        evidenceAssessment: current.evidenceAssessment,
        extractionLearningAvailable: !extractionStorageError,
      },
      evidence: detail.evidence.slice(0, 50).map((e) => ({
        title: e.title,
        excerpt: e.excerpt,
        sourceType: e.sourceType,
        url: safeAgentSourceUrl(e.sourceUrl),
        capturedAt: e.capturedAt,
      })),
      history: detail.reviews.map((review) => ({
        decision: review.decision,
        note: review.note,
        at: review.createdAt,
      })),
    },
    { headers: { 'Cache-Control': 'private, no-store' } },
  );
}
