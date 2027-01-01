/** Pure wire contract. Authority never grants budget or permission to publish. */
export const PLANNER_AUTHORITY_PROTOCOL = 'PLANNER_AUTHORITY_V1' as const;
export type PlannerAuthority = 'V1' | 'DRAINING' | 'V2';
export interface PlannerAuthorityToken {
  readonly protocol: typeof PLANNER_AUTHORITY_PROTOCOL;
  readonly authority: PlannerAuthority;
  readonly epoch: number;
}

export interface PlannerExecutionContext {
  readonly jobId: string;
  readonly leaseToken: string;
  readonly boot: string;
  readonly commit: string;
}
let executionReader: (() => PlannerExecutionContext | undefined) | undefined;
/** Installed by the existing server Worker; async isolation is provided by its runtime. */
export function installPlannerExecutionReader(reader: () => PlannerExecutionContext | undefined) {
  const previous = executionReader;
  executionReader = reader;
  return () => {
    executionReader = previous;
  };
}
export function plannerExecutionHeaders(): Record<string, string> {
  const c = executionReader?.();
  if (!c) return {};
  const uuid = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/iu;
  if (
    !uuid.test(c.jobId) ||
    !uuid.test(c.leaseToken) ||
    !/^[a-f0-9]{40}$/u.test(c.commit) ||
    !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[.]\d{3}Z$/u.test(c.boot)
  )
    throw Error('PLANNER_EXECUTION_CONTEXT_INVALID');
  return {
    'x-bootsy-job': c.jobId,
    'x-bootsy-lease': c.leaseToken,
    'x-bootsy-worker-boot': c.boot,
    'x-bootsy-worker-commit': c.commit,
  };
}
export interface PlannerAuthorityState {
  readonly authority: PlannerAuthority;
  readonly epoch: number;
  readonly revision: number;
  readonly phase: 'M4_1' | 'CUTOVER_REHEARSAL';
}
export function validatePlannerAuthorityToken(value: PlannerAuthorityToken): void {
  if (
    value.protocol !== PLANNER_AUTHORITY_PROTOCOL ||
    !['V1', 'V2', 'DRAINING'].includes(value.authority) ||
    !Number.isSafeInteger(value.epoch) ||
    value.epoch < 1
  )
    throw new Error('PLANNER_AUTHORITY_TOKEN_INVALID');
}
export function plannerAuthorityHeaders(token: PlannerAuthorityToken): Record<string, string> {
  validatePlannerAuthorityToken(token);
  return {
    'x-bootsy-protocol': token.protocol,
    'x-bootsy-authority': token.authority,
    'x-bootsy-epoch': String(token.epoch),
  };
}
/** Missing tokens have one fixed legacy identity; never refresh from current state. */
export function legacyPlannerAuthorityToken(): PlannerAuthorityToken {
  return { protocol: PLANNER_AUTHORITY_PROTOCOL, authority: 'V1', epoch: 1 };
}
/** Deployment configuration only. Never discover/adopt the latest database epoch. */
export function configuredPlannerAuthority(
  authority?: string,
  epoch?: string,
  requireExplicit = false,
): PlannerAuthorityToken {
  if (requireExplicit && (authority === undefined || epoch === undefined))
    throw Error('PLANNER_AUTHORITY_CONFIGURATION_REQUIRED');
  if (authority === undefined && epoch === undefined) return legacyPlannerAuthorityToken();
  if (
    !['V1', 'V2', 'DRAINING'].includes(authority ?? '') ||
    !/^[1-9][0-9]{0,15}$/u.test(epoch ?? '')
  )
    throw Error('PLANNER_AUTHORITY_CONFIGURATION_INVALID');
  const token: PlannerAuthorityToken = {
    protocol: PLANNER_AUTHORITY_PROTOCOL,
    authority: authority as PlannerAuthority,
    epoch: Number(epoch),
  };
  validatePlannerAuthorityToken(token);
  return token;
}
export function assertPlannerAuthority(
  state: PlannerAuthorityState,
  token: PlannerAuthorityToken,
): void {
  validatePlannerAuthorityToken(token);
  if (state.phase === 'M4_1' && token.authority !== 'V1')
    throw new Error('PLANNER_V2_DISPATCH_FORBIDDEN');
  if (state.authority === 'DRAINING') throw new Error('PLANNER_AUTHORITY_DRAINING');
  if (state.authority !== token.authority || state.epoch !== token.epoch)
    throw new Error('PLANNER_AUTHORITY_STALE');
}
/** A rollback advances epoch, too. It must never revive an earlier producer. */
export function compareAndSwapPlannerAuthority(
  current: PlannerAuthorityState,
  expected: Pick<PlannerAuthorityState, 'epoch' | 'revision' | 'authority'>,
  next: PlannerAuthority,
): PlannerAuthorityState {
  if (
    current.epoch !== expected.epoch ||
    current.revision !== expected.revision ||
    current.authority !== expected.authority
  )
    throw new Error('PLANNER_AUTHORITY_CAS_CONFLICT');
  if (current.phase === 'M4_1' && next !== 'V1') throw new Error('PLANNER_V2_DISPATCH_FORBIDDEN');
  if (current.epoch >= Number.MAX_SAFE_INTEGER || current.revision >= Number.MAX_SAFE_INTEGER)
    throw new Error('PLANNER_AUTHORITY_COUNTER_EXHAUSTED');
  return { ...current, authority: next, epoch: current.epoch + 1, revision: current.revision + 1 };
}
