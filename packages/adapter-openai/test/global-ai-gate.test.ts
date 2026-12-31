import { describe, expect, it, vi } from 'vitest';
import { createHash } from 'node:crypto';
import OpenAI from 'openai';
import { guardedOpenAiFetch, withOpenAiScope } from '../src/global-ai-gate';
import { prepareBoundedRequest } from '../src/bounded-execution';
import {
  AgentExecutionDiagnostics,
  withAgentDiagnostics,
} from '../src/price-execution-diagnostics';

const qa = {
  APP_ENV: 'qa',
  SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
  SUPABASE_SERVER_KEY: 'synthetic',
};
const url = 'https://api.openai.com/v1/responses';

describe('QA OpenAI transport gate', () => {
  it('pins deployment authority at transport creation instead of adopting a later epoch', async () => {
    const env = { ...qa, BOOTSY_PLANNER_AUTHORITY: 'V1', BOOTSY_PLANNER_EPOCH: '1' };
    const send: typeof fetch = async (_input, init) => {
      expect(new Headers(init?.headers).get('x-bootsy-epoch')).toBe('1');
      return Response.json('AUTHORIZATION_REQUIRED');
    };
    const transport = guardedOpenAiFetch('PRICE_INTELLIGENCE', send, env);
    env.BOOTSY_PLANNER_EPOCH = '2';
    await expect(transport(url, { method: 'POST' })).rejects.toThrow('DENIED');
  });
  it('carries the frozen authority epoch to the last gate and never sends after denial', async () => {
    let providerSends = 0;
    const send: typeof fetch = async (input, init) => {
      if (String(input).includes('/rpc/')) {
        expect(new Headers(init?.headers).get('x-bootsy-epoch')).toBe('7');
        expect(new Headers(init?.headers).get('x-bootsy-authority')).toBe('V1');
        return Response.json('PLANNER_AUTHORITY_STALE');
      }
      providerSends++;
      return Response.json({});
    };
    await expect(
      withOpenAiScope(
        {
          agent: 'PRICE_INTELLIGENCE',
          jobId: 'job',
          authority: {
            protocol: 'PLANNER_AUTHORITY_V1',
            authority: 'V1',
            epoch: 7,
          },
        },
        () => guardedOpenAiFetch('PRICE_INTELLIGENCE', send, qa)(url, { method: 'POST' }),
      ),
    ).rejects.toThrow('DENIED');
    expect(providerSends).toBe(0);
  });
  it('records safe shared transport failures for services outside the Worker context', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    try {
      const send: typeof fetch = async (input) =>
        String(input).includes('/rpc/')
          ? Response.json('ALLOWED')
          : Response.json(
              { error: { message: 'secret-provider-body' } },
              { status: 500, headers: { 'x-request-id': 'req_external' } },
            );
      await guardedOpenAiFetch(
        'WATCHER_AI',
        send,
        qa,
      )(url, { method: 'POST', body: JSON.stringify({ model: 'gpt-5.6-luna' }) });
      const record = log.mock.calls
        .map(([line]) => String(line))
        .find((line) => line.startsWith('AGENT_DIAGNOSTIC '))!;
      expect(JSON.parse(record.slice(17))).toMatchObject({
        agent: 'WATCHER_AI',
        code: 'AGENT_HTTP_500',
        stage: 'PROVIDER_TRANSPORT',
        sendState: 'RESPONSE_RECEIVED',
        providerRequestId: 'req_external',
      });
      expect(record).not.toContain('secret-provider-body');
    } finally {
      log.mockRestore();
    }
  });
  it('shares safe transport diagnostics across paid agent scopes', async () => {
    for (const agent of ['MMV_DISCOVERY', 'BRAND_CONNECTOR', 'SPEC_INTELLIGENCE', 'PRODUCT_YEAR']) {
      const diagnostic = new AgentExecutionDiagnostics('job', 'attempt', agent);
      const send: typeof fetch = async (input) =>
        String(input).includes('/rpc/')
          ? Response.json('ALLOWED')
          : Response.json(
              { error: { message: 'sensitive provider body' } },
              { status: 503, headers: { 'x-request-id': 'req_shared' } },
            );
      await withAgentDiagnostics(diagnostic, () =>
        withOpenAiScope({ agent, jobId: 'job' }, () =>
          guardedOpenAiFetch(
            agent,
            send,
            qa,
          )(url, { method: 'POST', body: JSON.stringify({ model: 'gpt-5.6-luna' }) }),
        ),
      );
      const failure = diagnostic.failure({ status: 503, request_id: 'req_shared' });
      expect(failure).toMatchObject({
        agent,
        stage: 'PROVIDER_TRANSPORT',
        code: 'AGENT_HTTP_503',
        sendState: 'RESPONSE_RECEIVED',
        providerRequestId: 'req_shared',
      });
      expect(JSON.stringify(failure)).not.toContain('sensitive');
    }
  });
  it('matches the SDK wire hash to the authorized full request and refuses a second send', async () => {
    const request = {
      model: 'gpt-5.6-luna',
      input: 'payload',
      instructions: 'review-only',
      max_output_tokens: 1100,
      service_tier: 'default',
      prompt_cache_retention: 'in_memory',
      reasoning: { effort: 'low' },
      store: false,
      text: {
        format: {
          type: 'json_schema',
          name: 'fixture',
          strict: true,
          schema: { type: 'object', properties: {}, additionalProperties: false },
        },
      },
    } as const;
    const scope = { agent: 'PRICE_INTELLIGENCE', jobId: 'fixture', target: 'BR:fixture' };
    const envelope = await prepareBoundedRequest(
      scope,
      request,
      {
        version: 1,
        model: request.model,
        inputTokens: 20000,
        outputTokens: 1100,
        marginBasisPoints: 2000,
        inputUsdPerMillion: 1,
        outputUsdPerMillion: 2.4,
        maximumUsd: 0.03,
      },
      async () => 100,
    );
    let consumed = false;
    const payloads: unknown[] = [];
    const send: typeof fetch = async (input, init) => {
      const body = JSON.parse(String(init?.body));
      if (String(input).includes('/rest/v1/rpc/')) {
        if (
          consumed ||
          body.p_hash !== envelope.authorization.requestHash ||
          body.p_job !== scope.jobId
        )
          return Response.json('DENIED');
        consumed = true;
        return Response.json('ALLOWED');
      }
      payloads.push(body);
      return Response.json({ id: 'fixture-response' });
    };
    const sdk = new OpenAI({
      apiKey: 'synthetic',
      maxRetries: 0,
      fetch: guardedOpenAiFetch('PRICE_INTELLIGENCE', send, qa),
    });
    await withOpenAiScope(scope, () =>
      envelope.execute(
        async () => undefined,
        (approved) => sdk.responses.create(approved as typeof request),
      ),
    );
    await expect(withOpenAiScope(scope, () => sdk.responses.create(request))).rejects.toThrow();
    expect(payloads).toEqual([request]);
  });
  it.each(['OFF', 'SHADOW', 'AUTHORIZATION_REQUIRED', 'DISPATCHER_UNAVAILABLE', null])(
    'never sends provider requests for gate decision %s',
    async (decision) => {
      const send = vi.fn(async () => Response.json(decision));
      for (const agent of ['WATCHER_AI', 'WEB_EXTRACTION', 'BATCH_RESEARCH', 'SPEC_INTELLIGENCE'])
        await expect(guardedOpenAiFetch(agent, send, qa)(url, { method: 'POST' })).rejects.toThrow(
          'GLOBAL_AI_GATE_DENIED',
        );
      expect(send.mock.calls).toHaveLength(4);
    },
  );
  it('fails closed if policy cannot be read or QA identity is ambiguous', async () => {
    const send = vi.fn(async () => new Response(null, { status: 503 }));
    await expect(guardedOpenAiFetch('PRICE', send, qa)(url)).rejects.toThrow('UNAVAILABLE');
    await expect(guardedOpenAiFetch('PRICE', send, {})(url)).rejects.toThrow('UNAVAILABLE');
    expect(send).toHaveBeenCalledTimes(1);
  });
  it('checks the dispatched body hash and isolates async job scopes', async () => {
    const calls: string[] = [];
    const send: typeof fetch = async (input, init) => {
      if (String(input) === url) return Response.json({ ok: true });
      calls.push(String(init?.body));
      return Response.json('ALLOWED');
    };
    const transport = guardedOpenAiFetch('PRICE', send, qa);
    await Promise.all(
      ['first', 'second'].map((jobId) =>
        withOpenAiScope({ agent: 'PRICE', jobId }, () =>
          transport(url, { method: 'POST', body: JSON.stringify({ jobId }) }),
        ),
      ),
    );
    expect(calls.map((item) => JSON.parse(item))).toEqual(
      expect.arrayContaining(
        ['first', 'second'].map((jobId) =>
          expect.objectContaining({
            p_job: jobId,
            p_hash: createHash('sha256').update(JSON.stringify({ jobId })).digest('hex'),
          }),
        ),
      ),
    );
  });
  it('does not consult QA policy for explicitly separate production', async () => {
    const send = vi.fn(async () => Response.json({ ok: true }));
    await guardedOpenAiFetch('WEB', send, {
      APP_ENV: 'production',
      SUPABASE_URL: 'https://other.supabase.co',
    })(url);
    expect(send).toHaveBeenCalledWith(url, undefined);
  });
});
