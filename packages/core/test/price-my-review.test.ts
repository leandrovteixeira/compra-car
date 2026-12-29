import { describe, it, expect } from 'vitest';
import { resolvePriceReview } from '../src/agent-platform/reconciliation-review';
const p = {
  productId: 1165,
  mmvId: 'm',
  brand: 'GWM',
  model: 'Haval H6',
  version: 'HEV2',
  modelYear: 2027,
  active: true,
  mmvVerified: true,
  yearVerified: false,
};
const f = {
  id: 'f',
  subject: { productId: '1165', mmvId: 'm', modelYear: null },
  proposal: { amount: '225000.00', currencyCode: 'BRL', priceType: 'msrp' },
  payload: null,
};
const pending = {
  sourceUrl: 'https://official.example/price',
  evidenceAt: '2026-12-29T12:00:00Z',
  observedAmount: '225000.00',
  verified: false,
  validNow: false,
  bonus: null,
  period: {
    startsOn: null,
    endsOn: null,
    priceType: 'msrp',
    applicability: {
      status: 'NEEDS_CONFIRMATION',
      revision: 1,
      inputHash: 'h',
      canConfirm: true,
      choices: [{ productId: '1165', modelYear: 2027 }],
    },
  },
};
describe('price MY review availability', () => {
  it('keeps rejection available while applicability is pending', () =>
    expect(resolvePriceReview(f, p, null, pending)).toMatchObject({
      canDecide: false,
      canReject: true,
      applicability: { canConfirm: true },
    }));
  it('does not infer MY from a canonical active product', () =>
    expect(resolvePriceReview(f, { ...p, yearVerified: true }, null, pending).canDecide).toBe(
      false,
    ));
  it('accepts an independently verified price-specific MY proof', () =>
    expect(
      resolvePriceReview({ ...f, subject: { ...f.subject, modelYear: 2027 } }, p, null, {
        ...pending,
        verified: true,
        validNow: true,
        period: { ...pending.period, myApplicabilityVerified: true },
      }),
    ).toMatchObject({ canDecide: true, canReject: true }));
  it('does not accept proof for another product MY or an expired/altered price', () => {
    const proof = {
      ...pending,
      verified: true,
      validNow: true,
      period: { ...pending.period, myApplicabilityVerified: true },
    };
    expect(resolvePriceReview(f, p, null, proof).canDecide).toBe(false);
    const ready = { ...f, subject: { ...f.subject, modelYear: 2027 } };
    expect(resolvePriceReview(ready, p, null, { ...proof, validNow: false })).toMatchObject({
      canDecide: false,
      canReject: true,
    });
    expect(
      resolvePriceReview(ready, p, null, { ...proof, observedAmount: '224000.00' }).canDecide,
    ).toBe(false);
  });
});
