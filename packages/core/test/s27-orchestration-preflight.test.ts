import { describe, it, expect } from 'vitest';
import {
  gateS27OrchestrationStage,
  mayApplyS27SpecValue,
  type S27OrchestrationPreflight,
} from '../src/agents/s27-orchestration-preflight';
const base: S27OrchestrationPreflight = {
  market: 'BR',
  brand: 'Ford',
  productId: 1236,
  activeJobs: [],
  enabledStages: [
    'WATCHER',
    'BRAND_CONNECTOR',
    'MMV_DISCOVERY',
    'FIPE_DISCOVERY',
    'PRODUCT_YEAR',
    'PRICE_INTELLIGENCE',
    'SPEC_INTELLIGENCE',
  ],
  watcherSourceVerified: true,
  brandSourceApproved: true,
  mmvCanonical: true,
  fipeStatus: 'UNAVAILABLE',
  hasCanonicalModelYear: false,
  modelYearApproved: true,
  priceSourceVerified: false,
  specSourcesVerified: true,
  specQuality: 'CORROBORATED',
  specCanonicalApproved: false,
  paidBudgets: {
    BRAND_CONNECTOR: { capUsd: 2, reservedUsd: 0, unknownReservationCount: 0 },
    MMV_DISCOVERY: { capUsd: 2, reservedUsd: 0, unknownReservationCount: 0 },
    PRODUCT_YEAR: { capUsd: 2, reservedUsd: 0, unknownReservationCount: 0 },
    PRICE_INTELLIGENCE: { capUsd: 2, reservedUsd: 0, unknownReservationCount: 0 },
    SPEC_INTELLIGENCE: { capUsd: 2, reservedUsd: 0.110769, unknownReservationCount: 0 },
  },
};
describe('S27 supervised orchestration preflight', () => {
  it('admits source-verified supervised spec work only with measured budget', () => {
    expect(gateS27OrchestrationStage(base, 'SPEC_INTELLIGENCE')).toMatchObject({
      outcome: 'ELIGIBLE',
      reason: 'SUPERVISED_DISPATCH_ONLY',
    });
  });
  it('rejects unknown Ford Connector and MMV reservations rather than resetting budgets', () => {
    for (const stage of ['BRAND_CONNECTOR', 'MMV_DISCOVERY'] as const) {
      const actual = {
        ...base,
        paidBudgets: {
          ...base.paidBudgets,
          [stage]: { capUsd: 2, reservedUsd: 2, unknownReservationCount: 1 },
        },
      };
      expect(gateS27OrchestrationStage(actual, stage)).toMatchObject({
        outcome: 'BLOCKED',
        reason: 'UNRECONCILED_RESERVATIONS',
      });
    }
  });
  it('keeps MY independent of FIPE and prevents repeated research for the same canonical MY', () => {
    for (const state of ['NOT_CHECKED', 'PENDING', 'CONFIRMED', 'UNAVAILABLE'] as const) {
      expect(
        gateS27OrchestrationStage({ ...base, fipeStatus: state }, 'PRODUCT_YEAR').outcome,
      ).toBe('ELIGIBLE');
    }
    expect(
      gateS27OrchestrationStage({ ...base, hasCanonicalModelYear: true }, 'PRODUCT_YEAR').reason,
    ).toBe('MY_ALREADY_CANONICAL');
  });
  it.each(['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN'])(
    'keeps independent research under financial guards for %s',
    (brand) => {
      for (const fipeStatus of ['NOT_CHECKED', 'PENDING', 'CONFIRMED', 'UNAVAILABLE'] as const) {
        expect(
          gateS27OrchestrationStage({ ...base, brand, fipeStatus }, 'PRODUCT_YEAR')
            .requiresPaidReservation,
        ).toBe(true);
        expect(
          gateS27OrchestrationStage(
            {
              ...base,
              brand,
              fipeStatus,
              paidBudgets: {
                PRODUCT_YEAR: { capUsd: 0.1, reservedUsd: 0, unknownReservationCount: 1 },
              },
            },
            'PRODUCT_YEAR',
          ).reason,
        ).toBe('UNRECONCILED_RESERVATIONS');
      }
    },
  );
  it('requires upstream canonical identity and gates source ambiguity', () => {
    expect(
      gateS27OrchestrationStage({ ...base, modelYearApproved: false }, 'SPEC_INTELLIGENCE').reason,
    ).toBe('UPSTREAM_APPROVAL_REQUIRED');
    expect(
      gateS27OrchestrationStage({ ...base, specQuality: 'AMBIGUOUS' }, 'SPEC_INTELLIGENCE').reason,
    ).toBe('SPEC_SOURCE_AMBIGUOUS');
    expect(
      gateS27OrchestrationStage({ ...base, specSourcesVerified: false }, 'SPEC_INTELLIGENCE')
        .reason,
    ).toBe('SPEC_SOURCE_NOT_VERIFIED');
  });
  it('blocks duplicates and disabled stages', () => {
    expect(
      gateS27OrchestrationStage({ ...base, activeJobs: ['SPEC_INTELLIGENCE'] }, 'SPEC_INTELLIGENCE')
        .reason,
    ).toBe('DUPLICATE_ACTIVE_JOB');
    expect(
      gateS27OrchestrationStage({ ...base, enabledStages: [] }, 'SPEC_INTELLIGENCE').reason,
    ).toBe('STAGE_DISABLED');
  });
  it('never treats accepted source evidence as an approval to write', () => {
    expect(
      mayApplyS27SpecValue({
        sourceQuality: 'CORROBORATED',
        canonicalReviewStatus: 'WAITING',
        hasAtomicDecisionReceipt: false,
      }),
    ).toBe(false);
    expect(
      mayApplyS27SpecValue({
        sourceQuality: 'AMBIGUOUS',
        canonicalReviewStatus: 'APPROVED',
        hasAtomicDecisionReceipt: true,
      }),
    ).toBe(false);
    expect(
      mayApplyS27SpecValue({
        sourceQuality: 'CORROBORATED',
        canonicalReviewStatus: 'APPROVED',
        hasAtomicDecisionReceipt: true,
      }),
    ).toBe(true);
  });
});
