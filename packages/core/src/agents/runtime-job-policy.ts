export type RuntimeFailureClass =
  | 'SOURCE_UNAVAILABLE'
  | 'EXTRACTION_INCOMPLETE'
  | 'INSUFFICIENT_EVIDENCE'
  | 'AMBIGUOUS_IDENTITY'
  | 'BLOCKED_BUDGET'
  | 'TIMEOUT'
  | 'INFRASTRUCTURE_FAILURE';
export type RuntimeFailure = Readonly<{
  version: 'RUNTIME_FAILURE_V1';
  failureClass: RuntimeFailureClass;
  code: string;
  sqlstate: string | null;
  recovery: string;
  retryAfterMs: number | null;
  maximumAttempts: number;
}>;
export class RuntimeJobFailure extends Error {
  constructor(readonly failure: RuntimeFailure) {
    super(failure.code);
    this.name = 'RuntimeJobFailure';
  }
}
/** Enumerated diagnostics only. URLs, bodies, tokens and arbitrary exception messages never escape. */
export function classifyRuntimeFailure(error: unknown): RuntimeFailure {
  if (error instanceof RuntimeJobFailure) return error.failure;
  const e = error instanceof Error ? error : null;
  const sqlstate = e?.message.match(/\bsqlstate=([A-Z0-9]{5})\b/u)?.[1] ?? null;
  const token = e?.message.split(' ')[0] ?? '';
  const code = /^(?:COMMERCIAL|SOURCE|SPEC|FIPE|COST|AGENT_JOB|SEMANTIC)_[A-Z0-9_]{2,90}$/u.test(
    token,
  )
    ? token
    : 'RUNTIME_INFRASTRUCTURE_FAILURE';
  let failureClass: RuntimeFailureClass = 'INFRASTRUCTURE_FAILURE',
    recovery = 'BOUNDED_BACKOFF_THEN_CHANGED_EVIDENCE',
    retryAfterMs: number | null = 60000;
  if (/BUDGET|COST_(?:ADMISSION|INVALID_RESERVATION)|UNKNOWN_EXPOSURE/u.test(code)) {
    failureClass = 'BLOCKED_BUDGET';
    recovery = 'BUDGET_CAPACITY_OR_RESERVATION_RECONCILIATION';
    retryAfterMs = null;
  } else if (
    sqlstate === '57014' ||
    /TIMEOUT/u.test(code) ||
    ['TimeoutError', 'AbortError'].includes(e?.name ?? '')
  ) {
    failureClass = 'TIMEOUT';
    recovery = 'BOUNDED_BACKOFF';
  } else if (code === 'FIPE_RATE_LIMITED') {
    failureClass = 'SOURCE_UNAVAILABLE';
    recovery = 'SHARED_SOURCE_COOLDOWN';
    const requested = e && 'retryAfterMs' in e ? Number(e.retryAfterMs) : NaN;
    retryAfterMs = Number.isFinite(requested)
      ? Math.min(86400000, Math.max(60000, requested))
      : 3600000;
  } else if (/AMBIGUOUS|IDENTITY|CANONICAL_TARGET/u.test(code)) {
    failureClass = 'AMBIGUOUS_IDENTITY';
    recovery = 'IDENTITY_REVIEW_OR_CANONICAL_CHANGE';
    retryAfterMs = null;
  } else if (/INSUFFICIENT|NOT_APPLICABLE|NOT_FOUND|SOURCE_MISSING|SOURCE_REQUIRED/u.test(code)) {
    failureClass = 'INSUFFICIENT_EVIDENCE';
    recovery = 'NEW_SOURCE_EVIDENCE_OR_ELIGIBLE_REFRESH';
    retryAfterMs = null;
  } else if (/EXTRACTION|INCOMPLETE|INVALID_JSON|BODY_LIMIT/u.test(code)) {
    failureClass = 'EXTRACTION_INCOMPLETE';
    recovery = 'STRATEGY_OR_SOURCE_CHANGE';
    retryAfterMs = null;
  } else if (/HTTP|TRANSPORT|UNAVAILABLE|TLS|FETCH/u.test(code)) {
    failureClass = 'SOURCE_UNAVAILABLE';
    recovery = 'SOURCE_RECOVERY_WITH_BOUNDED_BACKOFF';
  }
  return {
    version: 'RUNTIME_FAILURE_V1',
    failureClass,
    code,
    sqlstate,
    recovery,
    retryAfterMs,
    maximumAttempts: 3,
  };
}
export function runtimeRetry(
  f: RuntimeFailure,
  input: {
    attempts: number;
    evidenceChanged: boolean;
    paidSendRecorded: boolean;
    unknownReservation: boolean;
  },
) {
  if (input.unknownReservation) return 'RECONCILIATION_REQUIRED';
  if (input.paidSendRecorded && !input.evidenceChanged) return 'WAIT_CHANGED_EVIDENCE';
  if (input.evidenceChanged) return 'REASSESS_ADMISSION';
  if (f.failureClass === 'BLOCKED_BUDGET') return 'WAIT_BUDGET';
  if (input.attempts >= f.maximumAttempts || f.retryAfterMs === null)
    return 'WAIT_CHANGED_EVIDENCE_OR_SCHEDULE';
  return 'BOUNDED_BACKOFF';
}
