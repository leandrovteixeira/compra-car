import { describe, expect, it } from 'vitest';
import { buildCommercialPriceProof } from '../src/agents/commercial-price-proof';
const a = {
  productId: '1',
  mmvId: 'm',
  brand: 'North',
  model: 'Alpha',
  version: 'BEV58',
  modelYear: 2027,
};
const b = { ...a, productId: '2', version: 'BEV45' };
const proof = (body: string, amount = '169990.00') =>
  buildCommercialPriceProof({
    body,
    amount,
    target: a,
    targets: [a, b],
    sourceUrl: 'https://north.example/conditions',
    capturedAt: '2026-12-29T12:00:00Z',
  });
describe('commercial review segment contract', () => {
  it('rejects contradictory prices split across separate HTML cards', () => {
    expect(
      proof(
        '<div>Alpha BEV58 MY2027 Preço R$ 169.990 entre 01/12/2026 e 31/12/2026.</div><div>Alpha BEV58 MY2027 Preço R$ 179.990 entre 01/12/2026 e 31/12/2026.</div>',
      ),
    ).toBeNull();
  });
  it('keeps sibling prices and periods out of the selected trim', () => {
    const p = proof(
      'Alpha BEV45 26/27 Preço R$ 149.990 entre 01/01/2026 e 31/01/2026, varejo. Alpha BEV58 26/27 Preço R$ 169.990 entre 01/12/2026 e 31/12/2026, reserva de R$ 9.000 via Pix. Alpha BEV45 26/27 Oferta R$ 139.990 entre 01/02/2026 e 28/02/2026.',
    );
    expect(p).toMatchObject({
      amount: '169990.00',
      modelYear: 2027,
      startsOn: '2026-12-01',
      endsOn: '2026-12-31',
    });
    expect(p?.commercialTerms).toContain('via Pix');
    expect(p?.commercialTerms).not.toMatch(/BEV45|149\.990|139\.990|01\/01/);
  });
  it('rejects a year borrowed from a sibling trim or URL', () => {
    expect(proof('Alpha BEV45 MY2027 Preço R$ 149.990. Alpha BEV58 Preço R$ 169.990.')).toBeNull();
  });
  it('rejects FIPE, deposits and contradictory vehicle prices', () => {
    expect(proof('Alpha BEV58 MY2027 Tabela FIPE R$ 169.990.')).toBeNull();
    expect(proof('Alpha BEV58 MY2027 Reserva de R$ 169.990.')).toBeNull();
    expect(proof('Alpha BEV58 MY2027 Preço R$ 169.990. Preço R$ 179.990.')).toBeNull();
  });
  it('preserves an expired promotion as verified history for rejection, never invents a current date', () => {
    expect(
      proof('Alpha BEV58 MY2027 Oferta R$ 169.990 entre 01/01/2026 e 31/01/2026.'),
    ).toMatchObject({ endsOn: '2026-01-31' });
  });
});
