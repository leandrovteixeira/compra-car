import { describe, expect, it, vi } from 'vitest';
import { LatestMmvRequest } from '../src/application/admin/mmv-resolution-search';
import { parseMmvCommand, parseMmvIdentity } from '../src/application/admin/mmv-resolution-request';

describe('deterministic MMV live requests', () => {
  it('aborts the old request and discards its result even if the transport ignores cancellation', async () => {
    const pending: ((response: Response) => void)[] = [];
    const signals: AbortSignal[] = [];
    const transport = vi.fn((_url: unknown, init?: RequestInit) => {
      signals.push(init!.signal as AbortSignal);
      return new Promise<Response>((resolve) => pending.push(resolve));
    }) as unknown as typeof fetch;
    const latest = new LatestMmvRequest();
    const accept = vi.fn();
    const error = vi.fn();
    const first = latest.run('/first', accept, error, transport);
    const second = latest.run('/second', accept, error, transport);
    expect(signals[0]!.aborted).toBe(true);
    pending[1]!(Response.json({ status: 'EXACT' }));
    await second;
    pending[0]!(Response.json({ status: 'NONE' }));
    await first;
    expect(accept).toHaveBeenCalledExactlyOnceWith({ status: 'EXACT' });
    expect(error).not.toHaveBeenCalled();
  });

  it('keeps loading errors distinct from a successful empty catalog result', async () => {
    const latest = new LatestMmvRequest();
    const accept = vi.fn();
    const fail = vi.fn();
    await latest.run('/query', accept, fail, (async () =>
      Response.json({ error: 'Catálogo indisponível' }, { status: 503 })) as typeof fetch);
    expect(accept).not.toHaveBeenCalled();
    expect(fail).toHaveBeenCalledWith('Catálogo indisponível');
    await latest.run('/query', accept, fail, (async () =>
      Response.json({ status: 'NONE', matches: [] })) as typeof fetch);
    expect(accept).toHaveBeenCalledWith({ status: 'NONE', matches: [] });
  });

  it('discards a late error after clearing or changing the identity', async () => {
    let reject!: (error: Error) => void;
    const transport = vi.fn(
      () =>
        new Promise<Response>((_resolve, fail) => {
          reject = fail;
        }),
    ) as unknown as typeof fetch;
    const latest = new LatestMmvRequest();
    const accept = vi.fn();
    const fail = vi.fn();
    const pending = latest.run('/old-identity', accept, fail, transport);
    latest.cancel();
    reject(new Error('late network failure'));
    await pending;
    expect(accept).not.toHaveBeenCalled();
    expect(fail).not.toHaveBeenCalled();
    expect(transport).toHaveBeenCalledWith(
      '/old-identity',
      expect.objectContaining({ cache: 'no-store' }),
    );
  });

  it('requires the commercial identity and excludes MY and price from the command identity', () => {
    expect(
      parseMmvIdentity({
        brand: 'GWM',
        model: 'Ora 5',
        version: '  BEV58 ',
        modelYear: 2027,
        amount: 1,
      }),
    ).toEqual({
      brand: 'GWM',
      model: 'Ora 5',
      version: 'BEV58',
      powertrain: null,
      propulsion: null,
      bodyStyle: null,
    });
    expect(parseMmvIdentity({ brand: 'GWM', model: 'Ora 5', version: '' })).toMatchObject({
      version: '',
    });
    expect(parseMmvCommand({ action: 'REJECT' })).toBeNull();
    expect(parseMmvCommand({ action: 'DEFER' })).toBeNull();
  });
});
