import { afterEach, describe, expect, it, vi } from 'vitest';
import { operationalResearch } from '../run-price';
import type { BrandConnector, PriceTarget } from '@compra-car/core/agents';
import type { SourceFirstPriceEnvelope } from '../price-source-first-envelope';
afterEach(() => vi.unstubAllGlobals());
describe('frozen source-first Price transport', () => {
  it('fetches only the exact frozen official URL and does not need provider keys', async () => {
    const url = 'https://www.ford.com.br/picapes/ranger/compare-as-versoes/xls-3-0-diesel-4wd-at/';
    const target: PriceTarget = {
      productId: '1236',
      mmvIdentity: 'canonical',
      brand: 'Ford',
      model: 'Ranger',
      version: 'XLS 3.0 4x4 V6',
      modelYear: 2027,
      currentPrice: null,
    };
    const frozen: SourceFirstPriceEnvelope = {
      kind: 'PRICE_SOURCE_FIRST',
      brand: 'Ford',
      market: 'BR',
      maximumUsd: 0,
      maximumProviderCalls: 0,
      target: {
        productId: '1236',
        mmvId: 'canonical',
        model: 'Ranger',
        version: target.version,
        modelYear: 2027,
      },
      observation: {
        currencyCode: 'BRL',
        msrpAmount: '309600.00',
        sourceUrl: url,
        contentHash: 'a'.repeat(64),
      },
    };
    const fetch = vi.fn(async (requested: RequestInfo | URL) => ({
      ok: true,
      url: String(requested),
      text: async () => '<h1>Ford Ranger XLS 3.0 4x4 V6 2027</h1><p>Preço sugerido R$ 309.600</p>',
    }));
    vi.stubGlobal('fetch', fetch);
    const r = await operationalResearch({}, () => {}, false, undefined, frozen);
    const connector: BrandConnector = {
      id: 'connector',
      targetId: 'target',
      version: 1,
      status: 'ACTIVE',
      brand: 'Ford',
      market: 'BR',
      fingerprint: 'a'.repeat(64),
      sourceFindingId: null,
      activatedBy: null,
      activatedAt: '2026-12-13T00:00:00Z',
      createdAt: '2026-12-13T00:00:00Z',
      supersededAt: null,
      searchHints: [],
      terminologyHints: [],
      allowedDomains: ['ford.com.br'],
      sourceEntries: [
        { type: 'MODEL_PAGE', url: 'https://www.ford.com.br/picapes/ranger/', priority: 0 },
      ],
    };
    const result = await r.researchPrices([target], connector);
    expect(fetch).toHaveBeenCalledOnce();
    expect(fetch.mock.calls[0]?.[0]).toBe(url);
    expect(result.usage).toEqual([]);
    expect(result.observations.length).toBeGreaterThan(0);
    expect(result.observations.every((o) => o.msrpAmount === '309600.00')).toBe(true);
  });
});
