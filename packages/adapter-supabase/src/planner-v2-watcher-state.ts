import { plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';
type Row = Record<string, unknown>;
const row = (v: unknown): Row => {
  if (!v || typeof v !== 'object' || Array.isArray(v)) throw Error('M44_WATCHER_READ_INVALID');
  return v as Row;
};

/** Secondary article analysis is bounded investigation, never manufacturer/application proof. */
export function reconcilePlannerWatcherState(
  targets: readonly PlannerTarget[],
  input: unknown,
): readonly PlannerTarget[] {
  if (input === undefined) return targets;
  const c = row(input),
    schedule = row(c.schedule);
  if (
    c.version !== 'WATCHER_LEDGER_SOURCE_V1' ||
    c.complete !== true ||
    typeof c.enabled !== 'boolean' ||
    typeof c.workerReady !== 'boolean' ||
    !Array.isArray(c.scopes)
  )
    throw Error('M44_WATCHER_READ_INVALID');
  const seen = new Set<string>();
  const scopes = c.scopes.map((v) => {
    const s = row(v);
    if (
      typeof s.id !== 'string' ||
      !/^[a-f0-9-]{36}$/iu.test(s.id) ||
      seen.has(s.id) ||
      typeof s.brand !== 'string'
    )
      throw Error('M44_WATCHER_READ_INVALID');
    seen.add(s.id);
    if (
      s.revisionId !== null &&
      (typeof s.revisionId !== 'string' ||
        !/^[a-f0-9-]{36}$/iu.test(s.revisionId) ||
        typeof s.sourceFingerprint !== 'string' ||
        !/^watcher-evidence\/1:sha256:[a-f0-9]{64}$/u.test(s.sourceFingerprint) ||
        typeof s.requestHash !== 'string' ||
        !/^[a-f0-9]{64}$/u.test(s.requestHash) ||
        typeof s.maximumUsd !== 'number' ||
        s.maximumUsd <= 0 ||
        s.maximumUsd > 0.005)
    )
      throw Error('M44_WATCHER_READ_INVALID');
    return s;
  });
  return targets.map((t): PlannerTarget => {
    const s = scopes.find((s) => t.entity.kind === 'SOURCE_OPPORTUNITY' && t.entity.id === s.id);
    if (!s) return t;
    if (t.entity.brand !== s.brand || t.goal !== 'RESOLVE_IDENTITY')
      throw Error('M44_WATCHER_READ_INVALID');
    const present = s.revisionId !== null;
    const evidenceRevision = present
      ? 'WATCHER:' + String(s.sourceFingerprint)
      : 'WATCHER:AWAITING_SOURCE';
    const blockers = [...(t.compatibilityBlockers ?? [])].filter(
      (b) => !['SCHEDULE_SCOPE_UNSUPPORTED'].includes(b.code),
    );
    if (typeof s.previousJobId === 'string')
      blockers.push({
        state: 'RECONCILIATION_REQUIRED',
        code: 'WATCHER_PREVIOUS_EXECUTION_RECONCILIATION_REQUIRED',
        recovery: {
          on: 'FINANCIAL_RECONCILIATION',
          notBefore: null,
          detail:
            'Recover the recorded previous Watcher execution; never send the same article twice.',
        },
      });
    return {
      ...t,
      evidenceRevision,
      sourceAvailable: present,
      compatibilityBlockers: blockers,
      capabilities: [
        {
          id: 'existing-watcher',
          version: 'WATCHER_FLIGHT_V1',
          goal: t.goal,
          scopes: ['SOURCE_OPPORTUNITY'],
          available: c.workerReady === true,
          requiresProduct: false,
          requiresCanonicalMy: false,
          financialClass: 'PREFLIGHT_REQUIRED',
        },
      ],
      policy: {
        ...t.policy,
        enabled: c.enabled === true,
        maximumAttempts: 1,
        schedule: schedule.allowed === true ? 'OPEN' : 'CLOSED',
        nextWindowAt: typeof schedule.nextAt === 'string' ? schedule.nextAt : null,
      },
      evidence: present
        ? [
            ...t.evidence,
            {
              version: 'PLANNER_EVIDENCE_V1',
              semanticRevision: evidenceRevision,
              reference: 'watcher-article-revision:' + String(s.revisionId),
              entityKey: plannerEntityKey(t.entity),
              goals: [t.goal],
              validatedFactsRevision: t.factsRevision,
              authority: 'SECONDARY',
              snapshotDigest: String(s.sourceFingerprint).slice(-64),
              verifier: 'WATCHER_ARTICLE_FINGERPRINT_V1',
              verdict: 'VERIFIED',
              applicableModelYears: null,
            },
          ]
        : t.evidence,
    };
  });
}
