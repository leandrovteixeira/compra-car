import { createHash } from 'node:crypto';
import manifest from './ford-spec-document-manifest.json';
import { classifyFordIdentitySource } from './brand-mmv-handoff';

export const FORD_DOCUMENT_REVISION = 'FORD_VERIFIED_DOCUMENT_V1';
export type FordDocumentManifest = (typeof manifest)[number];
/** Sprint27 verified-region replay. Unseen document bytes never inherit a transcription. */
export function fordDocumentManifest(
  model: string,
  version: string,
  modelYear: number,
): FordDocumentManifest | null {
  return (
    manifest.find((m) => m.model === model && m.version === version && m.modelYear === modelYear) ??
    null
  );
}
export function verifyFordDocument(input: {
  model: string;
  version: string;
  modelYear: number;
  html: string;
  htmlUrl: string;
  pdfUrl: string;
  pdfBytes: Uint8Array;
}) {
  if (new TextDecoder().decode(input.pdfBytes.subarray(0, 5)) !== '%PDF-')
    throw Error('FORD_SPEC_DOCUMENT_UNVERIFIED');
  return verifyFordDocumentReference({
    ...input,
    pdfSha256: createHash('sha256').update(input.pdfBytes).digest('hex'),
  });
}
export function verifyFordDocumentReference(input: {
  model: string;
  version: string;
  modelYear: number;
  html: string;
  htmlUrl: string;
  pdfUrl: string;
  pdfSha256: string;
}) {
  const m = fordDocumentManifest(input.model, input.version, input.modelYear);
  if (
    !m ||
    input.htmlUrl !== m.htmlUrl ||
    input.pdfUrl !== m.pdfUrl ||
    input.pdfSha256 !== m.pdfSha256
  )
    throw Error('FORD_SPEC_DOCUMENT_UNVERIFIED');
  const classified = classifyFordIdentitySource({
    url: m.htmlUrl,
    sourceType: 'MODEL_PAGE',
    html: input.html,
    httpStatus: 200,
    sha256: createHash('sha256').update(input.html).digest('hex'),
    snapshotId: 'capture',
  });
  if (
    !classified.variants.some(
      (v) => v.model === m.model && v.version === m.version && v.modelYear === m.modelYear,
    )
  )
    throw Error('FORD_SPEC_MODEL_YEAR_OR_VERSION_CONFLICT');
  const path = new URL(m.pdfUrl).pathname;
  if (!input.html.includes(path) && !input.html.includes(path.replaceAll('%20', ' ')))
    throw Error('FORD_SPEC_DOCUMENT_NOT_LINKED');
  return m;
}
