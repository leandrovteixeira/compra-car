import { describe, expect, it } from 'vitest';
import { catalogCompletion } from '../catalog-completion';

const input = {
  mmvId: 'mmv-1',
  modelYear: 2027,
  validSpecIds: [1, 1, 2, 99],
  pendingReviews: 0,
  updatedAt: null,
  source: 'canonical ledger',
};

describe('catalog completion', () => {
  it('reports registered values without inventing a denominator or essential gaps', () => {
    expect(catalogCompletion({ ...input, applicability: null })).toMatchObject({
      validSpecs: 3,
      coveragePercent: null,
      missingEssential: null,
      stage: 'APPLICABILITY_UNVERIFIED',
    });
  });

  it('counts only applicable values with a complete, evidenced scope', () => {
    const applicability = {
      specIds: [1, 2, 3, 4],
      essentialSpecIds: [1, 3, 3, 10],
      evidenceRef: 'approved applicability',
      completeInventory: true,
    };
    expect(catalogCompletion({ ...input, applicability })).toMatchObject({
      validSpecs: 3,
      applicableSpecsKnown: 4,
      coveragePercent: 50,
      missingEssential: [3],
      stage: 'ENRICHMENT_PENDING',
    });
    expect(
      catalogCompletion({
        ...input,
        pendingReviews: 1,
        applicability: { ...applicability, completeInventory: false },
      }),
    ).toMatchObject({ coveragePercent: null, stage: 'WAITING_REVIEW' });
  });
});
