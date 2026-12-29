import { describe, expect, it } from 'vitest';
import {
  extractCommercialEvidence,
  reconcileCommercialEvidence,
  embeddedCommercialJson,
  reconcileCommercialPage,
} from '../src/agents/commercial-source-intelligence';
const capturedAt = '2026-12-29T12:00:00Z';
const extract = (body: string) =>
  extractCommercialEvidence({ body, sourceUrl: 'https://official.example/offers', capturedAt });
describe('commercial extraction is independent from canonical matching', () => {
  it('does not turn a bonus or deposit into MSRP when a vehicle price precedes it in the same paragraph', () => {
    const prices = extract(
      '<h1>North Auto Alpha Luxury</h1><p>Preço único R$ 123.450, incluindo bônus de R$ 25.000 e reserva de R$ 30.000.</p>',
    );
    expect(prices.map((p) => p.kind)).toEqual(['MSRP', 'BONUS', 'DEPOSIT']);
  });
  it('records contradictory prices for the same trim and validity without silently choosing one', () => {
    const evidence = extract(
      '<h1>Example Alpha Luxury MY2027</h1><p>Preço único R$ 123.450</p><p>Preço único R$ 125.450</p>',
    );
    const matches = reconcileCommercialPage(evidence, [
      {
        productId: '1',
        mmvId: '1',
        brand: 'Example',
        model: 'Alpha',
        version: 'Luxury',
        modelYear: 2027,
      },
    ]);
    expect(
      matches.every(
        (m) =>
          m.reason === 'CONTRADICTORY_OFFICIAL_AMOUNTS' &&
          m.evidence.conflicts.includes('CONTRADICTORY_OFFICIAL_AMOUNTS') &&
          !m.publicationEligible,
      ),
    ).toBe(true);
  });
  it('reads the complete HTML, including commercial sections after an unrelated first main', () => {
    const prices = extract(
      '<main>Audio</main><main><h1>Example Alpha Luxury</h1><p>Preço único: R$ 123.450</p></main>',
    );
    expect(prices.some((p) => p.amount === '123450.00' && p.kind === 'MSRP')).toBe(true);
  });
  it('preserves a manufacturer promotional offer and its restrictions', () => {
    const [p] = extract(
      '<p>Example Alpha Luxury MY2027 Oferta de lançamento R$ 123.450,00 entre 01/12/2026 e 31/12/2026, pessoa física, estoque de 3 unidades.</p>',
    );
    expect(p).toMatchObject({
      amount: '123450.00',
      kind: 'PROMOTIONAL',
      modelYear: 2027,
      validFrom: '2026-12-01',
      validTo: '2026-12-31',
    });
    expect(p!.conditions).toContain('estoque de 3 unidades');
  });
  it.each([
    ['Parcela mensal de R$ 1.999,00', 'INSTALLMENT'],
    ['Bônus de R$ 20.000', 'BONUS'],
    ['Tabela FIPE R$ 120.000', 'FIPE'],
    ['Reserva de R$ 9.000', 'DEPOSIT'],
    ['Acessório R$ 25.000', 'ACCESSORY'],
    ['A partir de R$ 100.000', 'STARTING_AT'],
    ['Assinatura R$ 4.999', 'SUBSCRIPTION'],
  ])('keeps %s out of MSRP', (text, kind) =>
    expect(extract('<p>' + text + '</p>')[0]!.kind).toBe(kind),
  );
  it('reads schema.org offers and embedded state without executing JavaScript', () => {
    const html =
      '<script type="application/ld+json">{"@type":"Car","name":"Example Beta Sport","vehicleModelDate":"2027","offers":{"price":234567,"priceCurrency":"BRL"}}</script>';
    expect(
      extract(html).some(
        (p) => p.method === 'JSON_LD' && p.amount === '234567.00' && p.modelYear === 2027,
      ),
    ).toBe(true);
    const state =
      '<script>window.DATA={"name":"Example Gamma Premium","price":345678,"currency":"BRL"};throw Error("never run")</script>';
    expect(embeddedCommercialJson(state)).toHaveLength(1);
    expect(
      extract(state).some((p) => p.method === 'EMBEDDED_JSON' && p.amount === '345678.00'),
    ).toBe(true);
  });
  it('does not invent MY from a date, URL or a single canonical year', () => {
    const [p] = extract('<p>Alpha Luxury Preço único R$ 123.450 válido até 31/12/2026.</p>');
    expect(p!.modelYear).toBeNull();
    const match = reconcileCommercialEvidence(p!, [
      {
        productId: '1',
        mmvId: 'mmv',
        brand: 'Example',
        model: 'Alpha',
        version: 'Luxury',
        modelYear: 2027,
      },
    ]);
    expect(match).toMatchObject({
      status: 'PRICE_CANDIDATE',
      reason: 'MODEL_YEAR_NOT_EXPLICIT',
      publicationEligible: false,
    });
  });
  it('keeps one MMV identity across multiple MY candidates without publication', () => {
    const [p] = extract('<p>Alpha Luxury Preço único R$ 123.450</p>');
    const targets = [2026, 2027].map((y) => ({
      productId: String(y),
      mmvId: 'same-mmv',
      brand: 'Example',
      model: 'Alpha',
      version: 'Luxury',
      modelYear: y,
    }));
    expect(reconcileCommercialEvidence(p!, targets)).toMatchObject({
      candidateProductIds: ['2026', '2027'],
      mmvIds: ['same-mmv'],
      reason: 'MULTIPLE_MODEL_YEARS_REQUIRE_EVIDENCE',
      publicationEligible: false,
    });
  });
  it('does not mix two commercial trims or contradictory amounts', () => {
    const prices = extract(
      '<p>Alpha Luxury e Alpha Sport Preço único R$ 123.450 e oferta R$ 120.000</p>',
    );
    expect(new Set(prices.map((p) => p.amount)).size).toBe(2);
    const targets = ['Luxury', 'Sport'].map((v, i) => ({
      productId: String(i),
      mmvId: v,
      brand: 'Example',
      model: 'Alpha',
      version: v,
      modelYear: 2027,
    }));
    expect(reconcileCommercialEvidence(prices[0]!, targets).status).toBe('AMBIGUOUS_IDENTITY');
  });
  it('never substitutes a catalog trim for a newly advertised neighboring trim', () => {
    const [p] = extract(
      '<h1>Condições comerciais</h1><p>Alpha BEV58 já disponível. O Alpha BEV45 26/27 será comercializado pelo preço de R$ 123.450,00, válido até 31/12/2026.</p>',
    );
    const r = reconcileCommercialEvidence(p!, [
      {
        productId: '58',
        mmvId: '58',
        brand: 'Example',
        model: 'Alpha',
        version: 'BEV58',
        modelYear: 2027,
      },
    ]);
    expect(p!.versionHint).toBe('BEV45');
    expect(r.status).toBe('AMBIGUOUS_IDENTITY');
  });
  it('keeps stable fingerprints across capture timestamps, and changes them for new content', () => {
    const a = extract('<p>Alpha Luxury Preço único R$ 123.450</p>')[0]!;
    const b = extractCommercialEvidence({
      body: '<p>Alpha Luxury Preço único R$ 123.450</p>',
      sourceUrl: a.sourceUrl,
      capturedAt: '2027-01-01T00:00:00Z',
    })[0]!;
    expect(b.fingerprint).toBe(a.fingerprint);
    expect(extract('<p>Alpha Luxury Preço único R$ 125.450</p>')[0]!.fingerprint).not.toBe(
      a.fingerprint,
    );
  });
});
