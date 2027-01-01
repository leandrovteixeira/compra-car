import { describe, expect, it, vi } from 'vitest';
import { decidePlannerV2, plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';
import { normalizePlannerV2M42A1 } from '../src/planner-v2-m42a1-compatibility';
vi.mock('../src/planner-v2-m41-compatibility', () => ({
  normalizePlannerV2M41: (input: unknown) => input,
}));
const target: PlannerTarget = {
  entity: { kind: 'MMV', id: 'canonical', brand: 'GWM', market: 'BR' },
  goal: 'MY',
  factsRevision: 'facts',
  evidenceRevision: 'UNMAPPED',
  identity: { mm: true, mmv: true, product: false, canonicalMy: false },
  coverage: {
    state: 'MISSING',
    proofs: [],
    confirmed: 0,
    required: null,
    notApplicableBasis: null,
  },
  evidence: [],
  sourceAvailable: true,
  attempts: [],
  review: null,
  policy: {
    version: 701,
    enabled: true,
    maximumAttempts: 4,
    schedule: 'OPEN',
    nextWindowAt: null,
  },
  budget: 'UNKNOWN',
  budgetRetryAt: null,
  capabilities: [
    {
      id: 'existing-my',
      version: 'V1',
      goal: 'MY',
      scopes: ['MMV'],
      available: true,
      requiresProduct: false,
      requiresCanonicalMy: false,
      financialClass: 'PREFLIGHT_REQUIRED',
    },
  ],
};
const at = '2026-12-31T23:00:00Z';
function input(proof?: Record<string, unknown>) {
  return {
    snapshot: { capturedAt: at, targets: [structuredClone(target)] },
    m42a1: {
      version: 'PLANNER_V2_M42A1_READ_V1',
      contracts: { 'existing-my@V1': {} },
      executionEvidence: proof
        ? [
            {
              goal_key: JSON.stringify([plannerEntityKey(target.entity), target.goal]),
              facts_revision: 'facts',
              evidence_revision: 'EXECUTION:bound',
              state: 'REQUEST_READY',
              proof,
            },
          ]
        : [],
    },
  };
}
const proof = {
  version: 'PLANNER_EVIDENCE_V1',
  semanticRevision: 'EXECUTION:bound',
  reference: 'official-request:hash',
  entityKey: plannerEntityKey(target.entity),
  validatedFactsRevision: 'facts',
  goals: ['MY'],
  purpose: 'INVESTIGATION_NOT_APPLICATION',
  applicationAuthorized: false,
  authority: 'OFFICIAL',
  verdict: 'VERIFIED',
  verifier: 'BOUNDED_OFFICIAL_INVESTIGATION_V1',
  snapshotDigest: 'a'.repeat(64),
  applicableModelYears: null,
  validFrom: '2026-12-31T22:00:00Z',
  validUntil: '2027-01-01T22:00:00Z',
};
describe('execution evidence read contract', () => {
  it('keeps missing, stale, cross-entity and forged application evidence non-ready', () => {
    for (const p of [
      undefined,
      { ...proof, validUntil: at },
      { ...proof, entityKey: 'other' },
      { ...proof, validatedFactsRevision: 'old' },
      { ...proof, applicationAuthorized: true },
    ]) {
      const t = normalizePlannerV2M42A1(input(p)).snapshot.targets[0]!;
      expect(
        decidePlannerV2(t, at).blockers.some(
          (b) => b.code === 'EXECUTION_SOURCE_EVIDENCE_REQUIRED',
        ),
      ).toBe(true);
    }
  });
  it('binds a bounded investigation without satisfaction or inferred MY', () => {
    const t = normalizePlannerV2M42A1(input(proof)).snapshot.targets[0]!;
    expect(decidePlannerV2(t, at).state).toBe('READY');
    expect(t.evidenceRevision).toBe('EXECUTION:bound');
    expect(t.coverage).toEqual(target.coverage);
    expect(t.identity.canonicalMy).toBe(false);
    expect(t.evidence[0]?.applicableModelYears).toBeNull();
  });
});
