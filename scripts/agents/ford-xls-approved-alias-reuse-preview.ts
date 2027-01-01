/** S27E: live QA proof of approved-alias reuse, no canonical writes.
 * Uses already validated Ford source fusion and immutable provenance.
 */
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import {
  planApprovedSpecAliasReuse27,
  type ApprovedScopedSpecAlias27,
  type ReusableSpecValue27,
  type ReusableCanonicalSpec27,
  type GuardedFordProposal27,
} from '@compra-car/core/agents';
type Db = ReturnType<typeof createLegacySupabaseClient>;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu;
export async function runFordXlsAliasReusePreview27(input: {
  db: Db;
  jobId: string;
  createdAt: string;
  productId: number;
  fusionRunId: string;
}): Promise<{ runId: string; eligible: number; alreadyApplied: number; reviewRequired: number }> {
  if (!uuid.test(input.jobId) || !uuid.test(input.fusionRunId) || input.productId !== 1236)
    throw new Error('S27E_ALIAS_REUSE_QA_SCOPE_INVALID');
  const { data: source, error: sourceError } = await input.db
    .from('agent_runs')
    .select('id,run_mode,status,market,brand,input,summary')
    .eq('id', input.fusionRunId)
    .maybeSingle();
  if (
    sourceError ||
    !source ||
    source.status !== 'COMPLETED' ||
    source.run_mode !== 'SOURCE_FUSION_REVIEW_ONLY' ||
    source.brand !== 'Ford' ||
    source.market !== 'BR' ||
    source.summary?.sourceQualityGate !== 'S27D_FORD_V1' ||
    source.summary?.htmlEvidenceMode !== 'LIVE_HTML' ||
    Number(source.input?.targetProductId) !== 1236 ||
    !Array.isArray(source.summary?.proposals) ||
    source.summary.proposals.length !== 107
  )
    throw new Error('S27E_ALIAS_REUSE_SOURCE_UNVERIFIED');
  const { data: product, error: productError } = await input.db
    .from('products')
    .select('id,brand,model,version,model_year,mmv_id')
    .eq('id', input.productId)
    .maybeSingle();
  if (
    productError ||
    !product ||
    product.brand !== 'Ford' ||
    product.model !== 'Ranger' ||
    product.version !== 'XLS 3.0 4x4 V6' ||
    Number(product.model_year) !== 2027 ||
    !product.mmv_id
  )
    throw new Error('S27E_ALIAS_REUSE_TARGET_UNVERIFIED');
  const { data: specRows, error: specError } = await input.db
    .from('specs')
    .select(
      'id,type,unit,spec_set,is_active,display_pt,detail_pt,detail,display_unit_pt,display_multiplier',
    )
    .eq('is_active', true)
    .limit(2000);
  if (specError || !specRows) throw new Error('S27E_ALIAS_REUSE_CATALOG_UNAVAILABLE');
  const catalog: ReusableCanonicalSpec27[] = specRows.map((s) => ({
    id: Number(s.id),
    kind: s.type,
    unit: s.unit ?? null,
    active: !!s.is_active,
    categoryKey: String(s.spec_set ?? ''),
    label: String(s.display_pt ?? s.detail_pt ?? s.detail ?? ''),
    displayUnit: typeof s.display_unit_pt === 'string' ? s.display_unit_pt : null,
    displayMultiplier: Number(s.display_multiplier),
  }));
  const { data: aliasRows, error: aliasError } = await input.db
    .from('spec_field_aliases')
    .select(
      'id,alias,locale,category_key,source_context_key,value_type,status,target_spec_id,decision_event_id',
    )
    .eq('locale', 'pt-BR')
    .eq('source_context_key', 'FORD')
    .eq('status', 'CONFIRMED')
    .limit(2000);
  if (aliasError || !aliasRows) throw new Error('S27E_ALIAS_REUSE_ALIASES_UNAVAILABLE');
  const aliases: ApprovedScopedSpecAlias27[] = aliasRows
    .filter((a) => Number.isSafeInteger(Number(a.target_spec_id)) && Number(a.target_spec_id) > 0)
    .map((a) => ({
      id: String(a.id),
      label: String(a.alias),
      locale: String(a.locale),
      categoryKey: String(a.category_key),
      contextKey: String(a.source_context_key),
      kind: a.value_type,
      status: a.status,
      targetSpecId: Number(a.target_spec_id),
      decisionId: String(a.decision_event_id),
    }));
  const { data: selections, error: selectionError } = await input.db
    .from('agent_spec_selected_values')
    .select('product_id,model_year,spec_id')
    .eq('product_id', 1236)
    .eq('model_year', 2027);
  if (selectionError || !selections) throw new Error('S27E_ALIAS_REUSE_SELECTIONS_UNAVAILABLE');
  const proposals = source.summary.proposals as GuardedFordProposal27[];
  const observations: ReusableSpecValue27[] = proposals.map((p, i) => {
    const numeric = p.value !== null && /^-?\d+(?:[.,]\d+)?$/u.test(p.value);
    const kind =
      p.value !== null
        ? numeric
          ? ('numeric' as const)
          : ('scale' as const)
        : ('binary' as const);
    const pdf = p.evidence.find((e) => e.scope === 'XLS_MATRIX_CELL');
    const html = p.evidence.find((e) => e.scope === 'XLS_MY2027_PAGE');
    return {
      productId: 1236,
      modelYear: 2027,
      brand: 'Ford',
      version: product.version,
      rawLabel: p.concept,
      kind,
      rawValue: p.value,
      unit: p.unit,
      availability: p.availability,
      sourceQuality: p.quality,
      pdfSha256: pdf?.sourceSha256 ?? '',
      htmlSha256: html?.sourceSha256 ?? '',
      sourceIdentityVerified: !!pdf && !!html && p.decision === 'REVIEW_REQUIRED',
      sourceOrdinal: i + 1,
    };
  });
  const outcome = planApprovedSpecAliasReuse27({
    observations,
    aliases,
    canonicalSpecs: catalog,
    locale: 'pt-BR',
    brand: 'Ford',
    existingSelections: selections.map((s) => ({
      productId: Number(s.product_id),
      modelYear: Number(s.model_year),
      specId: Number(s.spec_id),
    })),
  });
  const summary = {
    observedCount: outcome.length,
    autoApplyEligibleCount: outcome.filter((x) => x.decision === 'AUTO_APPLY_ELIGIBLE').length,
    alreadyAppliedCount: outcome.filter((x) => x.decision === 'SKIP_ALREADY_APPLIED').length,
    reviewRequiredCount: outcome.filter((x) => x.decision === 'REVIEW_REQUIRED').length,
    outcomes: outcome,
    sourceFusionRunId: input.fusionRunId,
    reviewOnly: true,
    noProductSpecWrites: true,
    noCatalogWrites: true,
    aiCalls: 0,
    estimatedCostUsd: 0,
  };
  const { error: writeError } = await input.db.from('agent_runs').insert({
    id: input.jobId,
    agent_type: 'SPEC_INTELLIGENCE',
    status: 'COMPLETED',
    market: 'BR',
    brand: 'Ford',
    provider: 'deterministic',
    run_mode: 'APPROVED_ALIAS_REUSE_PREVIEW_ONLY',
    schema_version: 'S27E-ALIAS-REUSE-PREVIEW.1',
    started_at: input.createdAt,
    completed_at: new Date().toISOString(),
    input: { productId: 1236, sourceFusionRunId: input.fusionRunId },
    summary,
    config_snapshot: { qaOnly: true, supervised: true, autoApplyDisabled: true },
  });
  if (writeError) throw new Error('S27E_ALIAS_REUSE_PREVIEW_PERSIST_FAILED');
  return {
    runId: input.jobId,
    eligible: summary.autoApplyEligibleCount,
    alreadyApplied: summary.alreadyAppliedCount,
    reviewRequired: summary.reviewRequiredCount,
  };
}
