import { describe, expect, it } from 'vitest';
import { assessPriceModelYear } from '../src/agents/price-my-applicability';
const t = {
  productId: '1',
  mmvId: 'm',
  brand: 'North',
  model: 'Alpha',
  version: 'Luxury',
  modelYear: 2027,
};
const doc = (body: string, id = 'main') => ({
  body,
  snapshotId: id,
  sourceUrl: `https://official.example/${id}`,
  artifactHash: id,
  capturedAt: '2026-12-29T15:00:00Z',
});
const main = doc('Alpha Luxury Preço R$ 225.000.');
const run = (documents = [main], targets = [t], coverageComplete = true) =>
  assessPriceModelYear({
    target: t,
    targets,
    amount: '225000.00',
    primaryUrl: main.sourceUrl,
    primaryArtifactHash: main.artifactHash,
    documents,
    coverageComplete,
  });
describe('commercial price MY applicability', () => {
  it('never treats one active canonical product as MY evidence', () =>
    expect(run()).toMatchObject({
      status: 'NEEDS_CONFIRMATION',
      proof: null,
      base: { modelYear: null },
    }));
  it('uses official conditions from another document and preserves their period', () =>
    expect(
      run([
        main,
        doc('Alpha Luxury 26/27 Preço R$ 225.000 entre 01/12/2026 e 31/12/2026.', 'terms'),
      ]),
    ).toMatchObject({
      status: 'VERIFIED',
      proof: {
        modelYear: 2027,
        startsOn: '2026-12-01',
        endsOn: '2026-12-31',
        sourceUrl: 'https://official.example/terms',
      },
    }));
  it('keeps several canonical MYs as choices, without guessing the price applicability', () =>
    expect(run([main], [{ ...t, productId: '2', modelYear: 2026 }, t])).toMatchObject({
      status: 'NEEDS_CONFIRMATION',
      choices: [
        { productId: '2', modelYear: 2026 },
        { productId: '1', modelYear: 2027 },
      ],
    }));
  it('blocks contradictory official prices for the same MY', () =>
    expect(run([main, doc('Alpha Luxury MY2027 Preço R$ 235.000.', 'other')]).status).toBe(
      'CONTRADICTORY_SOURCE',
    ));
  it('rejects a clear price applicable to another MY', () =>
    expect(run([main, doc('Alpha Luxury MY2026 Preço R$ 225.000.', 'other')]).status).toBe(
      'YEAR_CONFLICT',
    ));
  it('does not borrow a sibling trim MY', () =>
    expect(run([main, doc('Alpha Sport MY2027 Preço R$ 225.000.', 'other')]).status).toBe(
      'NEEDS_CONFIRMATION',
    ));
  it('never turns FIPE or a deposit into the base MSRP', () => {
    for (const body of [
      'Alpha Luxury Tabela FIPE R$ 225.000.',
      'Alpha Luxury Reserva de R$ 225.000.',
    ])
      expect(run([doc(body)]).status).toBe('INVALID_COMMERCIAL_EVIDENCE');
  });
  it('blocks automatic/operator applicability while source coverage is incomplete', () =>
    expect(run([main], [t], false).status).toBe('INCOMPLETE_COVERAGE'));
  it('keeps different MY campaigns separate in a shared document', () => {
    const r = run([
      main,
      doc(
        '<p>Alpha Luxury 26/26 Preço R$ 215.000 entre 01/01/2026 e 31/01/2026.</p><p>Alpha Luxury 26/27 Preço R$ 225.000 entre 01/12/2026 e 31/12/2026.</p>',
        'terms',
      ),
    ]);
    expect(r.status).toBe('VERIFIED');
    expect(r.proof?.commercialTerms).not.toContain('215.000');
  });
  it('applies the same rules across manufacturers and confirmed commercial aliases', () => {
    for (const brand of ['GWM', 'BAIC', 'Kia', 'Jeep', 'Volkswagen']) {
      const target = {
        ...t,
        brand,
        version: 'Canonical technical label',
        aliases: ['Alpha Luxury Flex'],
      };
      expect(
        assessPriceModelYear({
          target,
          targets: [target],
          documents: [main, doc('Alpha Luxury MY2027 Preço R$ 225.000.', 'other')],
          primaryUrl: main.sourceUrl,
          primaryArtifactHash: main.artifactHash,
          amount: '225000.00',
          coverageComplete: true,
        }).status,
      ).toBe('VERIFIED');
    }
  });
  it('refuses a commercial alias shared by distinct MMVs', () =>
    expect(run([main], [t, { ...t, productId: '2', mmvId: 'other' }]).status).toBe(
      'INVALID_COMMERCIAL_EVIDENCE',
    ));
});
