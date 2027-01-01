import { describe, it, expect } from 'vitest';
import { decidePlannerV2, type PlannerTarget } from '@compra-car/core/planner-v2';
import { reconcilePlannerWatcherState } from '../src/planner-v2-watcher-state';
const id = '75ef0851-71b5-4c12-a198-f1bc019a564f';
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
const scope = {
  id,
  brand: 'GWM',
  revisionId: 'ca0cf251-4450-4528-9a57-c0f0501f57e6',
  sourceFingerprint: 'watcher-evidence/1:sha256:' + 'a'.repeat(64),
  requestHash: 'b'.repeat(64),
  maximumUsd: 0.003,
};
const read = {
  version: 'WATCHER_LEDGER_SOURCE_V1',
  complete: true,
  enabled: true,
  workerReady: true,
  schedule: { allowed: true },
  scopes: [scope],
};
describe('Watcher shares the existing ledger without inventing manufacturer evidence', () => {
  it('owns a bounded secondary investigation with no product or MY', () => {
    const t = reconcilePlannerWatcherState([target], read)[0]!;
    const d = decidePlannerV2(t, '2027-01-01T15:00:00Z');
    expect(d.state).toBe('READY');
    expect(d.capability).toBe('existing-watcher@WATCHER_FLIGHT_V1');
    expect(t.evidence[0]).toMatchObject({
      authority: 'SECONDARY',
      verifier: 'WATCHER_ARTICLE_FINGERPRINT_V1',
    });
    expect(d.satisfaction).toBeNull();
    expect(t.identity).toBe(target.identity);
  });
  it('preserves the schedule, disabled policy and old execution fences', () => {
    for (const change of [
      { enabled: false },
      { workerReady: false },
      { schedule: { allowed: false } },
    ])
      expect(
        decidePlannerV2(
          reconcilePlannerWatcherState([target], { ...read, ...change })[0]!,
          '2027-01-01T15:00:00Z',
        ).state,
      ).not.toBe('READY');
    expect(
      decidePlannerV2(
        reconcilePlannerWatcherState([target], {
          ...read,
          scopes: [{ ...scope, previousJobId: 'prior' }],
        })[0]!,
        '2027-01-01T15:00:00Z',
      ).state,
    ).toBe('RECONCILIATION_REQUIRED');
  });
  it('does not turn an empty backlog into covered identity or admit malformed receipts', () => {
    const t = reconcilePlannerWatcherState([target], {
      ...read,
      scopes: [{ ...scope, revisionId: null }],
    })[0]!;
    expect(decidePlannerV2(t, '2027-01-01T15:00:00Z').state).toBe('WAITING_EVIDENCE');
    expect(() =>
      reconcilePlannerWatcherState([target], { ...read, scopes: [{ ...scope, maximumUsd: 1 }] }),
    ).toThrow('M44_WATCHER_READ_INVALID');
  });
});
