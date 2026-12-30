import { guardedOpenAiFetch } from '@compra-car/adapter-openai';
import type { flightLedger } from '@compra-car/adapter-supabase';
import { requireAgentOpenAiApiKey } from './agent-openai-credentials';

const model = 'gpt-4.1-mini-2025-04-14';
const endpoint = 'https://api.openai.com/v1/responses';
const safeCode = (value: unknown) =>
  typeof value === 'string' &&
  /^(?:invalid_api_key|invalid_request_error|invalid_value|invalid_type|invalid_prompt|incorrect_api_key|missing_required_parameter|unsupported_parameter|unsupported_value|insufficient_permissions|permission_denied|authentication_error|insufficient_quota|credit_balance_exhausted|organization_spend_limit_exceeded|rate_limit_error|rate_limit_exceeded|model_not_found|context_length_exceeded|server_error|access_terminated|billing_hard_limit_reached|tokens|requests|content_filter|max_output_tokens|ECONNRESET|ECONNREFUSED|ENOTFOUND|ETIMEDOUT|EAI_AGAIN|UND_ERR_CONNECT_TIMEOUT|UND_ERR_SOCKET)$/u.test(
    value,
  )
    ? value
    : null;

function assessmentOf(output: unknown) {
  if (!Array.isArray(output)) return '';
  return output
    .flatMap((part) =>
      part?.type === 'message' && Array.isArray(part.content)
        ? part.content
            .filter(
              (c: { type?: string; text?: unknown }) =>
                c?.type === 'output_text' && typeof c.text === 'string',
            )
            .map((c: { text: string }) => c.text)
        : [],
    )
    .join('\n')
    .trim()
    .slice(0, 5000);
}

export async function executeFlightReview(
  ledger: ReturnType<typeof flightLedger>,
  env = process.env,
  transport: typeof fetch = fetch,
  agent:
    | 'BRAND_CONNECTOR'
    | 'WATCHER'
    | 'PRODUCT_YEAR'
    | 'MMV_DISCOVERY'
    | 'SPEC_INTELLIGENCE'
    | 'PRICE_INTELLIGENCE' = 'MMV_DISCOVERY',
) {
  const diagnostic: Record<string, unknown> = {
    clientRequestId: ledger.job,
    stage: 'CONFIGURATION',
    attempted: false,
  };
  let receipt: Record<string, unknown> | null = null;
  let stage = 'CONFIGURATION';
  let attempted = false;
  try {
    if (env.APP_ENV !== 'qa') throw Error();
    const key = requireAgentOpenAiApiKey(env, agent === 'PRODUCT_YEAR' ? 'MODEL_YEAR' : agent);
    stage = 'RESERVATION';
    const body = await ledger.reserve();
    stage = 'WIRE';
    const wire = JSON.parse(body);
    if (
      wire.model !== model ||
      wire.store !== false ||
      wire.max_output_tokens !== 800 ||
      typeof wire.input !== 'string' ||
      !wire.input.trim() ||
      wire.tools ||
      Buffer.byteLength(body) + 1024 > 8192
    )
      throw Error();
    stage = 'GATE';
    const observed: typeof fetch = async (url, init) => {
      if (String(url) !== endpoint) return transport(url, init);
      stage = 'TRANSPORT';
      attempted = true;
      const response = await transport(url, init);
      diagnostic.http = response.status;
      const id = response.headers.get('x-request-id');
      if (id && /^(?:req_[A-Za-z0-9_-]{4,128}|[a-f0-9-]{32,36})$/u.test(id))
        diagnostic.requestId = id;
      return response;
    };
    const response = await guardedOpenAiFetch(
      agent,
      observed,
      env,
    )(endpoint, {
      method: 'POST',
      headers: {
        Authorization: 'Bearer ' + key,
        'Content-Type': 'application/json',
        'X-Client-Request-Id': ledger.job,
      },
      body,
      redirect: 'error',
      signal: AbortSignal.timeout(90000),
    });
    stage = response.ok ? 'PARSE' : 'HTTP';
    const result = await response.json();
    diagnostic.providerCode = safeCode(result?.error?.code);
    diagnostic.providerType = safeCode(result?.error?.type);
    diagnostic.incompleteReason = safeCode(result?.incomplete_details?.reason);
    if (!response.ok && !result?.usage) throw Error();
    stage = 'RESPONSE';
    if (typeof result?.id !== 'string' || !/^resp_[A-Za-z0-9_-]{5,200}$/u.test(result.id))
      throw Error();
    diagnostic.responseId = result.id;
    if (result.model !== model) throw Error();
    stage = 'USAGE';
    const {
      input_tokens: input,
      output_tokens: output,
      total_tokens: total,
      input_tokens_details: details,
    } = result.usage ?? {};
    const cached = details?.cached_tokens ?? 0;
    if (
      ![input, output, total, cached].every(Number.isSafeInteger) ||
      input <= 0 ||
      output < 0 ||
      cached < 0 ||
      cached > input ||
      input + output !== total
    )
      throw Error();
    const assessment =
      response.ok && result.status === 'completed' ? assessmentOf(result.output) : '';
    receipt = { id: result.id, model, input, output, cached, assessment };
    diagnostic.code = assessment ? 'USAGE_CONFIRMED' : 'NO_ASSESSMENT';
  } catch (error) {
    const timeout = error instanceof Error && ['TimeoutError', 'AbortError'].includes(error.name);
    diagnostic.code = timeout
      ? attempted
        ? 'TIMEOUT_AFTER_SEND'
        : 'TIMEOUT_BEFORE_SEND'
      : (agent === 'MMV_DISCOVERY' ? 'MMV' : agent) + '_' + stage + '_FAILED';
    diagnostic.transportCode = safeCode(
      (error as { cause?: { code?: string } } | null)?.cause?.code,
    );
  }
  Object.assign(diagnostic, { attempted, stage });
  console.info(agent + '_FLIGHT', JSON.stringify(diagnostic));
  const outcome = { diagnostic, receipt };
  // Only repeat database writes. A lost RPC response must never trigger a new POST.
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      await ledger.checkpoint(outcome);
      break;
    } catch {
      console.error('MMV_CHECKPOINT_FAILED', ledger.job);
    }
  }
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      return await ledger.finish(outcome);
    } catch {
      console.error('MMV_SETTLEMENT_FAILED', ledger.job);
    }
  }
  throw Error('MMV_SETTLEMENT_PENDING');
}
