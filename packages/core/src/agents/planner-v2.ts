/** M1: pure shadow decisions. This module has no clock, I/O or execution authority. */
export const PLANNER_V2_CONTRACT = 'PLANNER_V2_M1' as const;
export type PlannerEntityKind =
  'BRAND' | 'MM' | 'MMV' | 'MMV_MY' | 'PRODUCT' | 'SOURCE_OPPORTUNITY';
export type PlannerGoal =
  | 'DISCOVER_MODELS'
  | 'DISCOVER_MMVS'
  | 'RESOLVE_IDENTITY'
  | 'MM'
  | 'MMV'
  | 'FIPE'
  | 'MY'
  | 'PRICE'
  | 'SPEC'
  | 'PRICE_RESEARCH'
  | 'SPEC_RESEARCH';
export type PlannerCoverageState =
  'UNKNOWN' | 'MISSING' | 'PARTIAL' | 'VERIFIED' | 'STALE' | 'CONFLICTING' | 'NOT_APPLICABLE';
export type PlannerObligationState =
  | 'READY'
  | 'DISPATCHED'
  | 'RUNNING'
  | 'WAITING_DEPENDENCY'
  | 'WAITING_EVIDENCE'
  | 'WAITING_HUMAN'
  | 'WAITING_SCHEDULE'
  | 'WAITING_BUDGET'
  | 'WAITING_CAPABILITY'
  | 'WAITING_POLICY'
  | 'RETRY_WAIT'
  | 'RECONCILIATION_REQUIRED'
  | 'SATISFIED';
export interface PlannerEntityRef {
  readonly kind: PlannerEntityKind;
  readonly id: string;
  readonly brand: string;
  readonly market: string;
}
export interface PlannerProof {
  readonly reference: string;
  readonly entityKey: string;
  readonly goal: PlannerGoal;
  readonly verifier: string;
  readonly factRevision: string;
  readonly validFrom: string | null;
  /** Exclusive timestamp, unlike inclusive commercial ends_on. */
  readonly validUntil: string | null;
}
export interface PlannerCoverage {
  readonly state: PlannerCoverageState;
  readonly proofs: readonly PlannerProof[];
  readonly confirmed: number;
  readonly required: number | null;
  readonly notApplicableBasis: string | null;
}
export interface PlannerEvidenceEnvelope {
  readonly version: 'PLANNER_EVIDENCE_V1';
  readonly semanticRevision: string;
  readonly reference: string;
  readonly entityKey: string;
  readonly goals: readonly PlannerGoal[];
  readonly validatedFactsRevision: string;
  readonly authority: 'OFFICIAL' | 'SECONDARY' | 'OPERATOR_REFERENCE' | 'UNKNOWN';
  readonly snapshotDigest: string | null;
  readonly verifier: string | null;
  readonly verdict: 'VERIFIED' | 'INSUFFICIENT' | 'CONFLICTING' | 'UNVERIFIED';
  readonly applicableModelYears: readonly number[] | null;
}
export interface PlannerAttempt {
  readonly id: string;
  readonly evidenceRevision: string;
  readonly status: 'QUEUED' | 'RUNNING' | 'COMPLETED' | 'FAILED';
  readonly outcome:
    | 'APPLIED'
    | 'PARTIAL'
    | 'INSUFFICIENT_EVIDENCE'
    | 'SOURCE_UNAVAILABLE'
    | 'AMBIGUOUS_IDENTITY'
    | 'BLOCKED_BUDGET'
    | 'TIMEOUT'
    | 'INFRASTRUCTURE_FAILURE'
    | 'UNKNOWN';
  readonly paidSendRecorded: boolean;
  readonly unknownReservation: boolean;
  readonly retryAt: string | null;
  /** Only a verified live lease/exact scope can imply execution in progress. */
  readonly leaseValidUntil: string | null;
  /** Exact current-epoch immutable admission; it is not an execution lease or coverage proof. */
  readonly admissionVerified?: boolean;
  readonly admissionCancelled?: boolean;
}
export interface PlannerRecovery {
  readonly on:
    | 'FACT_CHANGE'
    | 'NEW_EVIDENCE'
    | 'SOURCE_RECOVERY'
    | 'POLICY_CHANGE'
    | 'CAPABILITY_CHANGE'
    | 'BUDGET_AVAILABLE'
    | 'FINANCIAL_RECONCILIATION'
    | 'HUMAN_DECISION'
    | 'SCHEDULE_WINDOW'
    | 'RETRY_DEADLINE';
  readonly detail: string;
  readonly notBefore: string | null;
}
export interface PlannerBlocker {
  readonly state: Exclude<PlannerObligationState, 'READY' | 'DISPATCHED' | 'RUNNING' | 'SATISFIED'>;
  readonly code: string;
  readonly recovery: PlannerRecovery;
}
export interface PlannerCapability {
  readonly id: string;
  readonly version: string;
  readonly goal: PlannerGoal;
  readonly scopes: readonly PlannerEntityKind[];
  readonly available: boolean;
  readonly requiresProduct: boolean;
  readonly requiresCanonicalMy: boolean;
  readonly financialClass: 'ZERO_PROVIDER' | 'PREFLIGHT_REQUIRED';
}
export interface PlannerTarget {
  readonly entity: PlannerEntityRef;
  /** Null owns its obligation. A projection points at its canonical owner, never creates a second obligation. */
  readonly obligationOwner?: PlannerEntityRef;
  readonly goal: PlannerGoal;
  readonly factsRevision: string;
  readonly evidenceRevision: string;
  readonly identity: {
    readonly mm: boolean;
    readonly mmv: boolean;
    readonly canonicalMy: boolean;
    readonly product: boolean;
  };
  readonly coverage: PlannerCoverage;
  readonly evidence: readonly PlannerEvidenceEnvelope[];
  readonly sourceAvailable: boolean | null;
  readonly attempts: readonly PlannerAttempt[];
  readonly policy: {
    readonly version: number;
    readonly enabled: boolean;
    readonly maximumAttempts: number;
    readonly schedule: 'OPEN' | 'CLOSED' | 'UNKNOWN';
    readonly nextWindowAt: string | null;
  };
  readonly budget: 'DENIED' | 'UNKNOWN';
  readonly budgetRetryAt: string | null;
  readonly capabilities: readonly PlannerCapability[];
  readonly review: {
    readonly reference: string;
    readonly validatedFactsRevision: string;
    readonly executable: boolean;
  } | null;
  /** M2 read compatibility; absent preserves the approved M1 input contract. */
  readonly compatibilityBlockers?: readonly PlannerBlocker[];
  readonly applicationProofRequired?: boolean;
}
export interface PlannerSatisfaction {
  readonly predicateVersion: 'COVERAGE_V1';
  readonly factsRevision: string;
  readonly proofReferences: readonly string[];
}
export interface PlannerDecision {
  readonly version: typeof PLANNER_V2_CONTRACT;
  readonly mode: 'SHADOW';
  readonly authority: 'V1';
  readonly executionAuthorized: false;
  readonly persisted: false;
  readonly entity: PlannerEntityRef;
  readonly goal: PlannerGoal;
  readonly goalKey: string;
  readonly projectionKey: string;
  readonly isObligation: boolean;
  readonly workKey: string;
  readonly factsRevision: string;
  readonly evidenceRevision: string;
  readonly policyVersion: number;
  readonly evaluatedAt: string;
  readonly coverage: PlannerCoverage;
  readonly workRequired: boolean;
  readonly logicalEligibility: boolean;
  readonly state: PlannerObligationState;
  readonly blockers: readonly PlannerBlocker[];
  readonly recovery: readonly PlannerRecovery[];
  readonly nextAssessmentAt: string | null;
  readonly capability: string | null;
  readonly financialClass: 'ZERO_PROVIDER' | 'PREFLIGHT_REQUIRED' | 'UNRESOLVED';
  readonly financialReconciliationRequired: boolean;
  readonly attemptIds: readonly string[];
  readonly actionability: 'NONE' | 'HUMAN_DECISION';
  readonly satisfaction: PlannerSatisfaction | null;
}

export function plannerEntityKey(ref: PlannerEntityRef): string {
  return JSON.stringify([ref.market, ref.brand, ref.kind, ref.id]);
}
function timestamp(value: string): number {
  const n = Date.parse(value);
  if (!Number.isFinite(n)) throw new Error('PLANNER_V2_INVALID_TIMESTAMP');
  return n;
}
function ordered<T>(items: readonly T[]): T[] {
  return [...items].sort((a, b) => JSON.stringify(a).localeCompare(JSON.stringify(b), 'en'));
}
function block(
  state: PlannerBlocker['state'],
  code: string,
  on: PlannerRecovery['on'],
  detail: string,
  notBefore: string | null = null,
): PlannerBlocker {
  if (notBefore !== null) timestamp(notBefore);
  return { state, code, recovery: { on, detail, notBefore } };
}
function normalizeCoverage(t: PlannerTarget, now: number): PlannerCoverage {
  const proofs = ordered(
    t.coverage.proofs.filter(
      (p) =>
        p.entityKey === plannerEntityKey(t.entity) &&
        p.goal === t.goal &&
        p.factRevision === t.factsRevision &&
        p.verifier.length > 0 &&
        p.reference.length > 0 &&
        (p.validFrom === null || timestamp(p.validFrom) <= now) &&
        (p.validUntil === null || timestamp(p.validUntil) > now),
    ),
  );
  let state = t.coverage.state;
  if (
    t.evidence.some(
      (e) =>
        e.entityKey === plannerEntityKey(t.entity) &&
        e.goals.includes(t.goal) &&
        e.validatedFactsRevision === t.factsRevision &&
        e.verdict === 'CONFLICTING',
    )
  )
    state = 'CONFLICTING';
  if (state === 'VERIFIED' && proofs.length === 0)
    state = t.coverage.proofs.length ? 'STALE' : 'UNKNOWN';
  if (state === 'NOT_APPLICABLE' && (!t.coverage.notApplicableBasis || proofs.length === 0))
    state = 'UNKNOWN';
  if (
    t.goal === 'SPEC' &&
    state === 'VERIFIED' &&
    (t.coverage.required === null || t.coverage.confirmed < t.coverage.required)
  )
    state = 'PARTIAL';
  return { ...t.coverage, state, proofs };
}
/** Returns a proposed obligation, never a job or financial authorization. */
export function decidePlannerV2(t: PlannerTarget, evaluatedAt: string): PlannerDecision {
  const now = timestamp(evaluatedAt);
  if (
    !t.entity.id ||
    !t.entity.brand ||
    !t.entity.market ||
    !t.factsRevision ||
    !t.evidenceRevision ||
    !Number.isSafeInteger(t.policy.maximumAttempts) ||
    t.policy.maximumAttempts < 1
  ) {
    throw new Error('PLANNER_V2_INVALID_TARGET');
  }
  if (
    t.obligationOwner &&
    (t.obligationOwner.market !== t.entity.market || t.obligationOwner.brand !== t.entity.brand)
  ) {
    throw new Error('PLANNER_V2_INVALID_OBLIGATION_SCOPE');
  }
  const projectionKey = JSON.stringify([plannerEntityKey(t.entity), t.goal]);
  const goalKey = JSON.stringify([plannerEntityKey(t.obligationOwner ?? t.entity), t.goal]);
  const coverage = normalizeCoverage(t, now);
  const attempts = ordered(t.attempts);
  const unknown = attempts.some((a) => a.unknownReservation);
  const satisfied = coverage.state === 'VERIFIED' || coverage.state === 'NOT_APPLICABLE';
  const blockers: PlannerBlocker[] = satisfied ? [] : [...(t.compatibilityBlockers ?? [])];
  let logicalEligibility = !satisfied;
  const needsMmv = ['FIPE', 'MY', 'PRICE', 'SPEC'].includes(t.goal);
  if (
    !satisfied &&
    ((needsMmv && !t.identity.mmv) ||
      (t.goal === 'PRICE_RESEARCH' && !t.identity.mmv && !t.identity.mm) ||
      (['DISCOVER_MMVS', 'MMV'].includes(t.goal) && !t.identity.mm) ||
      (t.goal === 'SPEC_RESEARCH' && !t.identity.mm && !t.identity.mmv) ||
      (['PRICE', 'SPEC'].includes(t.goal) && (!t.identity.canonicalMy || !t.identity.product)))
  ) {
    logicalEligibility = false;
    blockers.push(
      block(
        'WAITING_DEPENDENCY',
        'CANONICAL_SCOPE_REQUIRED',
        'FACT_CHANGE',
        'Resolve the canonical identity/applicability required by this goal.',
      ),
    );
  }
  const caps = ordered(
    t.capabilities.filter(
      (c) =>
        c.goal === t.goal &&
        c.available &&
        c.scopes.includes(t.entity.kind) &&
        (!c.requiresProduct || t.identity.product) &&
        (!c.requiresCanonicalMy || t.identity.canonicalMy),
    ),
  );
  // A deterministic adapter must be considered before an adapter that could send paid AI.
  caps.sort(
    (a, b) =>
      Number(a.financialClass !== 'ZERO_PROVIDER') - Number(b.financialClass !== 'ZERO_PROVIDER'),
  );
  const cap = caps[0] ?? null;
  if (!satisfied) {
    if (
      t.applicationProofRequired &&
      ['PRICE', 'SPEC'].includes(t.goal) &&
      !(t.review?.executable && t.review.validatedFactsRevision === t.factsRevision)
    ) {
      blockers.push(
        block(
          'WAITING_EVIDENCE',
          'VALIDATED_APPLICATION_REQUIRED',
          'NEW_EVIDENCE',
          'Obtain a domain-verified actionable review; research eligibility never authorizes publication.',
        ),
      );
    }
    if (!t.policy.enabled)
      blockers.push(
        block(
          'WAITING_POLICY',
          'POLICY_DISABLED',
          'POLICY_CHANGE',
          'Wait for an authorized scope/agent activation.',
        ),
      );
    if (
      coverage.state === 'CONFLICTING' ||
      t.evidence.some(
        (e) =>
          e.verdict === 'CONFLICTING' &&
          e.entityKey === plannerEntityKey(t.entity) &&
          e.goals.includes(t.goal) &&
          e.validatedFactsRevision === t.factsRevision,
      )
    ) {
      blockers.push(
        block(
          'WAITING_EVIDENCE',
          'CONFLICTING_EVIDENCE',
          'NEW_EVIDENCE',
          'Resolve contradictory evidence without applying a guessed fact.',
        ),
      );
    }
    if (t.sourceAvailable === false)
      blockers.push(
        block(
          'WAITING_EVIDENCE',
          'SOURCE_MISSING',
          'NEW_EVIDENCE',
          'Supply an authorized source or documented operator evidence.',
        ),
      );
    if (t.sourceAvailable === null)
      blockers.push(
        block(
          'WAITING_CAPABILITY',
          'SOURCE_READ_CONTRACT_REQUIRED',
          'CAPABILITY_CHANGE',
          'Read source eligibility through a verified domain adapter.',
        ),
      );
    if (!cap)
      blockers.push(
        block(
          'WAITING_CAPABILITY',
          'EXECUTOR_SCOPE_UNSUPPORTED',
          'CAPABILITY_CHANGE',
          'Deploy a versioned capability for this goal and canonical scope; never fabricate a product.',
        ),
      );
    if (t.policy.schedule === 'UNKNOWN')
      blockers.push(
        block(
          'WAITING_CAPABILITY',
          'SCHEDULE_READ_CONTRACT_REQUIRED',
          'CAPABILITY_CHANGE',
          'Read the effective Flight Control window without mutating scheduling state.',
        ),
      );
    if (t.policy.schedule === 'CLOSED')
      blockers.push(
        block(
          'WAITING_SCHEDULE',
          'OUTSIDE_WINDOW',
          'SCHEDULE_WINDOW',
          'Wait for the existing authorized window.',
          t.policy.nextWindowAt,
        ),
      );
    if (cap?.financialClass === 'PREFLIGHT_REQUIRED' && t.budget === 'DENIED')
      blockers.push(
        block(
          'WAITING_BUDGET',
          'BLOCKED_BUDGET',
          'BUDGET_AVAILABLE',
          'Reassess with the financial controller when capacity becomes available.',
          t.budgetRetryAt,
        ),
      );
    if (unknown)
      blockers.push(
        block(
          'RECONCILIATION_REQUIRED',
          'UNKNOWN_RESERVATION',
          'FINANCIAL_RECONCILIATION',
          'Reconcile actual usage; never replay an uncertain send.',
        ),
      );
    const same = attempts.filter((a) => a.evidenceRevision === t.evidenceRevision);
    if (same.some((a) => a.paidSendRecorded))
      blockers.push(
        block(
          'WAITING_EVIDENCE',
          'UNCHANGED_PAID_EVIDENCE',
          'NEW_EVIDENCE',
          'Reuse the measured receipt; do not resend unchanged evidence.',
        ),
      );
    const failed = same.filter(
      (a) =>
        a.status === 'FAILED' &&
        !(a.admissionCancelled === true && !a.paidSendRecorded && !a.unknownReservation),
    );
    if (failed.length >= t.policy.maximumAttempts)
      blockers.push(
        block(
          'WAITING_EVIDENCE',
          'ATTEMPTS_EXHAUSTED',
          'NEW_EVIDENCE',
          'A changed source/evidence or an explicitly eligible refresh must be assessed under current limits.',
        ),
      );
    const retryDates = failed
      .flatMap((a) => (a.retryAt && timestamp(a.retryAt) > now ? [a.retryAt] : []))
      .sort();
    if (retryDates.length)
      blockers.push(
        block(
          'RETRY_WAIT',
          'RETRY_NOT_DUE',
          'RETRY_DEADLINE',
          'Wait for bounded backoff and then recheck policy/window.',
          retryDates[retryDates.length - 1],
        ),
      );
    const negative = same.some((a) => a.status === 'COMPLETED' && a.outcome !== 'APPLIED');
    if (negative)
      blockers.push(
        block(
          'WAITING_EVIDENCE',
          'OUTCOME_NOT_SATISFACTION',
          'NEW_EVIDENCE',
          'Obtain new evidence or an eligible scheduled refresh; completed/partial/negative outcomes do not satisfy coverage.',
        ),
      );
    const unresolvedFailure = failed.find((a) => a.retryAt === null);
    if (unresolvedFailure && failed.length < t.policy.maximumAttempts) {
      const budget = unresolvedFailure.outcome === 'BLOCKED_BUDGET';
      blockers.push(
        block(
          budget ? 'WAITING_BUDGET' : 'WAITING_EVIDENCE',
          'FAILURE_RECOVERY_REQUIRED',
          budget ? 'BUDGET_AVAILABLE' : 'SOURCE_RECOVERY',
          'Recover the classified source/infrastructure condition before another admission.',
        ),
      );
    }
  }
  const review =
    !satisfied && t.review?.executable && t.review.validatedFactsRevision === t.factsRevision;
  const live = attempts.filter(
    (a) =>
      (a.status === 'RUNNING' || a.status === 'QUEUED') &&
      a.leaseValidUntil !== null &&
      timestamp(a.leaseValidUntil) > now,
  );
  const admitted = attempts.some((a) => a.status === 'QUEUED' && a.admissionVerified === true);
  const admissionBlocked = admitted && blockers.length > 0;
  const priority: readonly PlannerObligationState[] = [
    'RECONCILIATION_REQUIRED',
    'WAITING_POLICY',
    'WAITING_DEPENDENCY',
    'WAITING_EVIDENCE',
    'WAITING_CAPABILITY',
    'WAITING_BUDGET',
    'RETRY_WAIT',
    'WAITING_SCHEDULE',
  ];
  const state: PlannerObligationState = satisfied
    ? 'SATISFIED'
    : review
      ? 'WAITING_HUMAN'
      : unknown
        ? 'RECONCILIATION_REQUIRED'
        : live.some((a) => a.status === 'RUNNING')
          ? 'RUNNING'
          : live.length || (admitted && !admissionBlocked)
            ? 'DISPATCHED'
            : (priority.find((s) => blockers.some((b) => b.state === s)) ?? 'READY');
  const recovery = satisfied
    ? []
    : review
      ? [
          {
            on: 'HUMAN_DECISION' as const,
            detail: `Apply a revalidated decision through ${t.review!.reference}.`,
            notBefore: null,
          },
        ]
      : live.length && !unknown
        ? [
            {
              on: 'RETRY_DEADLINE' as const,
              detail: 'Reconcile the exact execution outcome or expired lease.',
              notBefore: live.map((a) => a.leaseValidUntil!).sort()[0],
            },
          ]
        : admitted && !admissionBlocked
          ? [
              {
                on: 'FACT_CHANGE' as const,
                detail:
                  'Resume the exact admitted job through the existing fenced claim; never admit a duplicate.',
                notBefore: null,
              },
            ]
          : blockers.length
            ? ordered(blockers.map((b) => b.recovery))
            : [
                {
                  on: 'SCHEDULE_WINDOW' as const,
                  detail: 'V1 alone may admit this proposed work under its current controls.',
                  notBefore: evaluatedAt,
                },
              ];
  const deadlines = recovery
    .flatMap((r) => (r.notBefore ? [r.notBefore] : []))
    .sort((a, b) => timestamp(a) - timestamp(b));
  return {
    version: PLANNER_V2_CONTRACT,
    mode: 'SHADOW',
    authority: 'V1',
    executionAuthorized: false,
    persisted: false,
    entity: t.entity,
    goal: t.goal,
    goalKey,
    projectionKey,
    isObligation: projectionKey === goalKey,
    // Neither policy version, planner version nor poll time resets paid deduplication.
    workKey: JSON.stringify([goalKey, t.evidenceRevision]),
    factsRevision: t.factsRevision,
    evidenceRevision: t.evidenceRevision,
    policyVersion: t.policy.version,
    evaluatedAt,
    coverage,
    workRequired: !satisfied,
    logicalEligibility,
    state,
    blockers: ordered(blockers),
    recovery,
    nextAssessmentAt: deadlines[0] ?? null,
    capability: cap ? `${cap.id}@${cap.version}` : null,
    financialClass: cap?.financialClass ?? 'UNRESOLVED',
    financialReconciliationRequired: unknown,
    attemptIds: attempts.map((a) => a.id),
    actionability: review ? 'HUMAN_DECISION' : 'NONE',
    satisfaction: satisfied
      ? {
          predicateVersion: 'COVERAGE_V1',
          factsRevision: t.factsRevision,
          proofReferences: coverage.proofs.map((p) => p.reference).sort(),
        }
      : null,
  };
}

/** Logical obligations only. Duplicate conflicting inputs are rejected, never silently merged. */
export function planPlannerV2(
  targets: readonly PlannerTarget[],
  evaluatedAt: string,
): readonly PlannerDecision[] {
  const result = new Map<string, PlannerDecision>();
  for (const target of targets) {
    const decision = decidePlannerV2(target, evaluatedAt);
    const prior = result.get(decision.projectionKey);
    if (prior && JSON.stringify(prior) !== JSON.stringify(decision))
      throw new Error('PLANNER_V2_CONFLICTING_GOAL_INPUT');
    result.set(decision.projectionKey, decision);
  }
  const decisions = [...result.values()].sort((a, b) =>
    a.projectionKey.localeCompare(b.projectionKey, 'en'),
  );
  const owners = new Set(decisions.filter((d) => d.isObligation).map((d) => d.goalKey));
  if (decisions.some((d) => !owners.has(d.goalKey)))
    throw new Error('PLANNER_V2_ORPHAN_PROJECTION');
  return decisions;
}
