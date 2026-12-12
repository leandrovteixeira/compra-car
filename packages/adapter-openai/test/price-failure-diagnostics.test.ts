import OpenAI from 'openai';
import type * as Gate from '../src/global-ai-gate';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type {
  BrandConnector,
  PriceTarget,
  SourceFirstPriceCandidate,
} from '@compra-car/core/agents';
import { buildCompactPriceRequest, OpenAICompactPriceMatcher } from '../src/price-compact-matcher';
import { hashBoundedRequest } from '../src/bounded-execution';
import {
  PriceExecutionDiagnostics,
  withPriceDiagnostics,
} from '../src/price-execution-diagnostics';

const fixture = vi.hoisted(() => ({ send: vi.fn<typeof fetch>() }));
vi.mock('../src/global-ai-gate', async (importOriginal) => {
  const actual = await importOriginal<typeof Gate>();
  return {
    ...actual,
    createGatedOpenAi: (agent: string, options: ConstructorParameters<typeof OpenAI>[0]) =>
      new OpenAI({
        ...options,
        fetch: actual.guardedOpenAiFetch(agent, fixture.send, {
          APP_ENV: 'qa',
          SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co',
          SUPABASE_SERVER_KEY: 'synthetic-server-key',
        }),
      }),
  };
});

const target = {
  productId: '1234',
  mmvIdentity: 'mmv-ex',
  brand: 'Kia',
  model: 'Niro',
  version: 'EX',
  modelYear: 2027,
  currentPrice: null,
} as PriceTarget;
const candidate = {
  sourceUrl: 'https://www.kia.com.br/niro',
  amount: '194990.00',
  method: 'HTML_LABEL',
  kind: 'MSRP',
  status: 'MATCHED',
  reason: 'CONFIRMED_IDENTITY',
  candidateProductIds: ['1234'],
} as SourceFirstPriceCandidate;
const connector = { brand: 'Kia', market: 'BR' } as BrandConnector;
const request = buildCompactPriceRequest([candidate], [target], connector);
const decisions = {
  decisions: [
    {
      candidateIndex: 0,
      productId: '1234',
      status: 'IDENTITY_MATCHED_MY_UNVERIFIED',
      reason: 'fixture',
    },
  ],
};
const responseBody = (text = JSON.stringify(decisions)) => ({
  id: 'resp_fixture',
  object: 'response',
  status: 'completed',
  usage: {
    input_tokens: 334,
    output_tokens: 20,
    input_tokens_details: { cached_tokens: 0 },
    output_tokens_details: { reasoning_tokens: 0 },
  },
  output: [
    {
      type: 'message',
      role: 'assistant',
      content: [{ type: 'output_text', text, annotations: [] }],
    },
  ],
});
function setup(provider: () => Promise<Response>, gate = 'ALLOWED', counterStatus = 200) {
  let generations = 0;
  const count = vi.fn();
  const authorize = vi.fn(async () => undefined);
  fixture.send.mockImplementation(async (input) => {
    const url = String(input);
    if (url.includes('/rpc/')) return Response.json(gate);
    if (url.endsWith('/input_tokens')) {
      count();
      return Response.json(
        counterStatus === 200 ? { input_tokens: 334 } : { error: { message: 'counter secret' } },
        { status: counterStatus },
      );
    }
    generations++;
    return provider();
  });
  const matcher = new OpenAICompactPriceMatcher('synthetic-key', {
    expectedRequestHash: hashBoundedRequest(request),
    frozen: { wire: JSON.stringify(request), productId: '1234', mmvId: 'mmv-ex', modelYear: 2027 },
    scope: { jobId: 'job-fixture', agent: 'PRICE_INTELLIGENCE', target: 'BR:Kia' },
    policy: {
      version: 37,
      model: request.model,
      inputTokens: 20000,
      outputTokens: 1100,
      inputUsdPerMillion: 1,
      outputUsdPerMillion: 2.4,
      marginBasisPoints: 2000,
      maximumUsd: 0.03,
    },
    authorize,
  });
  const diagnostic = new PriceExecutionDiagnostics('job-fixture', 'attempt-fixture');
  const run = async (targets = [target]) => {
    try {
      return await withPriceDiagnostics(diagnostic, () =>
        matcher.match([candidate], targets, connector, 0.03),
      );
    } catch (error) {
      diagnostic.failure(error);
      throw error;
    }
  };
  return { run, diagnostic, count, authorize, generations: () => generations };
}
describe('Price failure metadata using the real SDK and fake transport', () => {
  beforeEach(() => vi.resetAllMocks());
  it('omits incompatible legacy cache retention before freezing a new request', () => {
    expect(request).not.toHaveProperty('prompt_cache_retention');
    const d = new PriceExecutionDiagnostics('job', 'attempt');
    d.request(request.model, hashBoundedRequest(request));
    expect(d.snapshot().model).toBe('gpt-5.6-luna');
  });
  it('records only allowlisted provider error codes and parameter names', async () => {
    const s = setup(async () =>
      Response.json(
        {
          error: {
            message: 'sensitive',
            code: 'unsupported_parameter',
            param: 'prompt_cache_retention',
          },
        },
        { status: 400 },
      ),
    );
    await expect(s.run()).rejects.toThrow();
    expect(s.diagnostic.snapshot()).toMatchObject({
      providerErrorCode: 'unsupported_parameter',
      providerErrorParam: 'prompt_cache_retention',
    });
    expect(JSON.stringify(s.diagnostic.snapshot())).not.toContain('sensitive');
  });
  it('rejects drift before invoking the SDK', async () => {
    const s = setup(async () => Response.json(responseBody()));
    await expect(s.run([{ ...target, modelYear: 2028 }])).rejects.toThrow('SCOPE_MISMATCH');
    expect(fixture.send).not.toHaveBeenCalled();
    expect(s.diagnostic.snapshot()).toMatchObject({
      stage: 'REQUEST_VALIDATION',
      sendState: 'NOT_STARTED',
    });
  });
  it('does not classify an HTTP failure of the counter as a generation response', async () => {
    const s = setup(async () => Response.json(responseBody()), 'ALLOWED', 503);
    await expect(s.run()).rejects.toThrow();
    expect(s.generations()).toBe(0);
    expect(s.authorize).not.toHaveBeenCalled();
    expect(s.diagnostic.snapshot()).toMatchObject({
      stage: 'TOKEN_COUNT',
      code: 'PRICE_HTTP_503',
      httpStatus: 503,
      sendState: 'NOT_STARTED',
    });
  });
  it.each([400, 401, 429, 500, 503])(
    'records HTTP %i without retries or secret error bodies',
    async (status) => {
      const s = setup(async () =>
        Response.json(
          { error: { message: 'secret-prompt-token' } },
          { status, headers: { 'x-request-id': 'req_fixture' } },
        ),
      );
      await expect(s.run()).rejects.toThrow();
      expect(s.generations()).toBe(1);
      expect(s.diagnostic.snapshot()).toMatchObject({
        stage: 'PROVIDER_TRANSPORT',
        code: `PRICE_HTTP_${status}`,
        httpStatus: status,
        providerRequestId: 'req_fixture',
        sendState: 'RESPONSE_RECEIVED',
        countedInputTokens: 334,
      });
      expect(JSON.stringify(s.diagnostic.snapshot())).not.toContain('secret-prompt-token');
    },
  );
  it('retains uncertainty after a timeout and never retries', async () => {
    const s = setup(async () => {
      throw new DOMException('sensitive body', 'TimeoutError');
    });
    await expect(s.run()).rejects.toThrow();
    expect(s.generations()).toBe(1);
    expect(s.diagnostic.snapshot()).toMatchObject({
      sendState: 'UNCERTAIN',
      stage: 'PROVIDER_TRANSPORT',
      providerRequestId: null,
      providerResponseId: null,
      resultState: 'NOT_PERSISTED',
      code: 'PRICE_TIMEOUT',
    });
  });
  it('keeps response IDs and usage if successful HTTP is followed by bad output', async () => {
    const s = setup(async () =>
      Response.json(responseBody('sensitive non-JSON'), {
        headers: { 'x-request-id': 'req_fixture' },
      }),
    );
    await expect(s.run()).rejects.toThrow('PRICE_COMPACT_BAD_OUTPUT');
    expect(s.diagnostic.snapshot()).toMatchObject({
      code: 'PRICE_COMPACT_BAD_OUTPUT',
      stage: 'RESPONSE_PARSING',
      sendState: 'RESPONSE_RECEIVED',
      providerResponseId: 'resp_fixture',
      providerRequestId: 'req_fixture',
      usage: { inputTokens: 334, outputTokens: 20 },
    });
    expect(JSON.stringify(s.diagnostic.snapshot())).not.toContain('sensitive');
  });
  it('accepts a response without request ID and does not invent one', async () => {
    const s = setup(async () => Response.json(responseBody()));
    await s.run();
    expect(s.diagnostic.snapshot()).toMatchObject({
      code: null,
      providerRequestId: null,
      providerResponseId: 'resp_fixture',
      httpStatus: 200,
      sendState: 'RESPONSE_RECEIVED',
    });
  });
  it('refuses an incomplete response before JSON parsing', async () => {
    const s = setup(async () => Response.json({ ...responseBody(''), status: 'incomplete' }));
    await expect(s.run()).rejects.toThrow('PRICE_COMPACT_RESPONSE_INCOMPLETE');
    expect(s.generations()).toBe(1);
  });
  it('records gate refusal as not sent', async () => {
    const s = setup(async () => Response.json(responseBody()), 'OFF');
    await expect(s.run()).rejects.toThrow();
    expect(s.generations()).toBe(0);
    expect(s.diagnostic.snapshot()).toMatchObject({
      sendState: 'NOT_STARTED',
      code: 'GLOBAL_AI_GATE_DENIED',
    });
  });
});
