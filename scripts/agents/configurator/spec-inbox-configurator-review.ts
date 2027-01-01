import { createHash, randomUUID } from 'node:crypto';
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import { AgentPlatformSupabaseAdapter } from '@compra-car/adapter-supabase';
import type { AgentObject, AgentRunBundle } from '@compra-car/core/agent-platform';
import {
  previewInboxSpecWithConfigurator,
  type SpecInboxConfiguratorSnapshot,
} from './spec-inbox-configurator-preview';
import { semanticKey } from './configurator-semantic-rules';
import type { SpecExtractionRule27 } from '@compra-car/core/agents';
import { replayVerifiedExcerpt } from '../spec-extraction-replay';

export type SpecConfiguratorReviewInput = {
  productId: number;
  mmvId: string;
  pdfRunId: string;
  validationRunId: string;
  capture: unknown;
};

type Preview = ReturnType<typeof previewInboxSpecWithConfigurator>;
type PriorFinding = {
  proposal: {
    candidateCodes?: string[];
    rawValue?: string;
    kind?: string;
    inputUnit?: string | null;
  } | null;
};
const hash = (value: string) => createHash('sha256').update(value).digest('hex');
const valueKey = (value: unknown, kind: string | undefined) => {
  const raw = String(value ?? '').trim();
  return kind === 'numeric' && /^\d+(?:[.,]\d+)?$/u.test(raw)
    ? String(Number(raw.replace(',', '.')))
    : semanticKey(raw);
};
const unitKey = (unit?: string | null) =>
  /^(?:in|inch|polegadas?)$/iu.test(unit ?? '')
    ? 'inch'
    : /^(?:unit|unidade|marchas)$/iu.test(unit ?? '')
      ? 'unit'
      : (unit ?? '').toLowerCase();

export function selectConfiguratorDocumentRows<
  T extends {
    run_id: string;
    proposal?: { sourceLabel?: string } | null;
  },
>(rows: readonly T[], runIds: readonly string[], evidenceOnly: boolean): readonly T[] {
  if (evidenceOnly)
    return rows.filter(
      (row) => row.run_id === runIds[0] && typeof row.proposal?.sourceLabel === 'string',
    );
  const byLabel = new Map<string, T>();
  for (const runId of runIds)
    for (const row of rows.filter((f) => f.run_id === runId)) {
      const label = row.proposal?.sourceLabel;
      if (typeof label === 'string') byLabel.set(label, row);
    }
  return [...byLabel.values()];
}

export function configuratorReviewSourceUrl(
  capturePageUrl: string,
  equipmentSourceUrl: string | null,
  configuredUrl: string,
  versionCode: string,
  modelYear: number,
): string {
  const capture = new URL(capturePageUrl);
  const configured = new URL(configuredUrl);
  if (
    capture.protocol !== 'https:' ||
    capture.origin !== configured.origin ||
    capture.pathname !== configured.pathname
  )
    throw Error('SPEC_INBOX_CONFIGURATOR_SOURCE_INVALID');
  if (capture.searchParams.get('mvs') === versionCode) return capturePageUrl;
  // A trim click can update the equipment list without changing the address bar.
  // Only use the version deep link when the captured equipment request proves it.
  const equipment = equipmentSourceUrl ? new URL(equipmentSourceUrl) : null;
  if (
    equipment?.protocol !== 'https:' ||
    equipment.searchParams.get('mvsCode') !== versionCode ||
    equipment.searchParams.get('year') !== String(modelYear) ||
    configured.searchParams.get('mvs') !== versionCode ||
    configured.searchParams.get('year') !== String(modelYear)
  )
    throw Error('SPEC_INBOX_CONFIGURATOR_SOURCE_INVALID');
  return configuredUrl;
}

export function selectConfiguratorReviewProposals(
  preview: Preview,
  previous: readonly PriorFinding[],
) {
  const prior = new Set(
    previous.flatMap(({ proposal }) =>
      proposal?.candidateCodes?.length === 1
        ? [
            JSON.stringify([
              proposal.candidateCodes[0],
              proposal.kind,
              valueKey(proposal.rawValue, proposal.kind),
              unitKey(proposal.inputUnit),
            ]),
          ]
        : [],
    ),
  );
  const seen = new Set<string>();
  return preview.equipment.flatMap((row) =>
    row.evidence.availability === 'STD'
      ? row.proposals.flatMap((proposal) => {
          if (!proposal.spec || proposal.conflict || proposal.value === undefined) return [];
          const { code, kind } = proposal.spec;
          const unit = proposal.spec.unit ?? null;
          const key = JSON.stringify([code, kind, valueKey(proposal.value, kind), unitKey(unit)]);
          if (prior.has(key) || seen.has(key)) return [];
          seen.add(key);
          return [{ row, proposal, code, kind, unit, key }];
        })
      : [],
  );
}

export async function runSpecInboxConfiguratorReview(input: {
  db: ReturnType<typeof createLegacySupabaseClient>;
  jobId: string;
  createdAt: string;
  brand: string;
  source: SpecConfiguratorReviewInput;
}) {
  const { db, source } = input;
  const { data: product, error: productError } = await db
    .from('products')
    .select('id,brand,model,version,model_year,mmv_id')
    .eq('id', source.productId)
    .single();
  if (productError || !product || product.brand !== input.brand || product.mmv_id !== source.mmvId)
    throw Error('SPEC_INBOX_CONFIGURATOR_TARGET_INVALID');
  const runIds = [source.pdfRunId, source.validationRunId];
  const [runs, prior, specs, aliases] = await Promise.all([
    db.from('agent_runs').select('id,input,summary,status').in('id', runIds),
    db
      .from('agent_findings')
      .select('id,run_id,proposal,payload,subject')
      .contains('subject', { productId: source.productId })
      .limit(1000),
    db
      .from('specs')
      .select('id,code,type,unit,display_pt,detail,detail_pt,commercial_category,group_name')
      .eq('is_active', true)
      .limit(1000),
    db
      .from('spec_field_aliases')
      .select('alias,target_spec_id,value_type,locale,source_context_key,status')
      .eq('status', 'CONFIRMED')
      .eq('locale', 'pt-BR')
      .limit(1000),
  ]);
  if (runs.error || prior.error || specs.error || aliases.error || !specs.data?.length)
    throw Error('SPEC_INBOX_CONFIGURATOR_INPUT_UNAVAILABLE');
  const document = runs.data?.find((r) => r.id === source.pdfRunId);
  const validation = runs.data?.find((r) => r.id === source.validationRunId);
  const pdfUrl = validation?.input?.officialPdfUrl;
  const configUrl = validation?.input?.configuratorUrl;
  if (
    !document ||
    !validation ||
    document.status !== 'COMPLETED' ||
    validation.status !== 'COMPLETED' ||
    validation.input?.baselineRunId !== document.id ||
    document.input?.sourceSha256 !== validation.input?.sourceSha256 ||
    !runs.data?.every(
      (r) => r.input?.productId === source.productId && r.input?.modelYear === product.model_year,
    ) ||
    typeof pdfUrl !== 'string' ||
    typeof configUrl !== 'string'
  )
    throw Error('SPEC_INBOX_CONFIGURATOR_PDF_SCOPE_INVALID');
  const manufacturerVersionCode = new URL(configUrl).searchParams.get('mvs') ?? '';
  const earlier = prior.data ?? [];
  const evidenceOnly =
    validation.summary?.baselineExtractedClaims !== undefined &&
    validation.summary?.correctedClaims === 0 &&
    validation.summary?.addedClaims === 0;
  const documentRows = selectConfiguratorDocumentRows(earlier, runIds, evidenceOnly);
  if (documentRows.length !== validation.summary?.extractedClaims)
    throw Error('SPEC_INBOX_CONFIGURATOR_PDF_CLAIMS_INVALID');
  const bySpec = new Map(specs.data.map((row) => [row.id, row]));
  const snapshot: SpecInboxConfiguratorSnapshot = {
    target: {
      productId: String(product.id),
      brand: product.brand,
      model: product.model,
      version: product.version,
      modelYear: product.model_year,
    },
    manufacturerVersionCode,
    catalog: specs.data.map((row) => ({
      code: row.code,
      kind: row.type,
      label: row.display_pt ?? row.detail_pt ?? row.detail,
      category: row.commercial_category ?? row.group_name ?? '',
      unit: row.unit ?? undefined,
      scaleOption: row.type === 'scale' ? (row.detail_pt ?? row.detail) : undefined,
    })),
    aliases: (aliases.data ?? []).flatMap((alias) => {
      const spec = bySpec.get(alias.target_spec_id);
      return spec &&
        alias.source_context_key?.toUpperCase() === 'GLOBAL' &&
        spec.type === alias.value_type
        ? [
            {
              label: alias.alias,
              code: spec.code,
              kind: spec.type,
              locale: 'pt-BR',
              scope: 'GLOBAL',
              status: 'CONFIRMED',
            },
          ]
        : [];
    }),
    pdf: {
      runId: validation.id,
      sourceUrl: pdfUrl,
      documentSha256: document.input.sourceSha256,
      claims: documentRows.map((row, i) => ({
        ordinal: i + 1,
        label: row.proposal.sourceLabel,
        page: row.proposal.sourcePage,
        kind: row.proposal.kind,
        rawValue: row.proposal.rawValue,
        unit: row.proposal.inputUnit,
        sourceExcerpt: row.payload.sourceExcerpt,
      })),
    },
  };
  const preview = previewInboxSpecWithConfigurator(source.capture, snapshot);
  const sourceHost = new URL(configUrl).hostname;
  if (preview.equipment.some((row) => new URL(row.evidence.sourceUrl).hostname !== sourceHost))
    throw Error('SPEC_INBOX_CONFIGURATOR_SOURCE_INVALID');
  const learned = await db
    .from('spec_extraction_rules')
    .select('id,rule,revision')
    .eq('brand', product.brand)
    .eq('method', 'HTML_CAPTURE')
    .order('revision', { ascending: false });
  if (learned.error && !['42P01', 'PGRST205'].includes(learned.error.code))
    throw Error('SPEC_EXTRACTION_RULES_UNAVAILABLE');
  const rules = (learned.data ?? []).map(
    (row) => ({ ...row.rule, decisionId: row.id }) as SpecExtractionRule27,
  );
  for (const row of preview.equipment) {
    const proposals = replayVerifiedExcerpt(rules, {
      method: 'HTML_CAPTURE',
      structure: 'configurator-full-capture-v1',
      sha256: hash(
        JSON.stringify([
          row.evidence.sourceUrl,
          row.rawLabel,
          manufacturerVersionCode,
          product.model_year,
        ]),
      ),
      url: row.evidence.sourceUrl,
      locator: 'equipamentos de série',
      excerpt: row.rawLabel,
      standard: row.evidence.availability === 'STD',
    });
    for (const proposal of proposals) {
      const spec = snapshot.catalog.find(
        (item) =>
          item.code === proposal.code &&
          item.kind === proposal.kind &&
          (item.unit ?? null) === proposal.unit,
      );
      if (
        !spec ||
        row.proposals.some((item) => item.conflict || item.spec?.code === proposal.code) ||
        (spec.kind === 'scale' &&
          semanticKey(spec.scaleOption ?? '') !== semanticKey(proposal.rawValue))
      )
        continue;
      row.proposals.push({
        basis: 'SEMANTIC',
        label: spec.label,
        spec,
        kind: spec.kind,
        value: proposal.rawValue,
        unit: spec.unit,
        rationale: 'Regra de extração aprovada ' + proposal.extractionDecisionId,
      });
    }
  }
  const now = new Date().toISOString();
  const selected = selectConfiguratorReviewProposals(preview, earlier);
  const findings: AgentRunBundle['findings'] = selected.map(
    ({ row, proposal, code, kind, unit, key }) => {
      const id = randomUUID();
      const reviewUrl = configuratorReviewSourceUrl(
        row.evidence.sourceUrl,
        row.equipmentSourceUrl,
        configUrl,
        manufacturerVersionCode,
        product.model_year,
      );
      const rawValue = String(proposal.value);
      const makeEvidence = (
        url: string,
        excerpt: string,
        sourceType: string,
        capturedAt: string,
      ) => ({
        id: randomUUID(),
        findingId: id,
        sourceType,
        sourceUrl: url,
        sourceDomain: new URL(url).hostname,
        title: row.rawLabel.slice(0, 500),
        excerpt: excerpt.slice(0, 500),
        evidenceFingerprint: hash(JSON.stringify([url, excerpt, code])),
        metadata: {
          productId: source.productId,
          mmvId: source.mmvId,
          modelYear: product.model_year,
          manufacturerVersionCode,
          availability: row.evidence.availability,
        } as AgentObject,
        capturedAt,
        createdAt: now,
      });
      const pdf = preview.pdf.find((claim) => claim.candidateCodes.includes(code));
      const alias = preview.aliasProposals.find(
        (a) => a.code === code && a.rawLabel === row.rawLabel,
      );
      return {
        finding: {
          id,
          runId: input.jobId,
          findingType: 'UNMATCHED_SPEC',
          fingerprint: hash(key),
          subjectKey: JSON.stringify(['BR', source.productId, product.model_year, code]),
          title: (product.brand + ' ' + product.model + ' · ' + proposal.label).slice(0, 500),
          summary: 'Proposta do configurador oficial para revisão no catálogo',
          confidence: null,
          requiresReview: true,
          subject: {
            productId: source.productId,
            brand: product.brand,
            model: product.model,
            officialVersionLabel: product.version,
            modelYear: product.model_year,
            mmvId: source.mmvId,
          },
          proposal: {
            action: 'SPEC_AMBIGUOUS',
            reviewOnly: true,
            sourceLabel: proposal.label,
            rawValue,
            inputUnit: unit,
            kind,
            candidateCodes: [code],
          },
          payload: {
            reasonCode: 'SPEC_AMBIGUOUS',
            sourceUrl: reviewUrl,
            capturePageUrl: row.evidence.sourceUrl,
            sourceExcerpt: row.rawLabel,
            availability: 'STD',
            equipmentSourceUrl: row.equipmentSourceUrl,
            pdfRunId: validation.id,
            aliasProposal: alias?.rawLabel ?? null,
            extractionRuleId:
              'rationale' in proposal &&
              proposal.rationale.startsWith('Regra de extração aprovada ')
                ? (proposal.rationale.split(' ').at(-1) ?? null)
                : null,
            canonicalWrites: false,
            productSpecWrites: false,
          },
          createdAt: now,
          updatedAt: now,
        },
        evidence: [
          makeEvidence(
            reviewUrl,
            row.evidence.evidenceText,
            'OFFICIAL_HTML',
            row.evidence.observedAt,
          ),
          ...(pdf ? [makeEvidence(pdf.sourceUrl, pdf.sourceExcerpt, 'OFFICIAL_PDF', now)] : []),
        ],
      };
    },
  );
  const run: AgentRunBundle['run'] = {
    id: input.jobId,
    agentType: 'SPEC_INTELLIGENCE',
    status: 'COMPLETED',
    market: 'BR',
    brand: product.brand,
    provider: 'deterministic',
    runMode: 'OPERATOR_DOCUMENT_CONFIGURATOR_REVIEW',
    schemaVersion: 'SPEC-CONFIG-INBOX.1',
    startedAt: input.createdAt,
    completedAt: now,
    input: {
      productId: source.productId,
      mmvId: source.mmvId,
      modelYear: product.model_year,
      pdfRunId: document.id,
      validationRunId: validation.id,
    },
    summary: {
      ...preview.summary,
      pdfBaselineObservations: document.summary?.extractedClaims ?? preview.summary.pdfObservations,
      pdfApprovedAliasMatches: document.summary?.approvedAliasMatches ?? 0,
      reviewFindings: findings.length,
      skippedExistingOrRepeated: preview.summary.configuratorSuggestions - findings.length,
      conditionalEquipmentEvidence: preview.equipment
        .filter((row) => row.evidence.availability !== 'STD')
        .map((row) => ({
          label: row.rawLabel,
          availability: row.evidence.availability,
          url: row.evidence.sourceUrl,
          equipmentSourceUrl: row.equipmentSourceUrl,
          observedAt: row.evidence.observedAt,
        })),
      aiCalls: 0,
      canonicalWrites: false,
      productSpecWrites: false,
    },
    configSnapshot: { qaOnly: true, reviewOnly: true },
    error: null,
    sourceCommitSha: null,
    createdBy: null,
    createdAt: now,
    updatedAt: now,
  };
  await new AgentPlatformSupabaseAdapter(db).persistRunBundle({ run, findings });
  return { runId: run.id, reviewFindings: findings.length };
}
