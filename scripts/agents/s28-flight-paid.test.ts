import { describe, it, expect, vi } from 'vitest';
import { withOpenAiScope } from '@compra-car/adapter-openai';
import { executeFlightReview } from './s28-flight-paid';
import { createHash } from 'node:crypto';
const model = 'gpt-4.1-mini-2025-04-14';
const env = {
  APP_ENV: 'qa',
  OPENAI_BRAND_CONNECTOR_API_KEY: 'brand-only',
  OPENAI_MODEL_YEAR_API_KEY: 'my-only',
  OPENAI_SPEC_AGENT_API_KEY: 'spec',
  OPENAI_PRICE_AGENT_API_KEY: 'price',
  SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
  SUPABASE_SERVER_KEY: 'test',
  OPENAI_API_KEY: 'generic',
  OPENAI_MMV_DISCOVERY_API_KEY: 'dedicated',
} as NodeJS.ProcessEnv;
const body = JSON.stringify({ model, store: false, max_output_tokens: 800, input: 'test' });
const valid = {
  id: 'resp_test_only',
  model,
  status: 'completed',
  usage: {
    input_tokens: 200,
    output_tokens: 10,
    total_tokens: 210,
    input_tokens_details: { cached_tokens: 50 },
  },
  output: [{ type: 'message', content: [{ type: 'output_text', text: 'review' }] }],
};
async function run(
  scenario: string,
  agent: Parameters<typeof executeFlightReview>[3] = 'MMV_DISCOVERY',
) {
  const steps: string[] = [];
  let headers: Headers | undefined, hash: string | undefined;
  const checkpoint = vi.fn(async () => {
    steps.push('checkpoint');
  });
  const finish = vi.fn(async (outcome: Record<string, unknown> | null) => {
    steps.push('finish');
    return outcome?.receipt ? 'run' : null;
  });
  if (scenario === 'persist') finish.mockRejectedValueOnce(Error('db'));
  const reserve = async () => {
    steps.push('reserve');
    if (scenario === 'before') throw new DOMException('', 'TimeoutError');
    if (scenario === 'limit') throw Error('blocked');
    return body;
  };
  const transport: typeof fetch = async (url, init) => {
    if (String(url).endsWith('/qa_s28_gate_openai_send')) {
      steps.push('gate');
      hash = JSON.parse(String(init?.body)).p_hash;
      return Response.json(scenario === 'off' ? 'OFF' : 'ALLOWED');
    }
    steps.push('provider');
    headers = new Headers(init?.headers);
    if (scenario === 'after') throw new DOMException('', 'TimeoutError');
    if (scenario === 'parse') return new Response('bad json');
    if (Number(scenario))
      return Response.json(
        { error: { type: 'invalid_request_error', code: 'invalid_api_key', message: 'sensitive' } },
        { status: Number(scenario), headers: { 'x-request-id': 'req_test_only' } },
      );
    return Response.json({
      ...valid,
      ...(scenario === 'missing'
        ? { usage: null }
        : scenario === 'invalid'
          ? { usage: { ...valid.usage, total_tokens: 0 } }
          : scenario === 'incomplete'
            ? { status: 'incomplete' }
            : {}),
    });
  };
  await withOpenAiScope({ agent, jobId: 'job', target: 'BR:TEST' }, () =>
    executeFlightReview(
      { job: 'job', reserve, checkpoint, finish },
      scenario === 'no key' ? { ...env, OPENAI_MMV_DISCOVERY_API_KEY: '' } : env,
      transport,
      agent,
    ),
  );
  const outcome = finish.mock.calls[0]![0]!;
  expect(checkpoint).toHaveBeenCalledWith(outcome);
  expect(JSON.stringify(outcome)).not.toMatch(/generic|dedicated|sensitive/);
  return { steps, headers, hash, finish, outcome };
}
describe('MMV Flight', () => {
  for (const [agent, key] of [
    ['BRAND_CONNECTOR', 'brand-only'],
    ['PRODUCT_YEAR', 'my-only'],
    ['SPEC_INTELLIGENCE', 'spec'],
    ['PRICE_INTELLIGENCE', 'price'],
  ] as const) {
    it(agent + ' respects reservation, credential isolation and settlement retry', async () => {
      expect((await run('limit', agent)).steps).not.toContain('provider');
      const result = await run('persist', agent);
      expect(result.headers?.get('Authorization')).toBe('Bearer ' + key);
      expect(result.steps).toEqual(['reserve', 'gate', 'provider', 'checkpoint', 'finish']);
      expect(result.finish).toHaveBeenCalledTimes(2);
      expect((await run('off', agent)).steps).not.toContain('provider');
      expect((await run('after', agent)).outcome.receipt).toBeNull();
      expect((await run('429', agent)).outcome.receipt).toBeNull();
    });
  }
  it('uses only the dedicated credential and exact reserved payload', async () => {
    const { steps, headers, hash, outcome } = await run('ok');
    expect(steps).toEqual(['reserve', 'gate', 'provider', 'checkpoint', 'finish']);
    expect(headers?.get('Authorization')).toBe('Bearer dedicated');
    expect(headers?.get('X-Client-Request-Id')).toBe('job');
    expect(hash).toBe(createHash('sha256').update(body).digest('hex'));
    expect(outcome.receipt).toMatchObject({
      input: 200,
      output: 10,
      cached: 50,
      assessment: 'review',
    });
  });
  it.each([400, 401, 403, 429, 500, 503])('captures HTTP %i without error text', async (http) => {
    const { outcome } = await run(String(http));
    expect(outcome.diagnostic).toMatchObject({
      http,
      requestId: 'req_test_only',
      providerCode: 'invalid_api_key',
      stage: 'HTTP',
    });
    expect(outcome.receipt).toBeNull();
  });
  it.each([
    ['before', 'TIMEOUT_BEFORE_SEND', false],
    ['after', 'TIMEOUT_AFTER_SEND', true],
    ['no key', 'MMV_CONFIGURATION_FAILED', false],
    ['limit', 'MMV_RESERVATION_FAILED', false],
    ['off', 'MMV_GATE_FAILED', false],
    ['missing', 'MMV_USAGE_FAILED', true],
    ['invalid', 'MMV_USAGE_FAILED', true],
    ['parse', 'MMV_PARSE_FAILED', true],
  ])('%s', async (scenario, code, attempted) => {
    const { outcome, steps } = await run(String(scenario));
    expect(steps.includes('provider')).toBe(attempted);
    expect(outcome.diagnostic).toMatchObject({ code, attempted });
    expect(outcome.receipt).toBeNull();
  });
  it('charges known usage even without a usable assessment', async () =>
    expect((await run('incomplete')).outcome.receipt).toMatchObject({
      assessment: '',
      input: 200,
    }));
  it('repeats only settlement after RPC failure', async () => {
    const { finish, steps } = await run('persist');
    expect(finish.mock.calls[0]).toEqual(finish.mock.calls[1]);
    expect(steps.filter((s) => s === 'provider')).toHaveLength(1);
  });
});
