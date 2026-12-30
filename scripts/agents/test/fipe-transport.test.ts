import { describe, expect, it, vi } from 'vitest';
import { fipeRetryAfter, readFipeJson } from '../fipe-agent-pilot';
import { classifyRuntimeFailure } from '@compra-car/core/agents';

describe('bounded FIPE transport', () => {
  it('persists Retry-After for shared job backoff without another HTTP call', async () => {
    const fetcher = vi
      .fn<typeof fetch>()
      .mockResolvedValue(new Response(null, { status: 429, headers: { 'retry-after': '7200' } }));
    const error = await readFipeJson('/cars/brands', { count: 0, max: 25 }, fetcher).catch(
      (failure: unknown) => failure,
    );
    expect(classifyRuntimeFailure(error)).toMatchObject({
      code: 'FIPE_RATE_LIMITED',
      failureClass: 'SOURCE_UNAVAILABLE',
      recovery: 'SHARED_SOURCE_COOLDOWN',
      retryAfterMs: 7200000,
    });
    expect(fetcher).toHaveBeenCalledTimes(1);
    expect(fipeRetryAfter(null)).toBe(3600000);
    expect(fipeRetryAfter('0')).toBe(60000);
    expect(fipeRetryAfter('999999')).toBe(86400000);
    expect(
      fipeRetryAfter('Wed, 30 Dec 2026 20:00:00 GMT', Date.parse('2026-12-30T19:00:00Z')),
    ).toBe(3600000);
  });
  it('retries one transient GET and accounts for both attempts', async () => {
    const fetcher = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(new Response('unavailable', { status: 502 }))
      .mockResolvedValueOnce(Response.json([{ code: '1', name: 'Jeep' }]));
    const delay = vi.fn(async () => {});
    const budget = { count: 0, max: 4 };
    await expect(readFipeJson('/cars/brands', budget, fetcher, delay)).resolves.toHaveLength(1);
    expect(fetcher).toHaveBeenCalledTimes(2);
    expect(delay).toHaveBeenCalledExactlyOnceWith(750);
    expect(budget.count).toBe(2);
    fetcher.mockResolvedValueOnce(new Response(null, { status: 503 }));
    await expect(readFipeJson('/cars/brands', budget, fetcher, delay)).rejects.toThrow(
      'FIPE_HTTP_503',
    );
    expect(budget.count).toBe(3);
  });

  it('keeps timeout diagnostics without exceeding the request cap', async () => {
    const fetcher = vi
      .fn<typeof fetch>()
      .mockRejectedValue(new DOMException('timeout', 'TimeoutError'));
    const log = vi.fn();
    await expect(
      readFipeJson('/cars/brands', { count: 0, max: 1 }, fetcher, undefined, log),
    ).rejects.toThrow('FIPE_REQUEST_TIMEOUT');
    expect(fetcher).toHaveBeenCalledTimes(1);
    expect(log).toHaveBeenCalledWith(
      'FIPE transport: stage=brands code=FIPE_REQUEST_TIMEOUT requests=1 retry=false',
    );
  });

  it('does not retry throttling, invalid payloads or unclassified failures', async () => {
    const delay = vi.fn(async () => {});
    const fetcher = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(new Response(null, { status: 429 }))
      .mockResolvedValueOnce(new Response('not JSON'))
      .mockRejectedValueOnce(new TypeError('fetch failed'));
    for (const code of ['FIPE_RATE_LIMITED', 'FIPE_RESPONSE_INVALID_JSON', 'FIPE_NETWORK_ERROR']) {
      await expect(
        readFipeJson('/cars/brands', { count: 0, max: 4 }, fetcher, delay),
      ).rejects.toThrow(code);
    }
    expect(delay).not.toHaveBeenCalled();
  });
});
