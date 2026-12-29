import { describe, expect, it } from 'vitest';
import { fetchSourceObservation, sourceFailureCode } from '../source-monitor-transport';

const url = 'https://www.ford.com.br/todos-os-veiculos/';
const headers = new Headers();

describe('source monitor transport receipts', () => {
  it('rejects a redirect beyond verified domains before requesting it', async () => {
    let calls = 0;
    const r = await fetchSourceObservation(
      'https://official.example/model',
      headers,
      (async () => {
        calls++;
        return new Response(null, {
          status: 302,
          headers: { location: 'https://unverified.example/model' },
        });
      }) as typeof fetch,
      { allowedDomains: ['official.example'] },
    );
    expect(calls).toBe(1);
    expect(r.receipt.code).toBe('SOURCE_REDIRECT_UNVERIFIED');
  });
  it('enforces the streamed response limit and keeps the received HTTP status', async () => {
    const r = await fetchSourceObservation(
      'https://official.example/model',
      headers,
      (async () => new Response('too long')) as typeof fetch,
      { allowedDomains: ['official.example'], maximumBytes: 2 },
    );
    expect(r.receipt).toMatchObject({ httpStatus: 200, code: 'SOURCE_BODY_LIMIT', bytes: null });
  });
  it('preserves body/hash for successful evidence', async () => {
    const result = await fetchSourceObservation(
      url,
      headers,
      (async () => new Response('Ford', { status: 200 })) as typeof fetch,
    );
    expect(result.receipt).toMatchObject({
      stage: 'COMPLETE',
      code: null,
      httpStatus: 200,
      responseReceived: true,
      bytes: 4,
    });
    expect(result.receipt.contentSha256).toHaveLength(64);
  });
  it.each([403, 404, 500, 503])('keeps actual HTTP %i instead of synthetic 599', async (status) => {
    const result = await fetchSourceObservation(
      url,
      headers,
      (async () => new Response('unavailable', { status })) as typeof fetch,
    );
    expect(result.receipt).toMatchObject({
      code: 'SOURCE_HTTP_ERROR',
      httpStatus: status,
      responseReceived: true,
    });
  });
  it('distinguishes timeout before headers', async () => {
    const result = await fetchSourceObservation(url, headers, (async () => {
      throw new DOMException('private proxy detail', 'TimeoutError');
    }) as typeof fetch);
    expect(result.receipt).toMatchObject({
      code: 'SOURCE_TIMEOUT',
      stage: 'FETCH',
      httpStatus: null,
      responseReceived: false,
    });
    expect(JSON.stringify(result.receipt)).not.toContain('private proxy');
  });
  it('preserves received HTTP status when body decompression fails', async () => {
    const response = new Response('body', { status: 200 });
    response.arrayBuffer = async () => {
      throw Object.assign(new Error('sensitive body'), { cause: { code: 'Z_DATA_ERROR' } });
    };
    const result = await fetchSourceObservation(
      url,
      headers,
      (async () => response) as typeof fetch,
    );
    expect(result.receipt).toMatchObject({
      stage: 'READ_BODY',
      code: 'SOURCE_BODY_DECODE_FAILED',
      transportCode: 'Z_DATA_ERROR',
      httpStatus: 200,
      responseReceived: true,
      bytes: null,
    });
  });
  it.each([
    [{ name: 'AbortError' }, 'SOURCE_ABORTED'],
    [{ cause: { code: 'ERR_INVALID_URL' } }, 'SOURCE_INVALID_URL'],
    [{ cause: { code: 'CERT_HAS_EXPIRED' } }, 'SOURCE_TLS_FAILED'],
    [{ cause: { code: 'UND_ERR_SOCKET' } }, 'SOURCE_TRANSPORT_FAILED'],
  ])('normalizes errors without logging messages', (error, code) => {
    expect(sourceFailureCode(error).code).toBe(code);
  });
  it('rejects unsafe provider codes in receipts', () => {
    expect(sourceFailureCode({ code: 'https://user:password@internal' }).transportCode).toBeNull();
  });
});
