import { createHash } from 'node:crypto';
import type { BrandConnector, PriceTarget, SourceFirstPriceCandidate } from '@compra-car/core/agents';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { buildCompactPriceRequest, OpenAICompactPriceMatcher } from '../src/price-compact-matcher';

const transport = vi.hoisted(() => ({ count: vi.fn(), create: vi.fn() }));
vi.mock('../src/global-ai-gate', () => ({
  createGatedOpenAi: () => ({ responses: {
    inputTokens: { count: transport.count },
    create: transport.create,
  } }),
}));

const target: PriceTarget = {
  productId: '1234', mmvIdentity: 'mmv-ex', brand: 'Kia', model: 'Niro',
  version: 'EX', modelYear: 2027, currentPrice: null,
};
const candidate: SourceFirstPriceCandidate = {
  sourceUrl: 'https://www.kia.com.br/niro', amount: '194990.00', method: 'HTML_LABEL',
  kind: 'MSRP', status: 'MATCHED', reason: 'CONFIRMED_IDENTITY',
  candidateProductIds: ['1234'],
};
const connector = { brand: 'Kia', market: 'BR' } as BrandConnector;
const wire = JSON.stringify(buildCompactPriceRequest([candidate], [target], connector));
const hash = createHash('sha256').update(wire).digest('hex');

function matcher(authorize = vi.fn()) {
  return new OpenAICompactPriceMatcher('fixture', {
    expectedRequestHash: hash,
    frozen: { wire, productId: '1234', mmvId: 'mmv-ex', modelYear: 2027 },
    scope: { jobId: 'job', agent: 'PRICE_INTELLIGENCE', target: 'BR:Kia' },
    policy: { version: 32, model: 'gpt-5.6-luna', inputTokens: 20000, outputTokens: 1100,
      inputUsdPerMillion: 1, outputUsdPerMillion: 2.4, marginBasisPoints: 2000,
      maximumUsd: 0.03 },
    authorize,
  });
}

describe('frozen Price scope', () => {
  beforeEach(() => vi.resetAllMocks());

  it('rejects catalog or source drift before token count', async () => {
    await expect(matcher().match([candidate], [{ ...target, modelYear: 2028 }], connector, 0.03))
      .rejects.toThrow('COST_FROZEN_PRICE_SCOPE_MISMATCH');
    await expect(matcher().match([{ ...candidate, amount: '199990.00' }], [target], connector, 0.03))
      .rejects.toThrow('COST_FROZEN_PRICE_SCOPE_MISMATCH');
    expect(transport.count).not.toHaveBeenCalled();
    expect(transport.create).not.toHaveBeenCalled();
  });

  it('counts and authorizes before forwarding the exact wire body', async () => {
    const order: string[] = [];
    transport.count.mockImplementation(async () => {
      order.push('count');
      return { input_tokens: 100 };
    });
    const authorize = vi.fn(async () => { order.push('reserve'); });
    transport.create.mockImplementation(async (request: unknown) => {
      order.push('send');
      expect(JSON.stringify(request)).toBe(wire);
      throw Error('TEST_TRANSPORT_STOPS_HERE');
    });
    await expect(matcher(authorize).match([candidate], [target], connector, 0.03))
      .rejects.toThrow('TEST_TRANSPORT_STOPS_HERE');
    expect(order).toEqual(['count', 'reserve', 'send']);
    expect(authorize).toHaveBeenCalledWith(expect.objectContaining({
      requestHash: hash, version: 32, inputTokens: 120, maximumUsd: 0.00276,
    }));
  });
});
