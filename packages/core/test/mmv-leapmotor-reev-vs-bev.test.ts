import { describe, it, expect } from 'vitest';
import { ProductCandidateMatcher } from '../src/agents/product-candidate-matcher';
import type { OfficialProductCandidate } from '../src/agents/new-product-check-types';
const scope = { country: 'BR' as const, brand: 'Leapmotor' };
const catalog = [
  {
    id: '1216',
    brand: 'Leapmotor',
    model: 'B10',
    version: 'EV',
    modelYear: 2027,
    isActive: true,
    isPublic: true,
  },
];
const candidate: OfficialProductCandidate = {
  brand: 'Leapmotor',
  model: 'B10',
  bodyStyle: 'SUV',
  taxonomy: 'VARIANT',
  officialVersionLabel: 'Ultra-Híbrido',
  trim: null,
  powertrainLabel: 'REEV',
  engineDisplacement: null,
  engineLabel: null,
  propulsion: null,
  transmission: null,
  drivetrain: null,
  modelYear: null,
  confidence: 0.99,
  evidence: [
    {
      url: 'https://www.media.stellantis.com/br-pt/leapmotor',
      title: 'B10 Ultra-Híbrido REEV',
      excerpt: 'B10 com tecnologia REEV',
      sourceKind: 'MANUFACTURER',
      evidenceType: 'PRESS_RELEASE',
    },
  ],
  extractionWarnings: [],
};
describe('Leapmotor B10 REEV distinct from BEV', () => {
  it('classifies explicit OEM REEV as a new version, never a BEV alias', () => {
    const decision = new ProductCandidateMatcher().match(scope, candidate, catalog);
    expect('finding' in decision).toBe(true);
    if ('finding' in decision) {
      expect(decision.finding.type).toBe('NEW_VERSION');
      expect(decision.finding.reasonCode).toBe('NEW_COMMERCIAL_VARIANT');
      expect(decision.finding.matchedProductIds).toEqual([]);
    }
  });
  it('does not infer REEV from vague Ultra-Híbrido marketing text alone', () => {
    const decision = new ProductCandidateMatcher().match(
      scope,
      {
        ...candidate,
        powertrainLabel: null,
      },
      catalog,
    );
    expect('finding' in decision).toBe(true);
    if ('finding' in decision) expect(decision.finding.type).toBe('AMBIGUOUS');
  });
  it('keeps BEV matching its own previous BEV identity', () => {
    const decision = new ProductCandidateMatcher().match(
      scope,
      {
        ...candidate,
        officialVersionLabel: 'EV',
        powertrainLabel: null,
        propulsion: 'BEV',
      },
      catalog,
    );
    expect('matched' in decision).toBe(true);
  });
});
