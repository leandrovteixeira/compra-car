import type { PlannerV2Snapshot } from '@compra-car/contracts';
import type { PlannerBlocker, PlannerCapability, PlannerTarget } from '@compra-car/core/planner-v2';
import { isActionableReview, type ReviewActionability } from '@compra-car/core/agent-platform';
import { normalizePlannerV2Snapshot, PLANNER_V2_SHADOW_SELECT } from './planner-v2-shadow-reader';

export const PLANNER_V2_M2_SELECT = `with baseline as (${PLANNER_V2_SHADOW_SELECT})
select jsonb_build_object('snapshot',baseline.snapshot,'context',public.qa_planner_v2_read_context()) as compatible_snapshot from baseline`;
type Row = Record<string, unknown>;
export function plannerM2SelectForReviews(refs: readonly { kind: string; id: string }[]): string {
  if (
    refs.length > 4 ||
    refs.some(
      (r) =>
        !['CASE', 'FINDING', 'FIPE'].includes(r.kind) ||
        !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/iu.test(r.id),
    )
  )
    throw new Error('PLANNER_V2_REVIEW_SCOPE_INVALID');
  if (!refs.length) return PLANNER_V2_M2_SELECT;
  return PLANNER_V2_M2_SELECT.replace(
    'public.qa_planner_v2_read_context()',
    `public.qa_planner_v2_read_context('${JSON.stringify(refs)}'::jsonb)`,
  );
}
function obj(v: unknown): Row {
  if (!v || typeof v !== 'object' || Array.isArray(v))
    throw new Error('PLANNER_V2_CONTEXT_INVALID');
  return v as Row;
}
function arr(v: unknown): Row[] {
  if (!Array.isArray(v)) throw new Error('PLANNER_V2_CONTEXT_ARRAY_INVALID');
  return v.map(obj);
}
const agents: Record<string, string> = {
  DISCOVER_MODELS: 'BRAND_CONNECTOR',
  DISCOVER_MMVS: 'MMV_DISCOVERY',
  RESOLVE_IDENTITY: 'MMV_DISCOVERY',
  MM: 'BRAND_CONNECTOR',
  MMV: 'MMV_DISCOVERY',
  FIPE: 'FIPE_DISCOVERY',
  MY: 'PRODUCT_YEAR',
  PRICE: 'PRICE_INTELLIGENCE',
  PRICE_RESEARCH: 'PRICE_INTELLIGENCE',
  SPEC: 'SPEC_INTELLIGENCE',
  SPEC_RESEARCH: 'SPEC_INTELLIGENCE',
};
function missing(code: string, detail: string): PlannerBlocker {
  return {
    state: 'WAITING_CAPABILITY',
    code,
    recovery: { on: 'CAPABILITY_CHANGE', detail, notBefore: null },
  };
}
export interface PlannerM2Compatibility {
  readonly snapshot: PlannerV2Snapshot;
  readonly context: Readonly<Row>;
  readonly classifications: readonly {
    projectionEntity: string;
    goal: string;
    kind: string;
    detail: string;
  }[];
}

export function normalizePlannerV2M2(input: unknown): PlannerM2Compatibility {
  const envelope = obj(input),
    raw = obj(envelope.snapshot),
    c = obj(envelope.context),
    base = normalizePlannerV2Snapshot(raw);
  if (
    c.version !== 'PLANNER_V2_M2_CONTEXT_V1' ||
    c.projectId !== base.projectId ||
    c.policyVersion !== base.policyVersion ||
    c.capturedAt !== base.capturedAt
  )
    throw new Error('PLANNER_V2_CONTEXT_SNAPSHOT_MISMATCH');
  const schedules = arr(c.schedules),
    sources = arr(c.sources),
    reviews = arr(c.reviews),
    attempts = arr(c.attempts),
    workers = arr(c.workers);
  const products = arr(raw.products),
    years = arr(raw.years);
  const priceOutcomes = arr(c.priceOutcomes ?? []);
  const live = workers.filter((w) => w.live === true);
  const workerReady = live.some(
    (w) => Array.isArray(w.capabilities) && w.capabilities.includes('RUNTIME_ADMISSION_V1'),
  );
  const specReady = live.some(
    (w) => Array.isArray(w.capabilities) && w.capabilities.includes('RUNTIME_SPEC_V1'),
  );
  const classifications: {
    projectionEntity: string;
    goal: string;
    kind: string;
    detail: string;
  }[] = [];
  const targets = base.targets.map((t): PlannerTarget => {
    const agent = agents[t.goal],
      schedule = schedules.find((s) => s.brand === t.entity.brand && s.agent === agent),
      source = sources.find((s) => s.brand === t.entity.brand && s.agent === agent);
    const blockers: PlannerBlocker[] = [];
    if (
      t.goal === 'FIPE' &&
      typeof c.sharedFipeCooldown === 'string' &&
      Date.parse(c.sharedFipeCooldown) > Date.parse(base.capturedAt)
    ) {
      blockers.push({
        state: 'RETRY_WAIT',
        code: 'SHARED_FIPE_SOURCE_COOLDOWN',
        recovery: {
          on: 'SOURCE_RECOVERY',
          detail: 'Respect the existing global FIPE cooldown across brands.',
          notBefore: c.sharedFipeCooldown,
        },
      });
    }
    const caps: PlannerCapability[] = [...t.capabilities];
    let identity = t.identity;
    if (t.entity.kind === 'MMV' && ['PRICE_RESEARCH', 'SPEC_RESEARCH'].includes(t.goal)) {
      const bindings = products.filter(
        (p) =>
          p.mmv_id === t.entity.id &&
          years.some((y) => y.mmv_id === p.mmv_id && y.model_year === p.model_year),
      );
      if (bindings.length === 1) {
        identity = { ...identity, product: true, canonicalMy: true };
        caps.push({
          id: 'EXISTING_CANONICAL_PRODUCT_BRIDGE',
          version: 'M2_READ_V1',
          goal: t.goal,
          scopes: ['MMV'],
          available: t.goal === 'SPEC_RESEARCH' ? specReady : workerReady,
          requiresProduct: true,
          requiresCanonicalMy: true,
          financialClass: t.goal === 'SPEC_RESEARCH' ? 'ZERO_PROVIDER' : 'PREFLIGHT_REQUIRED',
        });
        classifications.push({
          projectionEntity: t.entity.id,
          goal: t.goal,
          kind: 'ADAPTER_M1_LIMITATION',
          detail:
            'Exact existing product and canonical MY can bind the existing executor; no product is created.',
        });
      } else
        classifications.push({
          projectionEntity: t.entity.id,
          goal: t.goal,
          kind: 'EXECUTOR_SCOPE_MISSING',
          detail: bindings.length
            ? 'Multiple MY/product bindings need a versioned scope/fan-out contract.'
            : 'No product/MY binding; pre-product research capability is not advertised by the executor.',
        });
    }
    if (t.entity.kind === 'MM' && ['PRICE_RESEARCH', 'SPEC_RESEARCH'].includes(t.goal))
      classifications.push({
        projectionEntity: t.entity.id,
        goal: t.goal,
        kind: 'EXECUTOR_SCOPE_MISSING',
        detail: 'Model-only research must not be sent as a fictional commercial trim/product.',
      });
    if (['PRICE', 'SPEC'].includes(t.goal))
      caps.push({
        id: 'EXISTING_DOMAIN_REVIEW',
        version: 'ACTIONABLE_REVIEW_V1',
        goal: t.goal,
        scopes: ['PRODUCT', 'MMV_MY'],
        available: true,
        requiresProduct: true,
        requiresCanonicalMy: true,
        financialClass: 'ZERO_PROVIDER',
      });
    const candidates = reviews.filter((r) => {
      const contract = obj(r.contract);
      if (
        contract.agent !== agent ||
        !isActionableReview(contract as unknown as ReviewActionability)
      )
        return false;
      if (t.entity.kind === 'PRODUCT') return String(r.product_id) === t.entity.id;
      if (t.entity.kind === 'MMV') return r.mmv_id === t.entity.id;
      if (t.entity.kind === 'MMV_MY')
        return `${String(r.mmv_id)}:${String(r.model_year)}` === t.entity.id;
      return false;
    });
    if (candidates.length > 1)
      blockers.push(
        missing(
          'REVIEW_CORRELATION_AMBIGUOUS',
          'Correlate one live domain decision without selecting an arbitrary finding.',
        ),
      );
    const review =
      candidates.length === 1
        ? {
            reference: `${String(candidates[0].entity_kind)}:${String(candidates[0].entity_id)}`,
            validatedFactsRevision: t.factsRevision,
            executable: true,
          }
        : null;
    // Existing canonical decisions for MY/FIPE do not require a product or an already-applied MY.
    // Advertise the human contract only after the current backend has supplied an executable review.
    if (review && ['MY', 'FIPE'].includes(t.goal))
      caps.push({
        id: 'EXISTING_DOMAIN_REVIEW',
        version: 'ACTIONABLE_REVIEW_V1',
        goal: t.goal,
        scopes: ['MMV', 'PRODUCT'],
        available: true,
        requiresProduct: false,
        requiresCanonicalMy: false,
        financialClass: 'ZERO_PROVIDER',
      });
    const matched = attempts.filter(
      (a) =>
        a.job_type === agent &&
        (t.entity.kind === 'PRODUCT'
          ? String(a.product_id) === t.entity.id
          : t.entity.kind === 'MMV'
            ? a.product_id === null && a.mmv_id === t.entity.id
            : false),
    );
    const normalized = matched.map((a): PlannerTarget['attempts'][number] => {
      const status = String(a.status);
      if (!['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED'].includes(status))
        throw new Error('PLANNER_V2_ATTEMPT_STATUS_INVALID');
      const outcomes: Record<string, PlannerTarget['attempts'][number]['outcome']> = {
        BLOCKED_BUDGET: 'BLOCKED_BUDGET',
        TIMEOUT: 'TIMEOUT',
        SOURCE_UNAVAILABLE: 'SOURCE_UNAVAILABLE',
        INSUFFICIENT_EVIDENCE: 'INSUFFICIENT_EVIDENCE',
        AMBIGUOUS_IDENTITY: 'AMBIGUOUS_IDENTITY',
        INFRASTRUCTURE_FAILURE: 'INFRASTRUCTURE_FAILURE',
        PARTIAL: 'PARTIAL',
        APPLIED: 'APPLIED',
      };
      return {
        id: String(a.id),
        evidenceRevision: `V1:${String(a.evidence_revision ?? 'UNMAPPED')}`,
        status: status as PlannerTarget['attempts'][number]['status'],
        outcome:
          outcomes[String(a.outcome)] ??
          outcomes[String(a.failure_class)] ??
          (priceOutcomes.some(
            (p) =>
              p.job_id === a.id &&
              ['PRICE_NOT_FOUND_IN_OFFICIAL_EVIDENCE', 'INSUFFICIENT_OFFICIAL_EVIDENCE'].includes(
                String(p.reason),
              ),
          )
            ? 'INSUFFICIENT_EVIDENCE'
            : 'UNKNOWN'),
        paidSendRecorded: a.paid_send_recorded === true,
        unknownReservation: a.unresolved_reservation === true,
        retryAt: a.retry_at === null ? null : String(a.retry_at),
        leaseValidUntil: null,
      };
    });
    if (normalized.some((a) => a.paidSendRecorded))
      blockers.push(
        missing(
          'EVIDENCE_SCOPE_MAPPING_REQUIRED',
          'Reuse authoritative paid receipts; current semantic scope is not certified by this reader. Never replay blindly.',
        ),
      );
    if (normalized.some((a) => a.status === 'RUNNING' || a.status === 'QUEUED'))
      blockers.push(
        missing(
          'LIVE_EXECUTION_READ_REQUIRED',
          'Read an exact active execution/lease before any further admission.',
        ),
      );
    if (!schedule)
      blockers.push(
        missing(
          'SCHEDULE_SCOPE_UNSUPPORTED',
          'Provide the effective schedule for the unresolved opportunity scope.',
        ),
      );
    const availableCaps = caps.map((cap) => ({
      ...cap,
      available:
        cap.available &&
        (cap.id === 'EXISTING_DOMAIN_REVIEW' ||
          (cap.goal === 'SPEC_RESEARCH' ? specReady : workerReady)),
    }));
    const policyEnabled = schedule
      ? schedule.policy_reason === 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      : t.policy.enabled;
    return {
      ...t,
      identity,
      capabilities: availableCaps,
      attempts: normalized,
      review,
      compatibilityBlockers: blockers,
      applicationProofRequired: ['PRICE', 'SPEC'].includes(t.goal),
      sourceAvailable: source ? source.configured === true : null,
      policy: {
        ...t.policy,
        enabled: policyEnabled,
        schedule: schedule ? (schedule.is_open === true ? 'OPEN' : 'CLOSED') : 'UNKNOWN',
        nextWindowAt:
          schedule?.next_at === null ? null : schedule ? String(schedule.next_at) : null,
      },
    };
  });
  return {
    snapshot: {
      ...base,
      targets,
      limitations: [
        ...base.limitations.filter(
          (x) => !x.startsWith('Source authorization') && !x.startsWith('Current live review'),
        ),
        'M2 schedule/source/live-review reads share the same MVCC statement as facts. No admission/preflight is called.',
        'Worker capabilities are read from the live existing heartbeat registry; no capability is enabled by M2.',
        'Semantic scope/lease translation remains explicit when not certified; absence of evidence never authorizes a new paid send.',
      ],
    },
    context: c,
    classifications,
  };
}
