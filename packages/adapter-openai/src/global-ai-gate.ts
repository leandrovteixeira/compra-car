import { AsyncLocalStorage } from 'node:async_hooks';
import { createHash, randomUUID } from 'node:crypto';
import OpenAI from 'openai';
import {
  legacyPlannerAuthorityToken,
  configuredPlannerAuthority,
  plannerAuthorityHeaders,
  plannerExecutionHeaders,
  type PlannerAuthorityToken,
} from '@compra-car/core/planner-authority';
import { currentAgentDiagnostics, AgentExecutionDiagnostics } from './price-execution-diagnostics';

type Scope = Readonly<{
  agent: string;
  jobId?: string;
  target?: string;
  authority?: PlannerAuthorityToken;
}>;
const scopes = new AsyncLocalStorage<Scope>();

export function withOpenAiScope<T>(scope: Scope, work: () => T): T {
  return scopes.run(scope, work);
}

export function guardedOpenAiFetch(
  agent: string,
  send: typeof fetch = fetch,
  env: NodeJS.ProcessEnv = process.env,
): typeof fetch {
  const bootAuthority =
    env.APP_ENV === 'qa'
      ? configuredPlannerAuthority(
          env.BOOTSY_PLANNER_AUTHORITY,
          env.BOOTSY_PLANNER_EPOCH,
          env.BOOTSY_PLANNER_REQUIRE_EXPLICIT === 'true',
        )
      : legacyPlannerAuthorityToken();
  return async (input, init) => {
    const project = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
    const configured = env.SUPABASE_URL ?? env.NEXT_PUBLIC_SUPABASE_URL;
    if (env.APP_ENV === 'production' && configured && configured.replace(/\/$/u, '') !== project)
      return send(input, init);
    const key = env.SUPABASE_SERVER_KEY ?? env.SUPABASE_SERVICE_ROLE_KEY;
    if (env.APP_ENV !== 'qa' || configured?.replace(/\/$/u, '') !== project || !key?.trim())
      throw Error('GLOBAL_AI_GATE_UNAVAILABLE');
    const scope = scopes.getStore();
    const url = new URL(input instanceof Request ? input.url : String(input));
    // Counting cannot generate a response. It still requires a permitted
    // compact job in QA, ahead of financial admission.
    const countOnly = url.pathname === '/v1/responses/input_tokens';
    const parentDiagnostics = currentAgentDiagnostics();
    const diagnostics = !countOnly
      ? (parentDiagnostics ??
        new AgentExecutionDiagnostics(scope?.jobId ?? null, randomUUID(), scope?.agent ?? agent))
      : undefined;
    const recordFailure = (error: unknown) => {
      const snapshot = diagnostics?.failure(error);
      if (snapshot && !parentDiagnostics)
        console.error('AGENT_DIAGNOSTIC ' + JSON.stringify(snapshot));
    };
    diagnostics?.stage('GLOBAL_AI_GATE');
    const body =
      typeof init?.body === 'string'
        ? init.body
        : input instanceof Request && !init?.body
          ? await input.clone().text()
          : null;
    const hash =
      (url.pathname === '/v1/responses' || countOnly) && body
        ? createHash('sha256').update(body).digest('hex')
        : null;
    if (diagnostics && body) {
      try {
        const model = (JSON.parse(body) as { model?: unknown }).model;
        if (typeof model === 'string')
          diagnostics.request(model, createHash('sha256').update(body).digest('hex'));
      } catch {
        /* A malformed body is left to the SDK; never log it. */
      }
    }
    let decision: unknown;
    try {
      const response = await send(project + '/rest/v1/rpc/qa_s28_gate_openai_send', {
        method: 'POST',
        headers: {
          apikey: key,
          Authorization: 'Bearer ' + key,
          'Content-Type': 'application/json',
          ...plannerAuthorityHeaders(scope?.authority ?? bootAuthority),
          ...plannerExecutionHeaders(),
        },
        body: JSON.stringify({
          p_agent: scope?.agent ?? agent,
          p_job: scope?.jobId ?? null,
          p_scope: scope?.target ?? agent,
          p_hash: hash,
          p_count: countOnly,
        }),
        signal: AbortSignal.timeout(5000),
      });
      if (!response.ok) throw Error('POLICY_READ_FAILED');
      decision = await response.json();
    } catch {
      const error = Error('GLOBAL_AI_GATE_UNAVAILABLE');
      recordFailure(error);
      throw error;
    }
    if (decision !== 'ALLOWED') {
      const error = Error('GLOBAL_AI_GATE_DENIED');
      recordFailure(error);
      throw error;
    }
    diagnostics?.sending();
    try {
      const response = await send(input, init);
      diagnostics?.received(response.status, response.headers.get('x-request-id'));
      if (!response.ok)
        recordFailure({
          status: response.status,
          request_id: response.headers.get('x-request-id'),
        });
      if (
        diagnostics &&
        response.ok &&
        response.headers.get('content-type')?.includes('application/json')
      ) {
        try {
          const receipt = (await response.clone().json()) as {
            id?: unknown;
            usage?: { input_tokens?: number; output_tokens?: number };
          };
          diagnostics.response({ id: receipt.id });
          if (receipt.usage)
            diagnostics.usage(receipt.usage.input_tokens ?? -1, receipt.usage.output_tokens ?? -1);
        } catch {
          /* Metadata remains available even when SDK decoding fails. */
        }
      }
      if (response.ok) diagnostics?.stage('RESPONSE_PARSING');
      if (response.ok && diagnostics && !parentDiagnostics)
        console.info('AGENT_DIAGNOSTIC ' + JSON.stringify(diagnostics.snapshot()));
      return response;
    } catch (error) {
      recordFailure(error);
      throw error;
    }
  };
}

export function createGatedOpenAi(
  agent: string,
  options: NonNullable<ConstructorParameters<typeof OpenAI>[0]>,
) {
  return new OpenAI({
    ...options,
    fetch: guardedOpenAiFetch(agent, options.fetch as typeof fetch | undefined),
  });
}
