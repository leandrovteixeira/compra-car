import { type PlannerTarget } from '@compra-car/core/planner-v2';
type Row = Record<string, unknown>;
const row = (v: unknown): Row => {
  if (!v || typeof v !== 'object' || Array.isArray(v)) throw Error('M44_MANUAL_READ_INVALID');
  return v as Row;
};

/** Same ledger goals; attributed manual input is investigation evidence, never canonical coverage. */
export function reconcilePlannerManualState(
  targets: readonly PlannerTarget[],
  input: unknown,
  context: Readonly<Row>,
): readonly PlannerTarget[] {
  if (input === undefined) return targets;
  const c = row(input);
  if (
    c.version !== 'PLANNER_MANUAL_INTENTS_READ_V1' ||
    c.complete !== true ||
    !Array.isArray(c.intents) ||
    typeof c.workerReady !== 'boolean'
  )
    throw Error('M44_MANUAL_READ_INVALID');
  const ids = new Set<string>();
  const intents = c.intents.map((v) => {
    const i = row(v);
    if (
      typeof i.id !== 'string' ||
      !/^[a-f0-9-]{36}$/iu.test(i.id) ||
      ids.has(i.id) ||
      !['FIPE', 'WATCHER_SOURCES'].includes(String(i.kind)) ||
      typeof i.brand !== 'string' ||
      typeof i.canonicalValid !== 'boolean' ||
      typeof i.payloadDigest !== 'string' ||
      !/^[a-f0-9]{64}$/u.test(i.payloadDigest)
    )
      throw Error('M44_MANUAL_READ_INVALID');
    ids.add(i.id);
    return i;
  });
  if (!Array.isArray(context.schedules)) throw Error('M44_MANUAL_READ_INVALID');
  const schedules = context.schedules.map(row);
  return targets.map((t): PlannerTarget => {
    const i = intents.find((i) => t.entity.kind === 'SOURCE_OPPORTUNITY' && i.id === t.entity.id);
    if (!i) return t;
    if (t.entity.brand !== i.brand || t.goal !== 'RESOLVE_IDENTITY')
      throw Error('M44_MANUAL_READ_INVALID');
    const agent = i.kind === 'FIPE' ? 'FIPE_DISCOVERY' : 'MMV_DISCOVERY';
    const schedule = schedules.find((s) => s.agent === agent && s.brand === i.brand);
    const blockers = [...(t.compatibilityBlockers ?? [])].filter(
      (b) => b.code !== 'SCHEDULE_SCOPE_UNSUPPORTED' || !schedule,
    );
    const attempts = [...t.attempts];
    if (
      typeof i.boundJobId === 'string' &&
      i.boundPayloadDigest &&
      typeof i.boundJobStatus === 'string'
    ) {
      if (!['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED'].includes(i.boundJobStatus))
        throw Error('M44_MANUAL_READ_INVALID');
      attempts.push({
        id: i.boundJobId,
        status: i.boundJobStatus as 'QUEUED' | 'RUNNING' | 'COMPLETED' | 'FAILED',
        evidenceRevision: 'MANUAL:' + String(i.boundPayloadDigest),
        outcome: 'UNKNOWN',
        paidSendRecorded: i.boundPaidSend === true,
        unknownReservation: i.boundUnknown === true,
        retryAt: null,
        leaseValidUntil: null,
      });
      if (['QUEUED', 'RUNNING'].includes(i.boundJobStatus))
        blockers.push({
          state: 'RECONCILIATION_REQUIRED',
          code: 'LIVE_EXECUTION_READ_REQUIRED',
          recovery: {
            on: 'FACT_CHANGE',
            notBefore: null,
            detail: 'Reconcile the exact bound manual investigation; do not create another job.',
          },
        });
    }
    return {
      ...t,
      evidenceRevision: 'MANUAL:' + i.payloadDigest,
      sourceAvailable: i.canonicalValid === true,
      attempts,
      capabilities: [
        {
          id: i.kind === 'FIPE' ? 'existing-fipe' : 'ENTITY_SOURCE_RESEARCH',
          version: i.kind === 'FIPE' ? 'MANUAL_INTENT_V1' : 'V1',
          goal: t.goal,
          scopes: ['SOURCE_OPPORTUNITY'],
          available: c.workerReady === true,
          requiresProduct: false,
          requiresCanonicalMy: false,
          financialClass: 'ZERO_PROVIDER',
        },
      ],
      policy: {
        ...t.policy,
        enabled: schedule?.policy_reason === 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK',
        schedule: schedule ? (schedule.is_open === true ? 'OPEN' : 'CLOSED') : 'UNKNOWN',
        nextWindowAt: typeof schedule?.next_at === 'string' ? schedule.next_at : null,
      },
      compatibilityBlockers: blockers,
    };
  });
}
