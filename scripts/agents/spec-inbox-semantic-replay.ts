/** Deterministic QA-only reclassification of previously extracted document Inbox findings.
 * No LLM and no PDF processing. Keep original provenance, evidence, and review decisions.
 */
import {
  classifySupervisedSpecClaims27,
  type SupervisedSpecClaim27,
  type SupervisedSpecCatalog27,
  type SupervisedSpecAlias27,
} from '@compra-car/core/agents';
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
type DB = ReturnType<typeof createLegacySupabaseClient>;
type Json = Record<string, unknown>;
const obj = (v: unknown): v is Json => !!v && typeof v === 'object' && !Array.isArray(v);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu;
const sha = /^[a-f0-9]{64}$/u;
export async function runInboxSemanticReplay27(input: {
  db: DB;
  runId: string;
  replayJobId: string;
  brand: string;
  now?: string;
}): Promise<{
  runId: string;
  updated: number;
  skippedReviewed: number;
  candidates: number;
  stillNew: number;
  ambiguous: number;
}> {
  if (!UUID.test(input.runId) || !UUID.test(input.replayJobId) || !input.brand.trim())
    throw Error('SPEC_REPLAY_INPUT_INVALID');
  const { db } = input;
  const { data: source, error: sourceErr } = await db
    .from('agent_runs')
    .select('id,agent_type,run_mode,status,market,brand,input,summary')
    .eq('id', input.runId)
    .maybeSingle();
  const runInput = obj(source?.input) ? source.input : {};
  if (
    sourceErr ||
    !source ||
    source.agent_type !== 'SPEC_INTELLIGENCE' ||
    source.run_mode !== 'OPERATOR_DOCUMENT_INBOX_REVIEW' ||
    source.status !== 'COMPLETED' ||
    source.market !== 'BR' ||
    source.brand !== input.brand ||
    !sha.test(String(runInput.sourceSha256 ?? ''))
  )
    throw Error('SPEC_REPLAY_SOURCE_NOT_VERIFIED');
  const { data: rows, error: rowsErr } = await db
    .from('agent_findings')
    .select('id,proposal,payload,subject')
    .eq('run_id', input.runId)
    .limit(500);
  if (rowsErr || !rows || rows.length < 1 || rows.length > 180)
    throw Error('SPEC_REPLAY_FINDINGS_INVALID');
  const ids = rows.map((x) => String(x.id));
  const { data: reviews, error: reviewsErr } = await db
    .from('agent_reviews')
    .select('finding_id')
    .in('finding_id', ids);
  if (reviewsErr) throw Error('SPEC_REPLAY_REVIEWS_UNAVAILABLE');
  const reviewed = new Set((reviews ?? []).map((x) => String(x.finding_id)));
  const { data: rawCatalog, error: catalogErr } = await db
    .from('specs')
    .select('id,code,type,display_pt,detail_pt,detail,unit')
    .eq('is_active', true)
    .limit(2000);
  if (catalogErr || !rawCatalog?.length) throw Error('SPEC_REPLAY_CATALOG_UNAVAILABLE');
  const catalog: SupervisedSpecCatalog27[] = rawCatalog.map((x) => ({
    id: String(x.id),
    code: String(x.code),
    label: String(x.display_pt ?? x.detail_pt ?? x.detail ?? ''),
    kind: x.type,
    unit: x.unit ?? null,
  }));
  const byId = new Map(catalog.map((x) => [x.id, x]));
  const { data: rawAliases, error: aliasErr } = await db
    .from('spec_field_aliases')
    .select('alias,target_spec_id,value_type,locale,source_context_key,status')
    .eq('locale', 'pt-BR')
    .eq('status', 'CONFIRMED')
    .limit(2000);
  if (aliasErr) throw Error('SPEC_REPLAY_ALIASES_UNAVAILABLE');
  const aliases: SupervisedSpecAlias27[] = (rawAliases ?? []).flatMap((x) => {
    const spec = byId.get(String(x.target_spec_id));
    return spec &&
      spec.kind === x.value_type &&
      [String(input.brand).toUpperCase(), 'GLOBAL'].includes(
        String(x.source_context_key).toUpperCase(),
      )
      ? [{ label: String(x.alias), specCode: spec.code, approved: true }]
      : [];
  });
  const productId = Number(runInput.productId);
  const my = Number(runInput.modelYear);
  const { data: product, error: productErr } = await db
    .from('products')
    .select('id,brand,model,version,model_year,mmv_id')
    .eq('id', productId)
    .maybeSingle();
  if (
    productErr ||
    !product ||
    !product.mmv_id ||
    product.brand !== input.brand ||
    Number(product.model_year) !== my
  )
    throw Error('SPEC_REPLAY_TARGET_NOT_VERIFIED');
  const claims: SupervisedSpecClaim27[] = rows.map((row, i) => {
    const proposal = obj(row.proposal) ? row.proposal : {};
    const label = proposal.sourceLabel;
    const raw = proposal.rawValue;
    const kind = proposal.kind;
    const page = Number(proposal.sourcePage);
    const unit = proposal.inputUnit;
    if (
      typeof label !== 'string' ||
      typeof raw !== 'string' ||
      !['binary', 'numeric', 'scale'].includes(String(kind)) ||
      !Number.isInteger(page) ||
      page < 1 ||
      page > 500 ||
      !(unit === null || unit === undefined || typeof unit === 'string')
    )
      throw Error('SPEC_REPLAY_SOURCE_CLAIM_INVALID');
    return {
      ordinal: i + 1,
      page,
      label,
      rawLabel: label,
      rawValue: raw,
      kind: kind as SupervisedSpecClaim27['kind'],
      unit: typeof unit === 'string' ? unit : null,
    };
  });
  const classified = classifySupervisedSpecClaims27({
    brand: String(product.brand),
    model: String(product.model),
    version: String(product.version),
    modelYear: my,
    documentSha256: String(runInput.sourceSha256),
    claims,
    catalog,
    aliases,
  });
  let updated = 0,
    stillNew = 0,
    ambiguous = 0,
    candidates = 0;
  for (const [i, row] of rows.entries()) {
    const result = classified[i]!;
    if (result.status === 'SPEC_NEW') stillNew++;
    else if (result.status === 'SPEC_AMBIGUOUS') ambiguous++;
    if (result.candidateCodes.length) candidates++;
    if (reviewed.has(String(row.id))) continue;
    const proposal = obj(row.proposal) ? row.proposal : {};
    const hint = {
      finding_id: row.id,
      algorithm_version: 'S27-SEMANTIC-HINTS.1',
      replay_job_id: input.replayJobId,
      original_action: String(proposal.action ?? 'SPEC_NEW'),
      suggested_action: result.status,
      candidate_codes: [...result.candidateCodes],
      requires_review: true,
    };
    // Append only: the canonical finding and the user's reviews are immutable.
    // A repeated attempt cannot duplicate the same algorithm version.
    const { error } = await db.from('agent_finding_semantic_hints').insert(hint);
    if (error && error.code !== '23505') throw Error('SPEC_REPLAY_HINT_INSERT_FAILED');
    updated++;
  }
  const stamp = input.now ?? new Date().toISOString();
  const auditSummary = {
    sourceRunId: input.runId,
    processed: rows.length,
    recordedHints: updated,
    skippedReviewed: reviewed.size,
    withCandidates: candidates,
    stillNew,
    ambiguous,
    aiCalls: 0,
    estimatedCostUsd: 0,
    canonicalWrites: false,
  };
  const { error: auditError } = await db.from('agent_runs').insert({
    id: input.replayJobId,
    agent_type: 'SPEC_INTELLIGENCE',
    status: 'COMPLETED',
    market: 'BR',
    brand: input.brand,
    provider: 'deterministic',
    run_mode: 'OPERATOR_DOCUMENT_SEMANTIC_REPLAY',
    schema_version: 'S27-SEMANTIC-HINTS.1',
    started_at: stamp,
    completed_at: stamp,
    input: { sourceRunId: input.runId },
    summary: auditSummary,
    config_snapshot: { reviewOnly: true, source: 'EXISTING_DOCUMENT_FINDINGS' },
    created_at: stamp,
    updated_at: stamp,
  });
  if (auditError) throw Error('SPEC_REPLAY_AUDIT_FAILED');
  // Original run remains authoritative for evidence and source provenance.
  return {
    runId: input.replayJobId,
    updated,
    skippedReviewed: reviewed.size,
    candidates,
    stillNew,
    ambiguous,
  };
}
