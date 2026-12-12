import { createHash } from 'node:crypto';
import { readJeepSpecSnapshot, type JeepSpecProduct } from '@compra-car/core/agents';
export async function fetchJeepSpecSource(
  productId: JeepSpecProduct,
  transport: typeof fetch = fetch,
) {
  const html = await transport('https://www.jeep.com.br/compass.html', {
    signal: AbortSignal.timeout(15000),
    redirect: 'error',
  });
  if (!html.ok) throw Object.assign(Error('SPEC_SOURCE_HTTP_ERROR'), { status: html.status });
  const text = await html.text();
  if (text.length > 2_000_000) throw Error('SPEC_SOURCE_SIZE_INVALID');
  const snapshot = readJeepSpecSnapshot(text, productId);
  const pdf = await transport(snapshot.pdfUrl, {
    signal: AbortSignal.timeout(15000),
    redirect: 'error',
  });
  if (!pdf.ok) throw Object.assign(Error('SPEC_SOURCE_HTTP_ERROR'), { status: pdf.status });
  const bytes = Buffer.from(await pdf.arrayBuffer());
  if (bytes.length > 2_000_000 || bytes.subarray(0, 5).toString() !== '%PDF-')
    throw Error('SPEC_SOURCE_DOCUMENT_INVALID');
  if (createHash('sha256').update(bytes).digest('hex') !== snapshot.pdfSha256)
    throw Error('SPEC_SOURCE_DOCUMENT_CHANGED');
  return snapshot;
}
