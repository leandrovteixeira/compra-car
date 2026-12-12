import { createHash } from 'node:crypto';

export type ExecutionPolicy = Readonly<{
  version: number;
  model: string;
  inputTokens: number;
  outputTokens: number;
  inputUsdPerMillion: number;
  outputUsdPerMillion: number;
  marginBasisPoints: number;
  maximumUsd: number;
}>;

export type TextRequest = Readonly<{
  model: string;
  input: string;
  instructions: string;
  max_output_tokens: number;
  service_tier: 'default';
  prompt_cache_retention?: 'in_memory';
  store: false;
  reasoning?: Readonly<{effort:'low'}>;
  text: unknown;
}>;
export const hashBoundedRequest = (request: TextRequest) =>
  createHash('sha256').update(JSON.stringify(request)).digest('hex');

export async function prepareBoundedRequest(
  scope: { jobId: string; agent: string; target: string },
  request: TextRequest,
  policy: ExecutionPolicy,
  count: (input: Pick<TextRequest, 'model' | 'input' | 'instructions' | 'text'>) => Promise<number>,
) {
  if (!Number.isSafeInteger(policy.version) || policy.version < 1 ||
      !Number.isSafeInteger(policy.inputTokens) || policy.inputTokens < 1 ||
      !Number.isSafeInteger(policy.outputTokens) || policy.outputTokens < 1 ||
      !Number.isSafeInteger(policy.marginBasisPoints) || policy.marginBasisPoints < 0 ||
      ![policy.inputUsdPerMillion,policy.outputUsdPerMillion,policy.maximumUsd]
        .every(value => Number.isFinite(value) && value > 0))
    throw new Error('COST_EXECUTION_POLICY_INVALID');
  const accepted = new Set(['model','input','instructions','max_output_tokens',
    'service_tier','prompt_cache_retention','store','text','reasoning']);
  if (Object.keys(request).some(key => !accepted.has(key)) ||
      request.model !== policy.model || typeof request.input !== 'string' ||
      typeof request.instructions !== 'string' || !request.text || request.store !== false ||
      request.service_tier !== 'default' ||
      (request.prompt_cache_retention !== undefined && request.prompt_cache_retention !== 'in_memory') ||
      !Number.isSafeInteger(request.max_output_tokens) || request.max_output_tokens < 1 ||
      request.max_output_tokens > policy.outputTokens)
    throw new Error('COST_REQUEST_OUTSIDE_ENVELOPE');
  const wire = JSON.stringify(request);
  const captured = JSON.parse(wire) as TextRequest;
  const { model, input, instructions, text } = captured;
  const measured = await count({ model, input, instructions, text });
  const inputTokens = Math.ceil(measured * (1 + policy.marginBasisPoints / 10_000));
  const maximumUsd = Math.ceil(inputTokens * policy.inputUsdPerMillion +
    captured.max_output_tokens * policy.outputUsdPerMillion) / 1_000_000;
  if (!Number.isSafeInteger(measured) || measured < 1 || inputTokens > policy.inputTokens ||
      !Number.isFinite(maximumUsd) || maximumUsd <= 0 || maximumUsd > policy.maximumUsd)
    throw new Error('COST_REQUEST_OUTSIDE_ENVELOPE');
  const requestHash = hashBoundedRequest(captured);
  const authorization = { ...scope, model, requestHash, version: policy.version,
    inputTokens, outputTokens: captured.max_output_tokens, maximumUsd, calls: 1, retries: 0, tools: 0 } as const;
  let started = false;
  return {
    authorization,
    async execute<T>(
      authorize: (evidence: typeof authorization) => Promise<void>,
      send: (request: TextRequest) => Promise<T>,
    ): Promise<T> {
      if (started) throw new Error('COST_REQUEST_ALREADY_ATTEMPTED');
      started = true;
      await authorize(authorization);
      return send(JSON.parse(wire) as TextRequest);
    },
  };
}
