import { createHash } from 'node:crypto';
import { planPlannerV2, plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';
import { plannerCanonicalJson } from '@compra-car/core/planner-v2-events';
import { normalizePlannerV2M2 } from './planner-v2-m2-compatibility';
import { normalizePlannerV2M41 } from './planner-v2-m41-compatibility';
import { normalizePlannerV2M42A1 } from './planner-v2-m42a1-compatibility';
import { assertLegacyServerRuntime } from './client';
import type {
  PlannerV2LedgerDecision,
  PlannerV2LedgerItem,
  PlannerV2LedgerMetadata,
} from '@compra-car/contracts';

type Row = Record<string, unknown>;
export interface PlannerM3History {
  readonly kind: string;
  readonly id: string;
  readonly data: Row;
}
export type PlannerM3Item = PlannerV2LedgerItem;
export interface PlannerM3Frame {
  readonly metadata: PlannerV2LedgerMetadata;
  readonly items: readonly PlannerM3Item[];
  readonly summary: Readonly<Record<string, unknown>>;
}
const hash = (s: string) => createHash('sha256').update(s).digest('hex');
const cmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
function supplemental(
  snapshot: ReturnType<typeof normalizePlannerV2M2>['snapshot'],
  kind: string,
  id: string,
  code: string,
  state: 'WAITING_POLICY' | 'WAITING_DEPENDENCY' | 'RECONCILIATION_REQUIRED' | 'WAITING_CAPABILITY',
  brand: string,
): PlannerV2LedgerDecision {
  const entity = { kind: 'SOURCE_OPPORTUNITY' as const, id: `${kind}:${id}`, brand, market: 'BR' };
  const on =
    state === 'WAITING_POLICY'
      ? ('POLICY_CHANGE' as const)
      : state === 'RECONCILIATION_REQUIRED'
        ? ('FINANCIAL_RECONCILIATION' as const)
        : state === 'WAITING_CAPABILITY'
          ? ('CAPABILITY_CHANGE' as const)
          : ('FACT_CHANGE' as const);
  const recovery = { on, detail: code, notBefore: null };
  const target: PlannerTarget = {
    entity,
    goal: 'RESOLVE_IDENTITY',
    factsRevision: hash(kind + id + code),
    evidenceRevision: 'HISTORICAL_REFERENCE_ONLY',
    identity: { mm: false, mmv: false, canonicalMy: false, product: false },
    coverage: {
      state: 'UNKNOWN',
      proofs: [],
      confirmed: 0,
      required: null,
      notApplicableBasis: null,
    },
    evidence: [],
    sourceAvailable: null,
    attempts: [],
    policy: {
      version: snapshot.policyVersion,
      enabled: false,
      maximumAttempts: 1,
      schedule: 'UNKNOWN',
      nextWindowAt: null,
    },
    budget: 'UNKNOWN',
    budgetRetryAt: null,
    capabilities: [],
    review: null,
  };
  const base = planPlannerV2([target], snapshot.capturedAt)[0]!;
  const goal =
    kind === 'RESERVATION'
      ? 'RECONCILE_FINANCIAL_EXPOSURE'
      : kind === 'HANDOFF'
        ? 'RECOVER_LEGACY_HANDOFF'
        : kind === 'JOB'
          ? 'ADOPT_EXISTING_EXECUTION'
          : 'ASSOCIATE_REVIEW';
  const key = JSON.stringify([plannerEntityKey(entity), goal]);
  return {
    ...base,
    version: 'PLANNER_V2_M3_COMPATIBILITY_V1',
    goal,
    goalKey: key,
    projectionKey: key,
    workKey: JSON.stringify([key, base.evidenceRevision]),
    state,
    blockers: [{ state, code, recovery }],
    recovery: [recovery],
    financialReconciliationRequired: state === 'RECONCILIATION_REQUIRED',
  };
}
/** Backfill input is computed from current canonical facts; history cannot satisfy coverage. */
export function preparePlannerM3Frame(input: unknown): PlannerM3Frame {
  assertLegacyServerRuntime();
  const raw = input as {
    m41?: { version: string; authority: { authority: 'V1' | 'V2'; epoch: number } };
    m3: { version: string; capturedAt: string; frontier: unknown[]; history: PlannerM3History[] };
    snapshot: { products: Row[] };
  };
  const { snapshot } =
    input && typeof input === 'object' && 'm42a1' in input
      ? normalizePlannerV2M42A1(input)
      : input && typeof input === 'object' && 'm41' in input
        ? normalizePlannerV2M41(input)
        : normalizePlannerV2M2(input);
  if (
    raw.m3?.version !== 'PLANNER_V2_M3_READ_V1' ||
    raw.m3.capturedAt !== snapshot.capturedAt ||
    !Array.isArray(raw.m3.frontier) ||
    !Array.isArray(raw.m3.history)
  )
    throw Error('M3_READ_CONTRACT_INVALID');
  const decisions: PlannerV2LedgerDecision[] = [
    ...planPlannerV2(snapshot.targets, snapshot.capturedAt),
  ];
  const initial = decisions.length;
  const index = new Map<string, PlannerM3History>();
  for (const h of raw.m3.history) {
    const k = h.kind + ':' + h.id;
    if (index.has(k)) throw Error('M3_DUPLICATE_HISTORY');
    index.set(k, h);
  }
  const targetByKey = new Map(
    snapshot.targets.map((t) => [JSON.stringify([plannerEntityKey(t.entity), t.goal]), t]),
  );
  const agentGoals: Record<string, string[]> = {
    BRAND_CONNECTOR: ['DISCOVER_MODELS', 'MM'],
    MMV_DISCOVERY: ['DISCOVER_MMVS', 'MMV', 'RESOLVE_IDENTITY'],
    FIPE_DISCOVERY: ['FIPE'],
    PRODUCT_YEAR: ['MY'],
    PRICE_INTELLIGENCE: ['PRICE', 'PRICE_RESEARCH'],
    SPEC_INTELLIGENCE: ['SPEC', 'SPEC_RESEARCH'],
  };
  function refs(h: PlannerM3History, seen = new Set<string>()): string[] {
    const k = h.kind + ':' + h.id;
    if (seen.has(k)) return [];
    seen.add(k);
    const d = h.data,
      product = String(d.product_id ?? (d.subject as Row | undefined)?.productId ?? ''),
      mmv = String(d.mmv_id ?? (d.subject as Row | undefined)?.mmvId ?? '');
    const goals = h.kind === 'JOB' ? agentGoals[String(d.job_type)] : undefined;
    const direct = decisions
      .filter(
        (x) =>
          x.isObligation &&
          (!goals || goals.includes(x.goal)) &&
          ((x.entity.kind === 'PRODUCT' && x.entity.id === product) ||
            (x.entity.kind === 'MMV' && x.entity.id === mmv) ||
            (x.entity.kind === 'MM' && x.entity.id === String(d.model_id ?? ''))),
      )
      .map((x) => x.goalKey);
    // A product's shared goals belong to its canonical owner, not to a duplicate PRODUCT obligation.
    const projections = decisions
      .filter(
        (x) =>
          x.entity.kind === 'PRODUCT' &&
          x.entity.id === product &&
          (!goals || goals.includes(x.goal)),
      )
      .map((x) => x.goalKey);
    const parent = d.job_id
      ? index.get('JOB:' + String(d.job_id))
      : d.finding_id
        ? index.get('FINDING:' + String(d.finding_id))
        : null;
    const fromRun = d.run_id
      ? raw.m3.history
          .filter((x) => x.kind === 'JOB' && x.data.run_id === d.run_id)
          .flatMap((x) => refs(x, seen))
      : [];
    return [
      ...new Set([...direct, ...projections, ...(parent ? refs(parent, seen) : []), ...fromRun]),
    ].sort(cmp);
  }
  const histories: PlannerM3Item[] = [];
  const supplementalCounts: Record<string, number> = {};
  for (const h of raw.m3.history) {
    const d = h.data;
    let links = refs(h);
    let code: string | null = null,
      state:
        'WAITING_POLICY' | 'WAITING_DEPENDENCY' | 'RECONCILIATION_REQUIRED' | 'WAITING_CAPABILITY' =
        'WAITING_DEPENDENCY';
    if (h.kind === 'RESERVATION' && ['PENDING', 'UNKNOWN'].includes(String(d.status))) {
      code = 'PRESERVE_UNRESOLVED_FINANCIAL_EXPOSURE';
      state = 'RECONCILIATION_REQUIRED';
    } else if (h.kind === 'HANDOFF' && d.dispatch_enabled === false) {
      code = 'HISTORICAL_HANDOFF_DISPATCH_DISABLED';
      state = 'WAITING_POLICY';
    } else if (
      h.kind === 'REVIEW' &&
      !links.length &&
      !['DECIDED', 'RESOLVED'].includes(String(d.cached_status))
    ) {
      code = 'REVIEW_CANONICAL_ASSOCIATION_REQUIRED';
    } else if (h.kind === 'JOB' && ['RUNNING', 'QUEUED'].includes(String(d.status))) {
      code = 'PREVIOUS_EXECUTION_SCOPE_AND_LEASE_UNCERTIFIED';
      state = 'WAITING_CAPABILITY';
    }
    if (code) {
      const dec = supplemental(
        snapshot,
        h.kind,
        h.id,
        code,
        state,
        String(d.brand ?? (d.subject as Row | undefined)?.brand ?? '*'),
      );
      decisions.push(dec);
      links = [...new Set([...links, dec.goalKey])].sort(cmp);
      supplementalCounts[code] = (supplementalCounts[code] ?? 0) + 1;
    }
    histories.push({
      key: '1:' + h.kind + ':' + h.id,
      kind: 'HISTORY',
      data: {
        reference: h.kind + ':' + h.id,
        source: h,
        goalKeys: links,
        correlation: links.length ? 'EXACT_REFERENCE' : 'UNMAPPED_HISTORICAL_REFERENCE',
        satisfactionProof: false,
        recovery: links.length
          ? 'FOLLOW_OBLIGATION_RECOVERY'
          : 'REQUIRE_CANONICAL_SCOPE_BEFORE_ADOPTION',
      },
    });
  }
  const owners = new Map(decisions.filter((d) => d.isObligation).map((d) => [d.goalKey, d]));
  if (owners.size !== decisions.filter((d) => d.isObligation).length)
    throw Error('M3_DUPLICATE_OWNER');
  const items: PlannerM3Item[] = decisions.map((d) => {
    const owner = owners.get(d.goalKey);
    if (!owner) throw Error('M3_ORPHAN');
    const target = targetByKey.get(d.projectionKey);
    return {
      key: '0:' + d.projectionKey,
      kind: 'PROJECTION',
      data: {
        decision: d,
        ownerDecision: owner,
        evidence: target?.evidence ?? [],
        attempts: target?.attempts ?? [],
        review: target?.review ?? null,
        materializedMode: 'SHADOW',
        executionAuthorized: false,
      },
    };
  });
  items.push(...histories);
  items.sort((a, b) => cmp(a.key, b.key));
  const states: Record<string, number> = {};
  for (const d of decisions.filter((d) => d.isObligation))
    states[d.state] = (states[d.state] ?? 0) + 1;
  const digest = hash(items.map((x) => hash(plannerCanonicalJson(x))).join(''));
  return {
    metadata: {
      version: 'PLANNER_V2_M3_FRAME_V1',
      mode: 'SHADOW',
      authority: raw.m41?.version === 'PLANNER_V2_M43_READ_V1' ? raw.m41.authority.authority : 'V1',
      ...(raw.m41?.version === 'PLANNER_V2_M43_READ_V1' ? { epoch: raw.m41.authority.epoch } : {}),
      executionAuthorized: false,
      capturedAt: snapshot.capturedAt,
      policyVersion: snapshot.policyVersion,
      policyHash: snapshot.policyHash,
      count: items.length,
      digest,
      frontier: raw.m3.frontier,
    },
    items,
    summary: {
      canonicalProjections: initial,
      canonicalObligations:
        owners.size - Object.values(supplementalCounts).reduce((a, b) => a + b, 0),
      obligations: owners.size,
      history: histories.length,
      supplementalCounts,
      states,
      executionAuthorized: false,
    },
  };
}
