import { describe, it, expect } from 'vitest';
import {
  resolvePriceReview,
  officialReviewPdfUrl,
  type ReviewProductIdentity,
  type SourceValidityReviewContext,
} from '@compra-car/core/agent-platform';
import {
  enrichPriceReviewFindings,
  formatPriceReviewAmount,
  sourceValidityInboxRow,
} from './reconciliation-review-projection';
import { buildReviewProjection, type LegacyDiscovery } from './agent-review-projection';
const product: ReviewProductIdentity = {
  productId: 1240,
  mmvId: '1c1ab753-6d5e-4268-b34b-2370fa760629',
  brand: 'Jeep',
  model: 'Compass',
  version: 'BLACKHAWK HURRICANE FLEX 2027',
  modelYear: 2027,
  active: true,
  mmvVerified: true,
  yearVerified: true,
};
const finding = (id = 1240, mmv = product.mmvId, amount = '278990.00'): LegacyDiscovery => ({
  id: 'finding-' + id,
  run_id: 'run',
  finding_type: 'NEW_PRICE',
  fingerprint: 'frozen',
  subject_key: String(id),
  title: 'Official price',
  summary: null,
  confidence: 0.995,
  subject: { productId: String(id), mmvIdentity: mmv, modelYear: 2027 },
  proposal: { amount, currencyCode: 'BRL', startsOn: null },
  payload: { observedAmount: amount, ambiguityReasons: [] },
  created_at: '2026-12-12T21:16:00Z',
});
describe('existing Reviews price/source projections', () => {
  const evidence = {
    sourceUrl: 'https://www.kia.com.br/niro',
    evidenceAt: '2026-12-22T14:00:56Z',
    observedAmount: '194990.00',
    period: { startsOn: '2026-12-04', endsOn: '2027-01-04', priceType: 'msrp' },
    verified: true,
    validNow: true,
    bonus: '20.000,00',
  };
  const numeric = {
    ...finding(),
    confidence: null,
    payload: { observedAmount: 194990 },
    proposal: { amount: 194990, currencyCode: 'BRL', priceType: 'msrp' },
  };
  it('separates the first observation from an unspecified manufacturer start', () => {
    const period = {
      startsOn: null,
      effectiveStartsOn: '2026-12-23',
      endsOn: '2026-12-31',
      commercialTerms: 'Até esgotar o lote',
      priceType: 'msrp',
    };
    const proof = { ...evidence, period, bonus: null };
    expect(resolvePriceReview(numeric, product, null, proof)).toMatchObject({
      ...period,
      canDecide: true,
    });
    expect(resolvePriceReview(numeric, product, null, { ...proof, verified: false }).canDecide)
      .toBe(false);
  });
  it('normalizes numeric MSRP independently of confidence or bonus', () => {
    const context = resolvePriceReview(numeric, product, null, evidence);
    expect(context).toMatchObject({
      amount: '194990.00',
      observedAmount: '194990.00',
      canDecide: true,
      canReject: true,
      bonus: '20.000,00',
      ...evidence.period,
    });
    expect(formatPriceReviewAmount(context)).toContain('194.990,00');
  });
  it('projects fresh corroboration onto the original open finding without mutating it', () => {
    const f = finding(1240, product.mmvId, '219990.00');
    const context = resolvePriceReview(f, product, null, { ...evidence, observedAmount: 219990 });
    expect(context).toMatchObject({
      amount: '219990.00',
      canDecide: true,
      evidenceAt: evidence.evidenceAt,
      sourceUrl: evidence.sourceUrl,
      ...evidence.period,
    });
    expect(f.proposal).toMatchObject({ startsOn: null });
    expect(enrichPriceReviewFindings([f], new Map([[f.id, context]]))).toHaveLength(1);
  });
  it.each([null, undefined, 0, -5, 1.234, Infinity, NaN, {}, 'R$ 194.990,00'])(
    'keeps invalid proposal %s blocked even with an observation',
    (amount) => {
      const context = resolvePriceReview(
        { ...numeric, proposal: { ...numeric.proposal, amount } },
        product,
        null,
        evidence,
      );
      expect(context.canDecide).toBe(false);
      expect(context.amount).toBeNull();
    },
  );
  it('rejects conflicting amounts, unverified sources and expired publication', () => {
    for (const patch of [{ observedAmount: 20000 }, { sourceUrl: null }, { verified: false }]) {
      expect(resolvePriceReview(numeric, product, null, { ...evidence, ...patch }).canDecide).toBe(
        false,
      );
    }
    expect(
      resolvePriceReview(numeric, product, null, { ...evidence, validNow: false }),
    ).toMatchObject({ canReject: true, canDecide: false, amount: '194990.00' });
  });
  it('preserves unrelated finding objects and their evidence fingerprints', () => {
    const rows = ['NEW_MODEL', 'UNMATCHED_SPEC', 'NEW_PRODUCT_YEAR', 'NEW_BRAND_CONNECTOR'].map(
      (finding_type, i) => ({ ...finding(), id: 'unrelated-' + i, finding_type }),
    );
    const projected = enrichPriceReviewFindings(rows, new Map());
    for (let i = 0; i < rows.length; i++) expect(projected[i]).toBe(rows[i]);
  });
  it.each([
    [1240, product.mmvId, product.version, '278990.00', '278.990,00'],
    [1241, 'b2a5d794-0095-4248-bdab-5bc532ccb3ed', 'SERIE S MHEV 2027', '233990.00', '233.990,00'],
  ] as const)(
    'resolves canonical identity and amount for %s',
    (id, mmv, version, amount, display) => {
      const f = finding(id, mmv, amount);
      const original = structuredClone(f);
      const context = resolvePriceReview(f, { ...product, productId: id, mmvId: mmv, version });
      const enriched = enrichPriceReviewFindings([f], new Map([[f.id, context]]));
      const projected = buildReviewProjection(
        enriched,
        new Map([
          [
            'run',
            {
              id: 'run',
              agent_type: 'PRICE_INTELLIGENCE',
              brand: 'Jeep',
              status: 'COMPLETED',
              started_at: f.created_at,
              market: 'BR',
            },
          ],
        ]),
        new Map(),
      ).cases[0]!;
      expect([projected.brand, projected.model, projected.version]).toEqual([
        'Jeep',
        'Compass',
        version,
      ]);
      expect(formatPriceReviewAmount(context)).toContain(display);
      expect(context.canDecide).toBe(true);
      expect(f).toEqual(original);
      expect(enriched[0]?.fingerprint).toBe('frozen');
    },
  );
  it('blocks mismatched or missing product/MMV/MY, amount, currency and ambiguity', () => {
    for (const identity of [
      undefined,
      { ...product, active: false },
      { ...product, productId: 1241 },
      { ...product, mmvId: 'other' },
      { ...product, modelYear: 2026 },
      { ...product, yearVerified: false },
      { ...product, mmvVerified: false },
    ])
      expect(resolvePriceReview(finding(), identity).canDecide).toBe(false);
    for (const f of [
      { ...finding(), subject: { productId: '1240', modelYear: 2027 } },
      { ...finding(), proposal: { amount: '-1', currencyCode: 'BRL' } },
      { ...finding(), proposal: { amount: '278990.00', currencyCode: 'USD' } },
      { ...finding(), payload: { observedAmount: '1.00' } },
      { ...finding(), payload: { ambiguityReasons: ['uncertain'] } },
    ])
      expect(resolvePriceReview(f, product).canDecide).toBe(false);
  });
  it('places source cases in the same queue without pretending they are findings', () => {
    const source = {
      id: 'source',
      caseId: 'actual-case',
      runId: 'capture',
      brand: 'Jeep',
      model: 'Compass',
      version: product.version,
      modelYear: 2027,
      status: 'WAITING',
      fingerprint: 'sha',
      revision: 1,
      document: {
        id: 'doc',
        name: 'blackhawk-hurricane-flex-my27.pdf',
        url: 'https://www.jeep.com.br/blackhawk.pdf',
        hash: 'sha',
      },
      observedAt: '2026-12-12T22:00:00Z',
    } as SourceValidityReviewContext;
    const row = sourceValidityInboxRow(source);
    expect(row.caseKind).toBe('SPEC_SOURCE_VALIDITY');
    expect(row.caseId).toBe('actual-case');
    expect(row.sourceValidity).toBe(source);
    expect(row.primaryEvidenceUrl).toBe(source.document.url);
    expect(row.specDisplayValue).toBe('MY 2027');
  });
  it('only exposes official HTTPS PDF links for the corresponding brand', () => {
    expect(officialReviewPdfUrl('https://www.jeep.com.br/blackhawk.pdf', 'Jeep')).toBe(
      'https://www.jeep.com.br/blackhawk.pdf',
    );
    for (const url of [
      'https://www.ford.com.br/source.pdf',
      'http://www.jeep.com.br/a.pdf',
      'javascript:alert(1)',
      'https://www.jeep.com.br/',
      'https://user:secret@www.jeep.com.br/a.pdf',
    ])
      expect(officialReviewPdfUrl(url, 'Jeep')).toBeNull();
  });
});
