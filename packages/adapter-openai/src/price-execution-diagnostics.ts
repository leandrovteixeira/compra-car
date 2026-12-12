import { AsyncLocalStorage } from 'node:async_hooks';

export type PriceStage =
  | 'SETUP'
  | 'SOURCE_RESEARCH'
  | 'REQUEST_VALIDATION'
  | 'TOKEN_COUNT'
  | 'AUTHORIZATION'
  | 'SDK_RESPONSES'
  | 'GLOBAL_AI_GATE'
  | 'PROVIDER_TRANSPORT'
  | 'RESPONSE_USAGE'
  | 'RESPONSE_PARSING'
  | 'PERSIST_MAPPINGS'
  | 'PERSIST_USAGE'
  | 'PERSIST_REPORT'
  | 'PERSIST_RESULT'
  | 'PERSIST_RECEIPT'
  | 'COMPLETE_JOB';
export type PriceDiagnostic = {
  stage: PriceStage;
  code: string | null;
  httpStatus: number | null;
  providerRequestId: string | null;
  providerResponseId: string | null;
  durationMs: number;
  jobId: string | null;
  attemptId: string;
  sendState: 'NOT_STARTED' | 'STARTED' | 'RESPONSE_RECEIVED' | 'UNCERTAIN';
  resultState: 'NOT_PERSISTED' | 'PERSISTING' | 'PERSISTED' | 'UNCERTAIN';
  runId: string | null;
  requestHash: string | null;
  countedInputTokens: number | null;
  model: string | null;
  usage: { inputTokens: number; outputTokens: number } | null;
  agent: string;
  providerErrorCode: string | null;
  providerErrorParam: string | null;
};
const storage = new AsyncLocalStorage<PriceExecutionDiagnostics>();
const id = (value: unknown) =>
  typeof value === 'string' && /^[a-zA-Z0-9_-]{1,160}$/u.test(value) ? value : null;
const knownCodes = new Set([
  'SPEC_SOURCE_SCOPE_INVALID',
  'SPEC_SOURCE_CONTEXT_NOT_CURRENT',
  'SPEC_SOURCE_IDENTITY_UNVERIFIED',
  'SPEC_SOURCE_DOCUMENT_INVALID',
  'SPEC_SOURCE_DOCUMENT_CHANGED',
  'SPEC_SOURCE_CATALOG_UNAVAILABLE',
  'SPEC_SOURCE_COVERAGE_PERSIST_FAILED',
  'COST_POLICY_NOT_ACTIVE',
  'MODEL_YEAR_CONTEXT_PERMISSION_DENIED',
  'MODEL_YEAR_CONTEXT_READ_FAILED',
  'MODEL_YEAR_REUSE_NOT_CURRENT',
  'MODEL_YEAR_CANONICAL_MMV_REQUIRED',
  'COST_FROZEN_PRICE_SCOPE_MISMATCH',
  'COST_PREVIEW_HASH_MISMATCH',
  'COST_REQUEST_ALREADY_ATTEMPTED',
  'COST_EXECUTION_POLICY_INVALID',
  'COST_REQUEST_OUTSIDE_ENVELOPE',
  'COST_ADMISSION_FAILED',
  'GLOBAL_AI_GATE_DENIED',
  'GLOBAL_AI_GATE_UNAVAILABLE',
  'PRICE_COMPACT_BUDGET_NOT_ENOUGH',
  'PRICE_COMPACT_INPUT_TOO_LARGE',
  'PRICE_COMPACT_PROMPT_TOO_LARGE',
  'PRICE_COMPACT_USAGE_MISSING',
  'PRICE_COMPACT_ACTUAL_BUDGET_EXCEEDED',
  'PRICE_COMPACT_BAD_OUTPUT',
  'PRICE_COMPACT_SCHEMA_INVALID',
  'PRICE_COMPACT_DUPLICATE_OR_INVALID_INDEX',
  'PRICE_COMPACT_RESPONSE_INCOMPLETE',
  'PRICE_COMPACT_RESPONSE_FAILED',
  'OPENAI_AGENT_CONFIG_REQUIRED',
  'SUPABASE_AGENT_CONFIG_REQUIRED',
  'AGENT_JOB_COMPLETE_FAILED',
]);

/** Metadata only. Never accepts a request body, error body, headers or prompt. */
export class PriceExecutionDiagnostics {
  private readonly started = performance.now();
  private state: PriceDiagnostic;
  constructor(jobId: string | null, attemptId: string, agent = 'PRICE_INTELLIGENCE') {
    this.state = {
      stage: 'SETUP',
      code: null,
      httpStatus: null,
      providerRequestId: null,
      providerResponseId: null,
      durationMs: 0,
      jobId: id(jobId),
      attemptId: id(attemptId) ?? 'unknown',
      sendState: 'NOT_STARTED',
      resultState: 'NOT_PERSISTED',
      runId: null,
      requestHash: null,
      countedInputTokens: null,
      model: null,
      usage: null,
      agent: id(agent) ?? 'UNKNOWN',
      providerErrorCode: null,
      providerErrorParam: null,
    };
  }
  stage(stage: PriceStage) {
    this.state.stage = stage;
  }
  request(model: string, hash: string) {
    this.state.model = /^gpt-[a-z0-9.-]{1,60}$/u.test(model) ? model : null;
    this.state.requestHash = /^[a-f0-9]{64}$/u.test(hash) ? hash : null;
  }
  counted(tokens: number) {
    if (Number.isSafeInteger(tokens) && tokens > 0) this.state.countedInputTokens = tokens;
  }
  usage(inputTokens: number, outputTokens: number) {
    if ([inputTokens, outputTokens].every((n) => Number.isSafeInteger(n) && n >= 0))
      this.state.usage = { inputTokens, outputTokens };
  }
  sending() {
    this.state.sendState = 'STARTED';
    this.stage('PROVIDER_TRANSPORT');
  }
  received(status: number, requestId: unknown) {
    this.state.sendState = 'RESPONSE_RECEIVED';
    this.state.httpStatus = status;
    this.state.providerRequestId = id(requestId);
  }
  response(response: { id?: unknown; _request_id?: unknown; status?: unknown }) {
    this.received(
      this.state.httpStatus ?? 200,
      response._request_id ?? this.state.providerRequestId,
    );
    this.state.providerResponseId = id(response.id);
  }
  result(runId: string, state: PriceDiagnostic['resultState']) {
    this.state.runId = id(runId);
    this.state.resultState = state;
  }
  failure(error: unknown) {
    const e =
      error && typeof error === 'object'
        ? (error as {
            status?: unknown;
            request_id?: unknown;
            name?: unknown;
            message?: unknown;
            cause?: unknown;
            code?: unknown;
            param?: unknown;
          })
        : {};
    const causeMessage = e.cause instanceof Error ? e.cause.message : null;
    const providerCodes = new Set([
      'invalid_api_key',
      'model_not_found',
      'insufficient_quota',
      'rate_limit_exceeded',
      'invalid_request_error',
      'unsupported_parameter',
      'unsupported_value',
      'invalid_value',
      'context_length_exceeded',
      'server_error',
      'invalid_json_schema',
    ]);
    const providerParams = new Set([
      'model',
      'input',
      'instructions',
      'max_output_tokens',
      'service_tier',
      'prompt_cache_retention',
      'reasoning.effort',
      'text.format',
      'text.format.schema',
      'store',
    ]);
    if (typeof e.code === 'string' && providerCodes.has(e.code))
      this.state.providerErrorCode = e.code;
    if (typeof e.param === 'string' && providerParams.has(e.param))
      this.state.providerErrorParam = e.param;
    if (
      typeof e.status === 'number' &&
      Number.isInteger(e.status) &&
      e.status >= 400 &&
      e.status <= 599
    ) {
      // An HTTP error from the input-token counter is not a generation send.
      this.state.httpStatus = e.status;
      this.state.providerRequestId = id(e.request_id ?? this.state.providerRequestId);
      if (this.state.sendState !== 'NOT_STARTED') this.state.sendState = 'RESPONSE_RECEIVED';
    }
    if (this.state.sendState === 'STARTED') this.state.sendState = 'UNCERTAIN';
    if (this.state.resultState === 'PERSISTING') this.state.resultState = 'UNCERTAIN';
    this.state.code =
      typeof e.message === 'string' && knownCodes.has(e.message)
        ? e.message
        : causeMessage && knownCodes.has(causeMessage)
          ? causeMessage
          : this.state.httpStatus !== null && this.state.httpStatus >= 400
            ? `PRICE_HTTP_${this.state.httpStatus}`
            : e.name === 'APIConnectionTimeoutError' ||
                e.name === 'TimeoutError' ||
                this.state.code === 'PRICE_TIMEOUT'
              ? 'PRICE_TIMEOUT'
              : e.name === 'APIUserAbortError' ||
                  e.name === 'AbortError' ||
                  this.state.code === 'PRICE_ABORTED'
                ? 'PRICE_ABORTED'
                : e.name === 'APIConnectionError'
                  ? 'PRICE_CONNECTION_FAILED'
                  : this.state.stage.startsWith('PERSIST_')
                    ? 'PRICE_PERSISTENCE_FAILED'
                    : 'PRICE_UNEXPECTED_ERROR';
    if (this.state.agent !== 'PRICE_INTELLIGENCE' && this.state.code?.startsWith('PRICE_'))
      this.state.code = this.state.code.replace(/^PRICE_/u, 'AGENT_');
    return this.snapshot();
  }
  snapshot(): PriceDiagnostic {
    return { ...this.state, durationMs: Math.max(0, Math.round(performance.now() - this.started)) };
  }
}
export const currentPriceDiagnostics = () => storage.getStore();
export function withPriceDiagnostics<T>(diagnostics: PriceExecutionDiagnostics, work: () => T): T {
  return storage.run(diagnostics, work);
}
// Shared transport uses the same context; retain Price exports for existing callers.
export {
  PriceExecutionDiagnostics as AgentExecutionDiagnostics,
  currentPriceDiagnostics as currentAgentDiagnostics,
  withPriceDiagnostics as withAgentDiagnostics,
};
