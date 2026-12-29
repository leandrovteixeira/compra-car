import { createHash } from 'node:crypto';

export type SourceTransportReceipt = Readonly<{
  sourceUrl: string;
  stage: 'FETCH' | 'READ_BODY' | 'COMPLETE';
  code: string | null;
  httpStatus: number | null;
  responseReceived: boolean;
  durationMs: number;
  bytes: number | null;
  contentType: string | null;
  contentSha256: string | null;
  transportCode: string | null;
}>;

/** Safe codes only: exception messages may contain URLs, proxy details or credentials. */
export function sourceFailureCode(error: unknown): { code: string; transportCode: string | null } {
  const value = error as { name?: string; code?: string; cause?: { code?: string } } | null;
  const raw = value?.cause?.code ?? value?.code;
  const transportCode = typeof raw === 'string' && /^[A-Z][A-Z0-9_]{1,63}$/u.test(raw) ? raw : null;
  const code =
    transportCode &&
    [
      'SOURCE_SCOPE_INVALID',
      'SOURCE_REDIRECT_UNVERIFIED',
      'SOURCE_REDIRECT_LIMIT',
      'SOURCE_BODY_LIMIT',
    ].includes(transportCode)
      ? transportCode
      : value?.name === 'TimeoutError' || transportCode === 'UND_ERR_CONNECT_TIMEOUT'
        ? 'SOURCE_TIMEOUT'
        : value?.name === 'AbortError'
          ? 'SOURCE_ABORTED'
          : transportCode === 'ERR_INVALID_URL'
            ? 'SOURCE_INVALID_URL'
            : transportCode && /CERT|TLS|SSL/u.test(transportCode)
              ? 'SOURCE_TLS_FAILED'
              : transportCode && /Z_|DECOMPRESS|CONTENT_LENGTH/u.test(transportCode)
                ? 'SOURCE_BODY_DECODE_FAILED'
                : 'SOURCE_TRANSPORT_FAILED';
  return { code, transportCode };
}

export async function fetchSourceObservation(
  sourceUrl: string,
  headers: Headers,
  fetcher: typeof fetch = fetch,
  limits?: { allowedDomains: readonly string[]; maximumBytes?: number },
): Promise<{
  receipt: SourceTransportReceipt;
  response: Response | null;
  bytes: Uint8Array | null;
}> {
  const started = Date.now();
  let response: Response | null = null;
  let stage: SourceTransportReceipt['stage'] = 'FETCH';
  try {
    let current = sourceUrl;
    const allowed = (value: string) => {
      try {
        const u = new URL(value);
        return (
          u.protocol === 'https:' &&
          !u.username &&
          !u.password &&
          !u.port &&
          limits!.allowedDomains.some(
            (d) =>
              u.hostname.toLowerCase() === d.toLowerCase() ||
              u.hostname.toLowerCase().endsWith('.' + d.toLowerCase()),
          )
        );
      } catch {
        return false;
      }
    };
    if (limits && !allowed(current))
      throw Object.assign(new Error(), { code: 'SOURCE_SCOPE_INVALID' });
    for (let redirects = 0; ; redirects++) {
      response = await fetcher(current, {
        method: 'GET',
        headers,
        redirect: limits ? 'manual' : 'follow',
        signal: AbortSignal.timeout(15_000),
      });
      if (!limits || ![301, 302, 303, 307, 308].includes(response.status)) break;
      if (redirects >= 3) throw Object.assign(new Error(), { code: 'SOURCE_REDIRECT_LIMIT' });
      const location = response.headers.get('location');
      if (!location) throw Object.assign(new Error(), { code: 'SOURCE_REDIRECT_UNVERIFIED' });
      const next = new URL(location, current).href;
      if (!allowed(next)) throw Object.assign(new Error(), { code: 'SOURCE_REDIRECT_UNVERIFIED' });
      await response.body?.cancel();
      current = next;
    }
    stage = 'READ_BODY';
    let bytes: Uint8Array;
    if (limits) {
      const maximum = Math.min(limits.maximumBytes ?? 8_000_000, 8_000_000);
      if (Number(response.headers.get('content-length')) > maximum)
        throw Object.assign(new Error(), { code: 'SOURCE_BODY_LIMIT' });
      const reader = response.body?.getReader(),
        chunks: Uint8Array[] = [];
      let total = 0;
      if (reader)
        for (;;) {
          const part = await reader.read();
          if (part.done) break;
          total += part.value.length;
          if (total > maximum) {
            await reader.cancel();
            throw Object.assign(new Error(), { code: 'SOURCE_BODY_LIMIT' });
          }
          chunks.push(part.value);
        }
      bytes = new Uint8Array(total);
      let offset = 0;
      for (const chunk of chunks) {
        bytes.set(chunk, offset);
        offset += chunk.length;
      }
    } else bytes = new Uint8Array(await response.arrayBuffer());
    return {
      response,
      bytes,
      receipt: {
        sourceUrl,
        stage: 'COMPLETE',
        code: response.ok || response.status === 304 ? null : 'SOURCE_HTTP_ERROR',
        httpStatus: response.status,
        responseReceived: true,
        durationMs: Date.now() - started,
        bytes: bytes.length,
        contentType: response.headers.get('content-type'),
        contentSha256: createHash('sha256').update(bytes).digest('hex'),
        transportCode: null,
      },
    };
  } catch (error) {
    return {
      response,
      bytes: null,
      receipt: {
        sourceUrl,
        stage,
        ...sourceFailureCode(error),
        httpStatus: response?.status ?? null,
        responseReceived: response !== null,
        durationMs: Date.now() - started,
        bytes: null,
        contentType: response?.headers.get('content-type') ?? null,
        contentSha256: null,
      },
    };
  }
}
