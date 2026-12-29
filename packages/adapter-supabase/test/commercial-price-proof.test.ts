import { createHash } from 'node:crypto';
import { gzipSync } from 'node:zlib';
import { describe, expect, it } from 'vitest';
import { deriveCommercialReviewProof } from '../src/commercial-price-proof';
const sha = (s: string | Uint8Array) => createHash('sha256').update(s).digest('hex');
const body = 'Alpha Luxury MY2027 Preço R$ 123.450 entre 01/12/2026 e 31/12/2026.';
const compressed = gzipSync(body),
  t = {
    productId: '1',
    mmvId: 'm',
    brand: 'North',
    model: 'Alpha',
    version: 'Luxury',
    modelYear: 2027,
  };
const row = {
  evidenceId: 'e',
  inputHash: 'h',
  sourceUrl: 'https://north.example/alpha',
  capturedAt: '2026-12-29T12:00:00Z',
  amount: '123450.00',
  target: t,
  targets: [t],
  artifactHash: sha(body),
  compressedHash: sha(compressed),
  byteLength: Buffer.byteLength(body),
  gzipBase64: compressed.toString('base64'),
  textHash: sha(body),
  contentType: 'text/html',
};
describe('raw commercial review integrity', () => {
  it('verifies compressed bytes, raw bytes and snapshot text before deriving proof', () => {
    expect(deriveCommercialReviewProof(row).proof?.amount).toBe('123450.00');
  });
  it('rejects changed gzip, raw hash, length or snapshot text', () => {
    for (const changed of [
      { gzipBase64: gzipSync('different').toString('base64') },
      { artifactHash: '0'.repeat(64) },
      { byteLength: 1 },
      { textHash: '0'.repeat(64) },
    ])
      expect(deriveCommercialReviewProof({ ...row, ...changed }).proof).toBeNull();
  });
});
