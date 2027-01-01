import { plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';

type Row = Record<string, unknown>;
const object = (v: unknown): Row => {
  if (!v || typeof v !== 'object' || Array.isArray(v)) throw Error('M43_EXECUTION_READ_INVALID');
  return v as Row;
};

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
        outcome: outcomes[String(a.outcome)] ?? 'UNKNOWN',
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
      if (b.code === 'EVIDENCE_SCOPE_MAPPING_REQUIRED')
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
