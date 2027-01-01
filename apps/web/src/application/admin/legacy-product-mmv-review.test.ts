import { describe, expect, it } from 'vitest';
import {
  buildReviewProjection,
  isResolvedMmvCase,
  operationalMmvStatus,
  type LegacyDiscovery,
  type LegacyRun,
} from './agent-review-projection';

const run: LegacyRun = {
  id: 'run',
  agent_type: 'MMV_DISCOVERY',
  brand: 'VW',
  market: 'BR',
  status: 'COMPLETED',
  started_at: '2026-12-27T12:00:00Z',
};

function gap(id: string, productId: string, modelYear: number): LegacyDiscovery {
  return {
    id,
    run_id: run.id,
    finding_type: 'AMBIGUOUS_MMV',
    fingerprint: id,
    subject_key: `legacy-product:${productId}`,
    title: 'Existing product identity requires reconciliation',
    summary: 'Official evidence does not prove the legacy commercial trim.',
    confidence: null,
    subject: { brand: 'VW', model: 'ID.4', officialVersionLabel: 'Pro', productId, modelYear },
    proposal: null,
    payload: { reasonCode: 'LEGACY_PRODUCT_IDENTITY_GAP' },
    created_at: run.started_at!,
  };
}

describe('legacy product MMV review visibility', () => {
  it('projects LINK/CREATE and REJECT receipts only onto the exact obligation before counting', () => {
    const cases = buildReviewProjection(
      [gap('old', '1173', 2027), gap('other', '100', 2027)],
      new Map([[run.id, run]]),
      new Map(),
    ).cases;
    const target = cases.find((c) => c.finding.id === 'old')!;
    const other = cases.find((c) => c.finding.id === 'other')!;
    for (const status of ['APPROVED', 'REJECTED'] as const) {
      const receipts = [{ finding_id: 'old', scope_key: 'product:1173', status }];
      expect(operationalMmvStatus(target, receipts)).toBe(status);
      expect(operationalMmvStatus(other, receipts)).toBeUndefined();
      expect(operationalMmvStatus({ ...target, kind: 'SPEC_NEW' }, receipts)).toBeUndefined();
      expect(
        operationalMmvStatus(target, [{ ...receipts[0]!, scope_key: 'product:other' }]),
      ).toBeUndefined();
      expect(
        operationalMmvStatus(
          {
            ...target,
            selectedIdentity: { identityKey: 'sibling' },
            finding: { ...target.finding, subject: {} },
          },
          [{ finding_id: 'old', scope_key: 'identity:different', status }],
        ),
      ).toBeUndefined();
    }
  });
  it('keeps separate product gaps visible when a commercial trim is already known', () => {
    const known: LegacyDiscovery = {
      ...gap('known-version', '99', 2027),
      finding_type: 'NEW_MODEL',
      payload: { reasonCode: 'NEW_MODEL' },
      proposal: {
        action: 'STAGE_MMV_IDENTITIES',
        identities: [{ brand: 'VW', model: 'ID.4', officialVersionLabel: 'Pro' }],
      },
    };
    const gaps = buildReviewProjection(
      [known, gap('legacy-1', '100', 2026), gap('legacy-2', '101', 2027)],
      new Map([[run.id, run]]),
      new Map(),
    ).cases.filter((c) => c.finding.payload?.reasonCode === 'LEGACY_PRODUCT_IDENTITY_GAP');

    expect(gaps).toHaveLength(2);
    expect(new Set(gaps.map((c) => c.businessKey)).size).toBe(2);
    expect(gaps.every((c) => c.kind === 'MMV_AMBIGUOUS')).toBe(true);
    expect(
      isResolvedMmvCase(gaps[0]!, [
        {
          id: 'canonical',
          market: 'BR',
          brand: 'VW',
          model: 'ID.4',
          official_version_label: 'Pro',
          powertrain_label: null,
          propulsion: null,
          status: 'ACTIVE',
        },
      ]),
    ).toBe(false);
  });
});
