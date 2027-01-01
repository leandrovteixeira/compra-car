import { describe, it, expect } from 'vitest';
import { type PlannerTarget, decidePlannerV2 } from '@compra-car/core/planner-v2';
import { reconcilePlannerManualState } from '../src/planner-v2-manual-state';
const id = '36f3881a-726c-4cca-b70e-b1c0fbc3be07';
const target = {
  entity: { kind: 'SOURCE_OPPORTUNITY', id, brand: 'GWM', market: 'BR' },
  goal: 'RESOLVE_IDENTITY',
  factsRevision: 'facts',
  evidenceRevision: 'UNMAPPED',
  identity: { mm: false, mmv: false, product: false, canonicalMy: false },
  coverage: {
    state: 'UNKNOWN',
    proofs: [],
    confirmed: 0,
    required: null,
    notApplicableBasis: null,
  },
  evidence: [],
  attempts: [],
  review: null,
  budget: 'UNKNOWN',
  budgetRetryAt: null,
  sourceAvailable: null,
  capabilities: [],
  policy: {
    version: 701,
    enabled: false,
    maximumAttempts: 3,
    schedule: 'CLOSED',
    nextWindowAt: null,
  },
} as PlannerTarget;
const input = {
  version: 'PLANNER_MANUAL_INTENTS_READ_V1',
  complete: true,
  workerReady: true,
  intents: [
    { id, brand: 'GWM', kind: 'FIPE', payloadDigest: 'a'.repeat(64), canonicalValid: true },
  ],
};
const context = {
  schedules: [
    {
      brand: 'GWM',
      agent: 'FIPE_DISCOVERY',
      is_open: true,
      policy_reason: 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK',
    },
  ],
};
describe('manual intent uses the shared ledger', () => {
  it('selects the canonical manual FIPE capability independently of MMV/MY research without proving coverage', () => {
    const t = reconcilePlannerManualState([target], input, context)[0]!;
    const d = decidePlannerV2(t, '2027-01-01T15:00:00Z');
    expect(d.state).toBe('READY');
    expect(d.capability).toBe('existing-fipe@MANUAL_INTENT_V1');
    expect(t.identity).toBe(target.identity);
    expect(d.satisfaction).toBeNull();
  });
  it('keeps changed canonical scope and missing executor blocked', () => {
    expect(
      decidePlannerV2(
        reconcilePlannerManualState(
          [target],
          { ...input, intents: [{ ...input.intents[0], canonicalValid: false }] },
          context,
        )[0]!,
        '2027-01-01T15:00:00Z',
      ).state,
    ).toBe('WAITING_EVIDENCE');
    expect(
      decidePlannerV2(
        reconcilePlannerManualState([target], { ...input, workerReady: false }, context)[0]!,
        '2027-01-01T15:00:00Z',
      ).state,
    ).toBe('WAITING_CAPABILITY');
  });
  it('rejects a forged cross-brand read or incomplete scope list', () => {
    expect(() =>
      reconcilePlannerManualState(
        [target],
        { ...input, intents: [{ ...input.intents[0], brand: 'KIA' }] },
        context,
      ),
    ).toThrow('M44_MANUAL_READ_INVALID');
    expect(() =>
      reconcilePlannerManualState([target], { ...input, complete: false }, context),
    ).toThrow('M44_MANUAL_READ_INVALID');
  });
});
