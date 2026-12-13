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
    value?.name === 'TimeoutError' || transportCode === 'UND_ERR_CONNECT_TIMEOUT'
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
): Promise<{
  receipt: SourceTransportReceipt;
  response: Response | null;
  bytes: Uint8Array | null;
}> {
  const started = Date.now();
  let response: Response | null = null;
  let stage: SourceTransportReceipt['stage'] = 'FETCH';
  try {
    response = await fetcher(sourceUrl, {
      method: 'GET',
      headers,
      redirect: 'follow',
      signal: AbortSignal.timeout(15_000),
    });
    stage = 'READ_BODY';
    const bytes = new Uint8Array(await response.arrayBuffer());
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
