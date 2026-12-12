import { describe, expect, it } from 'vitest';
import {
  reuseModelYearEvidence,
  type ModelYearReuseSource,
} from '../src/agents/model-year-evidence-reuse';
import type { CanonicalMmv } from '../src/agents/mmv-apply-contract';

const mmv: CanonicalMmv = {
  id: '1c1ab753-6d5e-4268-b34b-2370fa760629',
  market: 'BR',
  identityKey: 'jeep-compass',
  brand: 'Jeep',
  model: 'Compass',
  officialVersionLabel: 'BLACKHAWK HURRICANE FLEX 2027',
  bodyStyle: null,
  powertrainLabel: null,
  propulsion: null,
  engineDisplacement: null,
  status: 'ACTIVE',
  visibility: 'PRIVATE',
  sourceFindingId: 'source',
  lastConfirmedFindingId: 'source',
  createdBy: null,
  createdAt: '2026-12-01T00:00:00Z',
  updatedAt: '2026-12-01T00:00:00Z',
};
const source: ModelYearReuseSource = {
  findingId: 'source',
  runId: 'parent',
  candidate: {
    brand: 'Jeep',
    model: 'Compass',
    officialVersionLabel: mmv.officialVersionLabel,
    modelYear: 2027,
  },
  evidence: [
    {
      url: 'https://www.jeep.com.br/compass/monte.html',
      title: 'Compass',
      excerpt: 'COMPASS BLACKHAWK HURRICANE FLEX 2027',
      evidenceType: 'CONFIGURATOR',
    },
  ],
};
function run(sources = [source], target = mmv) {
  return reuseModelYearEvidence({
    mmv: target,
    sources,
    knownYears: [],
    runId: '7a72b7a7-2a72-4a72-8a72-7a727a727a72',
    now: '2026-12-12T18:00:00Z',
    evidenceVersion: 'hash',
  });
}
describe('MY evidence reuse', () => {
  it('deduplicates shared evidence across resolved variants before persistence', () => {
    const missingYear = { ...source, candidate: { ...source.candidate, modelYear: null } };
    expect(run([missingYear, missingYear]).findings[0]?.evidence).toHaveLength(1);
  });
  it('proposes MY with canonical identity and provenance, always for human review', () => {
    const bundle = run();
    expect(bundle.findings[0]?.finding).toMatchObject({
      findingType: 'NEW_PRODUCT_YEAR',
      requiresReview: true,
      proposal: { mmvId: mmv.id, modelYear: 2027, productionYear: null },
    });
    expect(bundle.findings[0]?.evidence).toHaveLength(1);
    expect(bundle.run.summary).toMatchObject({
      aiCalls: 0,
      estimatedCostUsd: 0,
      resolvedModelYears: [2027],
    });
    expect(bundle.run.input.sourceFindingIds).toEqual(['source']);
  });
  it('does not infer MY from the canonical version or source excerpt alone', () => {
    const bundle = run([{ ...source, candidate: { ...source.candidate, modelYear: null } }]);
    expect(bundle.findings[0]?.finding).toMatchObject({
      findingType: 'PRODUCT_YEAR_UNCERTAIN',
      requiresReview: true,
      proposal: null,
      subject: { mmvId: mmv.id, modelYear: null },
    });
    expect(bundle.findings[0]?.evidence).toHaveLength(1);
  });
  it('rejects mismatched brand, model, trim and uncorroborated year', () => {
    for (const change of [
      { brand: 'Ford' },
      { model: 'Renegade' },
      { officialVersionLabel: 'SPORT FLEX 2027' },
      { modelYear: 2026 },
    ]) {
      expect(
        run([{ ...source, candidate: { ...source.candidate, ...change } }]).findings[0]?.finding
          .findingType,
      ).toBe('PRODUCT_YEAR_UNCERTAIN');
    }
  });
  it('requires source evidence instead of trusting a structured year alone', () => {
    expect(run([{ ...source, evidence: [] }]).findings[0]?.finding.findingType).toBe(
      'PRODUCT_YEAR_UNCERTAIN',
    );
  });
  it('rejects inactive canonical identities', () => {
    expect(() => run([source], { ...mmv, status: 'INACTIVE' })).toThrow(
      'MODEL_YEAR_CANONICAL_MMV_REQUIRED',
    );
  });
});
