import { createHash } from 'node:crypto';
import { gzipSync } from 'node:zlib';
import { describe, it, expect, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { derivePriceMyWork, refreshPriceMyApplicability } from '../src/price-my-applicability';
const hash = (v: string | Uint8Array) => createHash('sha256').update(v).digest('hex');
const target = {
  productId: '1',
  mmvId: 'm',
  brand: 'North',
  model: 'Alpha',
  version: 'Luxury',
  modelYear: 2027,
};
const document = (body: string, id = 'main') => {
  const compressed = gzipSync(body);
  return {
    snapshotId: id,
    sourceUrl: `https://official.example/${id}`,
    capturedAt: '2026-12-29T12:00:00Z',
    artifactHash: hash(body),
    compressedHash: hash(compressed),
    byteLength: Buffer.byteLength(body),
    gzipBase64: compressed.toString('base64'),
    contentType: 'text/html',
    textHash: hash(body),
  };
};
const primary = document('Alpha Luxury Preço R$ 225.000.');
const work = {
  findingId: 'f',
  inputHash: 'h',
  target,
  targets: [target],
  amount: '225000.00',
  primaryUrl: primary.sourceUrl,
  primaryArtifactHash: primary.artifactHash,
  coverageComplete: true,
  documents: [primary, document('Alpha Luxury MY2027 Preço R$ 225.000.', 'conditions')],
};
describe('MY artifact and receipt adapter', () => {
  it('selects an existing MY only when a supplementary source proves it for an initially unassigned candidate', async () => {
    const next = { ...target, productId: '2', modelYear: 2028 };
    const result = await derivePriceMyWork({
      ...work,
      target: next,
      targets: [target, next],
      targetSelectable: true,
    });
    expect(result).toMatchObject({
      status: 'VERIFIED',
      proof: { productId: '1', modelYear: 2027 },
    });
  });
  it('derives supplementary MY after validating original bytes', async () =>
    expect(await derivePriceMyWork(work)).toMatchObject({
      status: 'VERIFIED',
      proof: { modelYear: 2027 },
    }));
  it('fails closed on tampered compressed/raw/text/length evidence', async () => {
    for (const change of [
      { compressedHash: hash('bad') },
      { artifactHash: hash('bad') },
      { textHash: hash('bad') },
      { byteLength: 1 },
    ])
      expect(
        (await derivePriceMyWork({ ...work, documents: [{ ...primary, ...change }] })).status,
      ).toBe('INVALID_COMMERCIAL_EVIDENCE');
  });
  it('uses the existing bounded PDF text decoder and verifies its result', async () => {
    const text = 'Alpha Luxury MY2027 Preço R$ 225.000.';
    const pdf = {
      ...document('raw-pdf', 'pdf'),
      contentType: 'application/pdf',
      textHash: hash(text),
    };
    expect(
      (await derivePriceMyWork({ ...work, documents: [primary, pdf] }, async () => text)).status,
    ).toBe('VERIFIED');
    expect(
      (
        await derivePriceMyWork(
          { ...work, documents: [primary, pdf] },
          async () => text + ' altered',
        )
      ).status,
    ).toBe('INVALID_COMMERCIAL_EVIDENCE');
  });
  it('records the expected evidence revision without provider dispatch or publication', async () => {
    const rpc = vi.fn(async (name: string) => ({
      data: name === 'qa_price_my_work' ? [work] : null,
      error: null,
    }));
    expect(await refreshPriceMyApplicability({ rpc } as unknown as SupabaseClient)).toEqual({
      verified: 1,
      pending: 0,
      providerCalls: 0,
      costUsd: 0,
    });
    expect(rpc).toHaveBeenLastCalledWith(
      'qa_price_my_record',
      expect.objectContaining({
        p_finding: 'f',
        p_input_hash: 'h',
        p_assessment: expect.objectContaining({ status: 'VERIFIED' }),
      }),
    );
    expect(rpc.mock.calls.map((c) => c[0])).toEqual(['qa_price_my_work', 'qa_price_my_record']);
    expect(rpc).toHaveBeenCalledWith('qa_price_my_work', { p_run: null, p_limit: 1 });
  });
});
