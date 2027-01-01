import { plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';

type Row = Record<string, unknown>;
const object = (v: unknown): Row => {
  if (!v || typeof v !== 'object' || Array.isArray(v)) throw Error('M43_EXECUTION_READ_INVALID');
  return v as Row;
};

/** Admission denial is durable recovery metadata, never an execution attempt or coverage. */
export function reconcilePlannerAdmissionState(
  targets: readonly PlannerTarget[],
  input: unknown,
  authority: Readonly<Record<string, unknown>>,
  capturedAt: string,
): readonly PlannerTarget[] {
  if (input === undefined) return targets;
  const context = object(input);
  if (
    context.version !== 'PLANNER_V2_ADMISSION_READ_V1' ||
    context.complete !== true ||
    !Array.isArray(context.outcomes)
  )
    throw Error('M44_ADMISSION_READ_INVALID');
  const now = Date.parse(capturedAt);
  if (!Number.isFinite(now)) throw Error('M44_ADMISSION_READ_INVALID');
  const seen = new Set<string>();
  const outcomes = context.outcomes.map((value) => {
    const a = object(value);
    if (
      typeof a.id !== 'string' ||
      seen.has(a.id) ||
      typeof a.goalKey !== 'string' ||
      !Number.isSafeInteger(a.epoch) ||
      !Number.isSafeInteger(a.policyVersion) ||
      typeof a.factsRevision !== 'string' ||
      typeof a.evidenceRevision !== 'string' ||
      typeof a.reason !== 'string' ||
      !/^[A-Z0-9_]{1,100}$/u.test(a.reason) ||
      typeof a.retryAt !== 'string' ||
      !Number.isFinite(Date.parse(a.retryAt)) ||
      !['WAITING_BUDGET', 'RETRY_WAIT'].includes(String(a.state)) ||
      a.recovery !== (a.state === 'WAITING_BUDGET' ? 'BUDGET_AVAILABLE' : 'RETRY_DEADLINE')
    )
      throw Error('M44_ADMISSION_READ_INVALID');
    seen.add(a.id);
    return a;
  });
  return targets.map((t) => {
    const key = JSON.stringify([plannerEntityKey(t.entity), t.goal]);
    const current = outcomes.filter(
      (a) =>
        authority.authority === 'V2' &&
        a.epoch === authority.epoch &&
        a.goalKey === key &&
        a.policyVersion === t.policy.version &&
        a.factsRevision === t.factsRevision &&
        a.evidenceRevision === t.evidenceRevision &&
        Date.parse(String(a.retryAt)) > now,
    );
    if (!current.length) return t;
    return {
      ...t,
      compatibilityBlockers: [
        ...(t.compatibilityBlockers ?? []),
        ...current.map((a) => ({
          state: a.state as 'WAITING_BUDGET' | 'RETRY_WAIT',
          code: a.state === 'WAITING_BUDGET' ? 'BLOCKED_BUDGET' : String(a.reason),
          recovery: {
            on: a.recovery as 'BUDGET_AVAILABLE' | 'RETRY_DEADLINE',
            notBefore: String(a.retryAt),
            detail:
              'Persisted admission denial; recheck the existing preflight after recovery. No job or send was authorized.',
          },
        })),
      ],
    };
  });
}

/** Exact immutable bindings supply attempt state, never evidence of domain coverage. */
export function reconcilePlannerExecutionState(
  targets: readonly PlannerTarget[],
  input: unknown,
  authority: Readonly<Record<string, unknown>>,
): readonly PlannerTarget[] {
  const context = object(input);
  if (
    context.version !== 'PLANNER_V2_EXECUTION_READ_V1' ||
    context.complete !== true ||
    !Array.isArray(context.attempts)
  )
    throw Error('M43_EXECUTION_READ_INVALID');
  const attempts = context.attempts.map(object);
  const seen = new Set<string>();
  for (const a of attempts) {
    if (
      typeof a.id !== 'string' ||
      seen.has(a.id) ||
      !Number.isSafeInteger(a.epoch) ||
      Number(a.epoch) < 1 ||
      !['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED'].includes(String(a.status)) ||
      typeof a.goalKey !== 'string' ||
      typeof a.evidenceRevision !== 'string'
    )
      throw Error('M43_EXECUTION_READ_INVALID');
    seen.add(a.id);
  }
  return targets.map((t) => {
    const key = JSON.stringify([plannerEntityKey(t.entity), t.goal]);
    const bound = attempts.filter((a) => a.goalKey === key);
    if (!bound.length) return t;
    const blockers = [...(t.compatibilityBlockers ?? [])];
    const mapped = bound.map((a): PlannerTarget['attempts'][number] => {
      const live = a.status === 'QUEUED' || a.status === 'RUNNING';
      const current = authority.authority === 'V2' && a.epoch === authority.epoch;
      const lease =
        typeof a.leaseUntil === 'string' && Number.isFinite(Date.parse(a.leaseUntil))
          ? a.leaseUntil
          : null;
      const admissionVerified =
        current &&
        a.status === 'QUEUED' &&
        a.factsRevision === t.factsRevision &&
        a.evidenceRevision === t.evidenceRevision;
      if (live && (!current || (a.status === 'QUEUED' ? !admissionVerified : !lease)))
        blockers.push({
          state: 'RECONCILIATION_REQUIRED',
          code: 'BOUND_EXECUTION_RECOVERY_REQUIRED',
          recovery: {
            on: 'FACT_CHANGE',
            notBefore: null,
            detail:
              'Reconcile the exact bound job; no adoption, duplicate admission or inferred completion.',
          },
        });
      const outcomes: Record<string, PlannerTarget['attempts'][number]['outcome']> = {
        BLOCKED_BUDGET: 'BLOCKED_BUDGET',
        SOURCE_UNAVAILABLE: 'SOURCE_UNAVAILABLE',
        INSUFFICIENT_EVIDENCE: 'INSUFFICIENT_EVIDENCE',
        AMBIGUOUS_IDENTITY: 'AMBIGUOUS_IDENTITY',
        TIMEOUT: 'TIMEOUT',
        INFRASTRUCTURE_FAILURE: 'INFRASTRUCTURE_FAILURE',
        PARTIAL: 'PARTIAL',
      };
      return {
        id: String(a.id),
        status: a.status as PlannerTarget['attempts'][number]['status'],
        evidenceRevision: String(a.evidenceRevision),
        outcome:
          a.unknownReservation === true ? 'UNKNOWN' : (outcomes[String(a.outcome)] ?? 'UNKNOWN'),
        paidSendRecorded: a.paidSendRecorded === true,
        unknownReservation: a.unknownReservation === true,
        retryAt: typeof a.retryAt === 'string' ? a.retryAt : null,
        leaseValidUntil: current && a.status === 'RUNNING' ? lease : null,
        admissionVerified,
        admissionCancelled: a.admissionCancelled === true,
      };
    });
    // Old readers may have observed these jobs without their binding. Replace only exact job IDs.
    const ids = new Set(mapped.map((a) => a.id));
    const retainedBlockers = blockers.filter((b) => {
      if (b.code === 'LIVE_EXECUTION_READ_REQUIRED')
        return t.attempts.some((a) => ['QUEUED', 'RUNNING'].includes(a.status) && !ids.has(a.id));
      if (b.code === 'EVIDENCE_SCOPE_MAPPING_REQUIRED' || b.code === 'LEGACY_PAID_NO_REPLAY')
        return t.attempts.some((a) => a.paidSendRecorded && !ids.has(a.id));
      return true;
    });
    return {
      ...t,
      attempts: [...t.attempts.filter((a) => !ids.has(a.id)), ...mapped],
      compatibilityBlockers: retainedBlockers,
    };
  });
}
