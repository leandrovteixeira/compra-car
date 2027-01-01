import 'server-only';
import { loadFipeReviewItems } from './fipe-review-inbox';
import { formatReviewSpecValue } from './review-spec-value-format';

import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import type {
  ReviewStatus,
  ReviewQueueItem,
  PriceReviewContext,
  SourceValidityReviewContext,
} from '@compra-car/core/agent-platform';
import {
  PriceFindingReviewSupabaseAdapter,
  SpecSourceValidityReviewSupabaseAdapter,
  ReviewArchiveSupabaseAdapter,
  MmvResolutionSupabaseAdapter,
  ActionableReviewSupabaseAdapter,
  type ReviewInvestigation,
  type CompletedReviewDecision,
} from '@compra-car/adapter-supabase';
import { isActionableReview, reconciledReviewPresentation } from '@compra-car/core/agent-platform';
import {
  enrichPriceReviewFindings,
  formatPriceReviewAmount,
  sourceValidityInboxRow,
} from './reconciliation-review-projection';
import {
  buildReviewProjection,
  reviewState,
  isResolvedMmvCase,
  operationalMmvStatus,
  type LegacyDiscovery,
  type LegacyRun,
  type LegacyReview,
  type CurrentCanonicalMmv,
  type ProjectionDiagnostics,
} from './agent-review-projection';

/** Read-only UX projection: no reviews or catalog data are written here. */
export type ReviewInboxStatus = ReviewStatus | 'INVESTIGATING' | 'RESOLVED';
export const REVIEW_INBOX_STATUSES = [
  'WAITING',
  'INVESTIGATING',
  'RESOLVED',
  'APPROVED',
  'REJECTED',
  'POSTPONED',
] as const;
export type ReviewInboxRow = Omit<ReviewQueueItem, 'status'> &
  Readonly<{
    status: ReviewInboxStatus;
    presentationEntityKind?: 'FINDING' | 'CASE' | 'FIPE';
    resolvedDisposition?: ReviewStatus;
    findingId: string;
    priceReview?: PriceReviewContext | null;
    sourceValidity?: SourceValidityReviewContext | null;
    runId: string;
    fipeCandidate: {
      id: string;
      code: string;
      label: string;
      url: string;
      dependencyState: string;
    } | null;
    identityDecision: 'ACCEPT' | 'REJECT' | 'DEFER' | null;
    findingType: string;
    specDisplayValue: string | null;
    sourceSheetLabel: string | null;
    agentLabel: string;
    reasonCode: string | null;
    brand: string;
    model: string;
    version: string;
    selectedIdentity: Record<string, unknown> | null;
    possibleAppearanceVariant: boolean;
    legacyAccepted: boolean;
    priorRuns: number;
  }>;

export type ReviewSort = 'date' | 'confidence' | 'brand' | 'model' | 'agent';
export type ReviewDirection = 'asc' | 'desc';
export type ReviewInboxResponse = Readonly<{
  items: readonly ReviewInboxRow[];
  total: number;
  statusCounts: Record<ReviewInboxStatus, number>;
  diagnostics: ProjectionDiagnostics;
}>;

const labels: Record<string, string> = {
  BRAND_CONNECTOR: 'Brand Connector',
  MMV_DISCOVERY: 'MMV Discovery',
  MODEL_YEAR: 'Ano-modelo',
  PRODUCT_YEAR: 'Ano-modelo',
  PRICE_INTELLIGENCE: 'Preços',
  FIPE_DISCOVERY: 'FIPE Agent',
  SPEC_INTELLIGENCE: 'Specs',
};
const cleanText = (s: string): string =>
  s
    .replace(/\s*#{1,6}\s*/gu, ' ')
    .replace(/[\r\n\t]+/gu, ' ')
    .replace(/\s{2,}/gu, ' ')
    .trim();
async function readAllFindings(
  client: ReturnType<typeof createPrivilegedAdminClient>,
): Promise<LegacyDiscovery[]> {
  return new ReviewArchiveSupabaseAdapter(client).listActiveFindings<LegacyDiscovery>();
}
const col = (r: ReviewInboxRow, sort: ReviewSort): number | string | null => {
  switch (sort) {
    case 'date':
      return Date.parse(r.observedAt);
    case 'confidence':
      return r.confidence;
    case 'brand':
      return r.brand.toLocaleLowerCase('pt-BR');
    case 'model':
      return r.model.toLocaleLowerCase('pt-BR');
    case 'agent':
      return r.agentLabel.toLocaleLowerCase('pt-BR');
  }
};

/** Read-only presentation rows. Never used as a domain decision command. */
function lifecycleRow(item: ReviewInvestigation | CompletedReviewDecision): ReviewInboxRow {
  const investigating = 'entity_kind' in item;
  const id = investigating ? item.entity_id : (item.finding_id ?? item.id);
  const agent = item.agent;
  const recommendation = investigating
    ? reconciledReviewPresentation({
        revision: 'ACTIONABLE_REVIEW_V1',
        status: 'INVESTIGATING',
        reason: item.reason,
        actions: [],
        agent,
        brand: item.brand,
        recovery: item.recovery,
      }).recommendation
    : 'Decisão aplicada. Histórico preservado.';
  return {
    caseId: (investigating ? item.entity_kind : 'DECISION') + ':' + id,
    findingId: id,
    presentationEntityKind: investigating
      ? item.entity_kind
      : agent === 'FIPE_DISCOVERY'
        ? 'FIPE'
        : 'FINDING',
    caseKind:
      agent === 'PRICE_INTELLIGENCE'
        ? 'PRICE_NEW'
        : agent === 'SPEC_INTELLIGENCE'
          ? 'SPEC_NEW'
          : agent === 'PRODUCT_YEAR'
            ? 'MODEL_YEAR_NEW'
            : agent === 'MMV_DISCOVERY'
              ? 'MMV_AMBIGUOUS'
              : agent === 'FIPE_DISCOVERY'
                ? 'MMV_MATCHED'
                : agent === 'BRAND_CONNECTOR'
                  ? 'CONNECTOR_NEW'
                  : 'WATCHER_SIGNAL',
    runId: item.run_id ?? '',
    fipeCandidate: null,
    identityDecision: null,
    findingType: 'LIFECYCLE',
    sourceFindingType: 'LIFECYCLE',
    sourceAgent: agent,
    agentLabel: labels[agent] ?? agent,
    specDisplayValue: null,
    sourceSheetLabel: null,
    reasonCode: investigating ? item.reason : null,
    businessKey: (investigating ? item.entity_kind : 'DECISION') + ':' + id,
    brand: item.brand ?? '',
    model: item.model ?? '',
    version: item.version ?? '',
    selectedIdentity: null,
    possibleAppearanceVariant: false,
    title: item.title,
    shortDescription: recommendation,
    recommendation,
    confidence: null,
    evidenceCount: 0,
    evidencePreview: null,
    primaryEvidenceUrl: null,
    observedAt: investigating ? item.observed_at : item.decided_at,
    status: investigating ? 'INVESTIGATING' : 'RESOLVED',
    resolvedDisposition: investigating
      ? undefined
      : item.decision === 'REJECT'
        ? 'REJECTED'
        : 'APPROVED',
    snapshotFingerprint: '',
    caseVersion: 0,
    legacyAccepted: false,
    priorRuns: 1,
  };
}

async function lifecycleRows(adapter: ActionableReviewSupabaseAdapter): Promise<ReviewInboxRow[]> {
  const rows: ReviewInboxRow[] = [];
  for (const read of [adapter.investigations.bind(adapter), adapter.decisions.bind(adapter)]) {
    for (let page = 1; page <= 200; page++) {
      const result = await read(page);
      rows.push(...result.items.map(lifecycleRow));
      if (page * 25 >= result.total) break;
      if (page === 200) throw Error('REVIEW_LIFECYCLE_PAGINATION_LIMIT');
    }
  }
  return rows;
}

export async function loadReviewInbox(
  options: Readonly<{
    page?: number;
    limit?: number;
    status?: ReviewInboxStatus | 'ALL';
    agent?: string;
    search?: string;
    sort?: ReviewSort;
    direction?: ReviewDirection;
  }> = {},
): Promise<ReviewInboxResponse> {
  await requireFeatureIdentity23C('agents', 'write');
  const client = createPrivilegedAdminClient();
  const [
    findings,
    runsResult,
    reviewsResult,
    canonicalResult,
    connectorResult,
    fipeItems,
    specCaseResult,
  ] = await Promise.all([
    readAllFindings(client),
    client.from('agent_runs').select('id,agent_type,brand,status,started_at,market'),
    client
      .from('agent_reviews')
      .select('finding_id,decision,created_at')
      .order('created_at', { ascending: false }),
    client
      .from('catalog_mmvs')
      .select('id,market,brand,model,official_version_label,powertrain_label,propulsion,status')
      .eq('status', 'ACTIVE'),
    client.from('brand_connectors').select('source_finding_id').eq('status', 'ACTIVE'),
    loadFipeReviewItems(),
    new SpecSourceValidityReviewSupabaseAdapter(client).listAppliedCanonicalCases(),
  ]);
  if (
    runsResult.error ||
    reviewsResult.error ||
    canonicalResult.error ||
    connectorResult.error ||
    specCaseResult.error ||
    !specCaseResult.data ||
    !runsResult.data ||
    !reviewsResult.data ||
    !canonicalResult.data ||
    !connectorResult.data
  )
    throw new Error('REVIEW_INBOX_DATA_UNAVAILABLE');

  const runs = new Map((runsResult.data as LegacyRun[]).map((run) => [run.id, run]));
  const reviews = new Map<string, LegacyReview>();
  for (const review of reviewsResult.data as LegacyReview[])
    if (!reviews.has(review.finding_id)) reviews.set(review.finding_id, review);

  const [priceContexts, sourceContexts] = await Promise.all([
    new PriceFindingReviewSupabaseAdapter(client).resolve(
      findings.filter(
        (f) =>
          runs.get(f.run_id)?.agent_type === 'PRICE_INTELLIGENCE' &&
          ['NEW_PRICE', 'PRICE_CHANGE'].includes(f.finding_type),
      ),
    ),
    new SpecSourceValidityReviewSupabaseAdapter(client).listForInbox(),
  ]);
  const projected = buildReviewProjection(
    enrichPriceReviewFindings(findings, priceContexts),
    runs,
    reviews,
  );
  const existingCanonical = canonicalResult.data as CurrentCanonicalMmv[];
  // Historical ACCEPT is not an apply receipt; verify real canonical identities.
  const activeConnectorSources = new Set(
    connectorResult.data.map((item) => item.source_finding_id),
  );
  const activeCases = projected.cases.filter(
    (g) =>
      !isResolvedMmvCase(g, existingCanonical) &&
      !(g.kind.startsWith('CONNECTOR_') && activeConnectorSources.has(g.finding.id)),
  );
  const resolvedMmvScopes = await new MmvResolutionSupabaseAdapter(
    client,
  ).listOperationalResolutions(activeCases.map((g) => g.finding.id));
  const checkedMmvStatuses = new Map(
    activeCases.map((g) => [g.businessKey, operationalMmvStatus(g, resolvedMmvScopes)]),
  );
  const specCasesByFinding = new Map(specCaseResult.data.map((c) => [c.source_ref, c]));
  const all: ReviewInboxRow[] = activeCases.map((g) => {
    const price = priceContexts.get(g.finding.id);
    const confidence = g.finding.confidence == null ? null : Number(g.finding.confidence);
    const specCase = specCasesByFinding.get(g.finding.id);
    return {
      caseId: specCase?.id ?? g.businessKey,
      caseKind: g.kind,
      findingId: g.finding.id,
      runId: g.run.id,
      fipeCandidate: null,
      identityDecision: null,
      findingType: g.finding.finding_type,
      priceReview: priceContexts.get(g.finding.id) ?? null,
      specDisplayValue:
        formatPriceReviewAmount(priceContexts.get(g.finding.id)) ??
        formatReviewSpecValue(g.finding.proposal),
      sourceSheetLabel:
        g.run.agent_type === 'SPEC_INTELLIGENCE'
          ? typeof g.finding.payload?.sourceUrl === 'string' &&
            g.finding.payload.sourceUrl.includes(
              '/update-images/pdf/fbr-nova-ford-ranger-ficha-tecnica.pdf',
            )
            ? 'Ficha Ford — Ranger XL'
            : typeof g.finding.payload?.sourceUrl === 'string' &&
                g.finding.payload.sourceUrl.includes('/pdf/fbr-ranger-ficha-tecnica.pdf')
              ? 'Ficha Ford — XLS / Black / XLT / Limited'
              : 'Ficha técnica — fonte a verificar'
          : null,
      sourceFindingType: g.finding.finding_type,
      sourceAgent: g.run.agent_type,
      agentLabel:
        g.kind === 'MMV_GENERATION'
          ? 'New Generation'
          : (labels[g.run.agent_type] ?? g.run.agent_type),
      reasonCode:
        typeof g.finding.payload?.reasonCode === 'string' ? g.finding.payload.reasonCode : null,
      businessKey: g.businessKey,
      brand: g.brand,
      model: g.model,
      version: g.version,
      selectedIdentity: g.selectedIdentity,
      possibleAppearanceVariant: g.possibleAppearanceVariant,
      title: g.discovery,
      shortDescription: g.discovery,
      recommendation: g.recommendation,
      confidence: Number.isFinite(confidence) ? confidence : null,
      evidenceCount: 0,
      evidencePreview: null,
      primaryEvidenceUrl: null,
      observedAt:
        price?.evidenceAt && Date.parse(price.evidenceAt) > Date.parse(g.finding.created_at)
          ? price.evidenceAt
          : g.finding.created_at,
      status:
        checkedMmvStatuses.get(g.businessKey) ??
        (price?.publishedPriceId
          ? 'APPROVED'
          : ((specCase?.status as ReviewStatus) ??
            (g.kind === 'MMV_GENERATION' && g.reviewedSameFingerprint === 'ACCEPT'
              ? 'APPROVED'
              : reviewState(g.reviewedSameFingerprint)))),
      snapshotFingerprint: specCase?.source_snapshot_fingerprint ?? g.finding.fingerprint,
      caseVersion: specCase?.revision ?? 0,
      legacyAccepted: g.reviewedSameFingerprint === 'ACCEPT',
      priorRuns: g.priorRuns,
    };
  });
  all.push(...sourceContexts.map(sourceValidityInboxRow));
  for (const item of fipeItems) {
    all.push({
      caseId: 'FIPE:' + item.id,
      caseKind: 'MMV_AMBIGUOUS',
      findingId: item.id,
      runId: '',
      fipeCandidate: {
        id: item.id,
        code: item.fipeCode,
        label: item.fipeLabel,
        url: item.sourceUrl,
        dependencyState: item.dependencyState,
      },
      identityDecision: null,
      findingType: 'FIPE_MAPPING',
      specDisplayValue: null,
      sourceSheetLabel: null,
      sourceFindingType: 'FIPE_MAPPING',
      sourceAgent: 'FIPE_DISCOVERY',
      agentLabel: 'FIPE Agent',
      reasonCode: null,
      businessKey: 'FIPE:' + item.id,
      brand: item.brand,
      model: item.model,
      version: item.version ?? '',
      selectedIdentity: null,
      possibleAppearanceVariant: false,
      title: 'Correspondência FIPE · ' + item.fipeCode,
      shortDescription: item.fipeLabel,
      recommendation: 'Validar código FIPE',
      confidence: item.confidence,
      evidenceCount: 1,
      evidencePreview: item.fipeLabel,
      primaryEvidenceUrl: item.sourceUrl,
      observedAt: item.createdAt,
      status: 'WAITING',
      snapshotFingerprint: 'FIPE:' + item.id,
      caseVersion: 0,
      legacyAccepted: false,
      priorRuns: 1,
    });
  }
  // Read immutable individual decisions and overlay only the exact identity
  // and source finding fingerprint, never an unrelated sibling's review.
  const { data: individualReviews, error: individualError } = await client
    .from('agent_mmv_identity_reviews')
    .select('finding_id,identity_key,finding_fingerprint,decision,created_at,id')
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .limit(5000);
  if (individualError || !individualReviews)
    throw new Error('REVIEW_INBOX_IDENTITY_DECISIONS_UNAVAILABLE');
  const latestByIdentity = new Map<string, string>();
  for (const receipt of individualReviews) {
    const lookup = JSON.stringify([
      receipt.finding_id,
      receipt.identity_key,
      receipt.finding_fingerprint,
    ]);
    if (!latestByIdentity.has(lookup)) latestByIdentity.set(lookup, receipt.decision);
  }
  for (let i = 0; i < all.length; i++) {
    const row = all[i]!;
    const identityKey = row.selectedIdentity?.identityKey;
    if (typeof identityKey !== 'string') continue;
    const decision = latestByIdentity.get(
      JSON.stringify([row.findingId, identityKey, row.snapshotFingerprint]),
    );
    if (decision === 'ACCEPT' || decision === 'REJECT' || decision === 'DEFER') {
      all[i] = {
        ...row,
        identityDecision: decision,
        status:
          decision === 'ACCEPT' ? 'APPROVED' : decision === 'REJECT' ? 'REJECTED' : 'POSTPONED',
      };
    }
  }
  // A review ACCEPT is not sufficient evidence of a catalog mutation.
  // For model-year reviews, however, the canonical row explicitly records
  // the exact originating finding: use that receipt to show APPROVED and
  // remove it from the WAITING filter after the atomic apply succeeds.
  const yearRows = all.filter(
    (row) =>
      row.sourceAgent === 'PRODUCT_YEAR' && row.caseKind === 'MODEL_YEAR_NEW' && row.findingId,
  );
  if (yearRows.length) {
    const receiptIds = yearRows.map((row) => row.findingId);
    const { data: appliedYears, error: appliedYearsError } = await client
      .from('catalog_mmv_model_years')
      .select('source_finding_id,last_confirmed_finding_id')
      .in('source_finding_id', receiptIds);
    if (appliedYearsError || !appliedYears)
      throw new Error('REVIEW_INBOX_MODEL_YEAR_RECEIPTS_UNAVAILABLE');
    const confirmed = new Set(
      appliedYears
        .flatMap((item) => [item.source_finding_id, item.last_confirmed_finding_id])
        .filter((id): id is string => typeof id === 'string'),
    );
    for (let i = 0; i < all.length; i++) {
      const row = all[i]!;
      if (
        row.sourceAgent === 'PRODUCT_YEAR' &&
        row.caseKind === 'MODEL_YEAR_NEW' &&
        confirmed.has(row.findingId)
      ) {
        all[i] = { ...row, status: 'APPROVED' };
      }
    }
  }
  // Spec approvals are valid only if the controlled alias decision event
  // committed and the case is APPROVED. Never infer from a bare ACCEPT.
  const specRows = all.filter(
    (row) =>
      row.sourceAgent === 'SPEC_INTELLIGENCE' &&
      (row.caseKind === 'SPEC_NEW' || row.caseKind === 'SPEC_AMBIGUOUS'),
  );
  if (specRows.length) {
    // Read the small set of approved receipts rather than serializing hundreds
    // of finding UUIDs into a single PostgREST URL. A growing Spec Inbox must
    // not make the entire agents review page fail with an oversized query.
    const { data: specReceipts, error: specReceiptsError } = await client
      .from('agent_review_cases')
      .select('source_ref,status,case_kind')
      .eq('status', 'APPROVED')
      .in('case_kind', ['SPEC_NEW', 'SPEC_AMBIGUOUS', 'SPEC_VALUE_REVIEW'])
      .limit(5000);
    if (specReceiptsError || !specReceipts)
      throw new Error('REVIEW_INBOX_SPEC_RECEIPTS_UNAVAILABLE');
    const visibleSpecIds = new Set(specRows.map((row) => row.findingId));
    const appliedSpecIds = new Set(
      specReceipts.map((row) => row.source_ref).filter((id) => visibleSpecIds.has(id)),
    );
    for (let i = 0; i < all.length; i++) {
      const row = all[i]!;
      if (row.sourceAgent === 'SPEC_INTELLIGENCE' && appliedSpecIds.has(row.findingId)) {
        all[i] = { ...row, status: 'APPROVED' };
      }
    }
  }
  // A controlled operator link resolves an ambiguous MMV without creating
  // another canonical model. Respect the immutable link receipt in the inbox.
  const ambiguousIds = all
    .filter(
      (row) =>
        row.caseKind === 'MMV_AMBIGUOUS' &&
        row.findingType !== 'FIPE_MAPPING' &&
        row.reasonCode !== 'LEGACY_PRODUCT_IDENTITY_GAP',
    )
    .map((row) => row.findingId);
  if (ambiguousIds.length) {
    const linkedIds = new Set<string>();
    for (let offset = 0; offset < ambiguousIds.length; offset += 100) {
      const { data: links, error: linkError } = await client
        .from('agent_operator_mmv_links')
        .select('finding_id')
        .in('finding_id', ambiguousIds.slice(offset, offset + 100));
      if (linkError || !links) throw new Error('REVIEW_INBOX_MMV_LINKS_UNAVAILABLE');
      for (const link of links) linkedIds.add(String(link.finding_id));
    }
    for (let i = 0; i < all.length; i++) {
      if (linkedIds.has(all[i]!.findingId)) all[i] = { ...all[i]!, status: 'APPROVED' };
    }
  }
  // Valid applied decisions take precedence over old individual review/link projections.
  for (let i = 0; i < all.length; i++) {
    const status = checkedMmvStatuses.get(all[i]!.businessKey);
    if (status) all[i] = { ...all[i]!, status };
  }
  const readiness = await new ActionableReviewSupabaseAdapter(client).resolve(
    all.map((row) => ({
      kind: row.fipeCandidate ? 'FIPE' : row.sourceValidity ? 'CASE' : 'FINDING',
      id: row.sourceValidity?.caseId ?? row.findingId,
    })),
  );
  // Revalidate after projection: every active row has an implemented business decision.
  const reconciled = all.map((row) => {
    const current = readiness.get(
      (row.fipeCandidate ? 'FIPE' : row.sourceValidity ? 'CASE' : 'FINDING') +
        ':' +
        (row.sourceValidity?.caseId ?? row.findingId),
    );
    const presentation = reconciledReviewPresentation(current);
    return {
      ...row,
      reasonCode: presentation.reasonCode,
      recommendation: presentation.recommendation,
      shortDescription: presentation.recommendation,
      // Commercial values and source come from the current verified price contract.
      ...(row.priceReview
        ? {
            specDisplayValue: formatPriceReviewAmount(row.priceReview),
            primaryEvidenceUrl: row.priceReview.sourceUrl,
            evidencePreview: null,
          }
        : {}),
    };
  });
  const supplemental = await lifecycleRows(new ActionableReviewSupabaseAdapter(client));
  const combined = new Map<string, ReviewInboxRow>();
  const entityRows = new Map<string, string[]>();
  // Latest decisions are ordered newest first; retain a single row per entity.
  for (const row of [...reconciled, ...supplemental]) {
    const key =
      (row.presentationEntityKind ??
        (row.fipeCandidate ? 'FIPE' : row.sourceValidity ? 'CASE' : 'FINDING')) +
      ':' +
      (row.sourceValidity?.caseId ?? row.findingId);
    const existing = entityRows.get(key);
    if (row.findingType !== 'LIFECYCLE') {
      combined.set(row.caseId, row);
      entityRows.set(key, [...(existing ?? []), row.caseId]);
    } else if (!existing) {
      combined.set(row.caseId, row);
      entityRows.set(key, [row.caseId]);
    } else if (row.status === 'RESOLVED') {
      for (const id of existing) {
        const prior = combined.get(id)!;
        if (prior.status !== 'RESOLVED')
          combined.set(id, {
            ...prior,
            status: 'RESOLVED',
            resolvedDisposition: row.resolvedDisposition,
          });
      }
    }
  }
  const actionable = [...combined.values()].map((row): ReviewInboxRow => {
    if (row.status === 'RESOLVED') return row;
    if (row.status === 'APPROVED' || row.status === 'REJECTED')
      return { ...row, status: 'RESOLVED', resolvedDisposition: row.status };
    if (row.findingType === 'LIFECYCLE') return row;
    const gate = readiness.get(
      (row.fipeCandidate ? 'FIPE' : row.sourceValidity ? 'CASE' : 'FINDING') +
        ':' +
        (row.sourceValidity?.caseId ?? row.findingId),
    );
    return {
      ...row,
      status:
        gate?.status === 'DECIDED'
          ? 'RESOLVED'
          : isActionableReview(gate)
            ? row.status === 'POSTPONED'
              ? 'POSTPONED'
              : 'WAITING'
            : 'INVESTIGATING',
    };
  });
  const statusCounts: Record<ReviewInboxStatus, number> = {
    WAITING: 0,
    INVESTIGATING: 0,
    RESOLVED: 0,
    APPROVED: 0,
    REJECTED: 0,
    POSTPONED: 0,
  };
  for (const item of actionable) {
    statusCounts[item.status]++;
    if (item.status === 'RESOLVED' && item.resolvedDisposition)
      statusCounts[item.resolvedDisposition]++;
  }

  const term = options.search?.trim().toLocaleLowerCase('pt-BR') ?? '';
  const filtered = actionable.filter(
    (row) =>
      (!options.status ||
        options.status === 'ALL' ||
        row.status === options.status ||
        (row.status === 'RESOLVED' && row.resolvedDisposition === options.status)) &&
      (!options.agent ||
        (options.agent === 'YEAR'
          ? ['MODEL_YEAR', 'PRODUCT_YEAR'].includes(row.sourceAgent)
          : options.agent === 'GENERATION_CLASSIFIER'
            ? row.caseKind === 'MMV_GENERATION'
            : options.agent === 'MMV_DISCOVERY'
              ? row.sourceAgent === 'MMV_DISCOVERY' && row.caseKind !== 'MMV_GENERATION'
              : row.sourceAgent === options.agent)) &&
      (!term ||
        [
          row.brand + ' ' + row.model + ' ' + row.version,
          row.brand + ' ' + row.model,
          row.brand,
          row.model,
          row.version,
          row.title,
          row.shortDescription,
          row.recommendation,
          row.agentLabel,
          row.reasonCode,
        ].some((v) => v?.toLocaleLowerCase('pt-BR').includes(term))),
  );
  const sort = options.sort ?? 'date';
  const direction = options.direction ?? 'desc';
  const sign = direction === 'asc' ? 1 : -1;
  filtered.sort((a, b) => {
    const va = col(a, sort),
      vb = col(b, sort);
    if (va === null && vb !== null) return 1;
    if (vb === null && va !== null) return -1;
    let comparison = 0;
    if (typeof va === 'number' && typeof vb === 'number') comparison = va - vb;
    if (typeof va === 'string' && typeof vb === 'string')
      comparison = va.localeCompare(vb, 'pt-BR');
    return (
      sign * comparison ||
      Date.parse(b.observedAt) - Date.parse(a.observedAt) ||
      a.findingId.localeCompare(b.findingId)
    );
  });
  const page = Number.isSafeInteger(options.page) && options.page! > 0 ? options.page! : 1;
  const limit = Number.isSafeInteger(options.limit)
    ? Math.min(50, Math.max(1, options.limit!))
    : 25;
  const visible = filtered.slice((page - 1) * limit, page * limit);

  if (
    visible.some(
      (row) => !row.fipeCandidate && !row.sourceValidity && row.findingType !== 'LIFECYCLE',
    )
  ) {
    const { data: evidence, error } = await client
      .from('agent_evidence')
      .select('finding_id,source_url,excerpt,title')
      .in(
        'finding_id',
        visible
          .filter(
            (row) => !row.fipeCandidate && !row.sourceValidity && row.findingType !== 'LIFECYCLE',
          )
          .map((row) => row.findingId),
      )
      .order('created_at', { ascending: false })
      .limit(1000);
    if (error || !evidence) throw new Error('REVIEW_INBOX_EVIDENCE_UNAVAILABLE');
    const first = new Map<
      string,
      { source_url: string; excerpt: string | null; title: string | null }
    >();
    const counts = new Map<string, number>();
    for (const item of evidence) {
      counts.set(item.finding_id, (counts.get(item.finding_id) ?? 0) + 1);
      if (!first.has(item.finding_id)) first.set(item.finding_id, item);
    }
    for (let i = 0; i < visible.length; i++) {
      const row = visible[i]!;
      if (
        row.fipeCandidate ||
        row.sourceValidity ||
        row.findingType === 'LIFECYCLE' ||
        row.priceReview
      )
        continue;
      const matched = first.get(row.findingId);
      visible[i] = {
        ...row,
        evidenceCount: counts.get(row.findingId) ?? 0,
        evidencePreview: matched
          ? cleanText(matched.title || matched.excerpt || '').slice(0, 100) || null
          : null,
        primaryEvidenceUrl: matched?.source_url ?? null,
      };
    }
  }
  return {
    items: visible,
    total: filtered.length,
    statusCounts,
    diagnostics: projected.diagnostics,
  };
}
