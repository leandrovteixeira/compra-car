import { describe, expect, it } from 'vitest';
import { plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';
import { reconcilePlannerAdmissionState } from '../src/planner-v2-execution-state';

const target = {
  entity: { kind: 'MMV', id: 'canonical', brand: 'GWM', market: 'BR' },
  goal: 'PRICE_RESEARCH',
  factsRevision: 'facts',
  evidenceRevision: 'official:revision',
  policy: { version: 701 },
  attempts: [],
  coverage: { state: 'MISSING' },
  compatibilityBlockers: [],
} as unknown as PlannerTarget;
const outcome = {
  id: 'denial',
  goalKey: JSON.stringify([plannerEntityKey(target.entity), target.goal]),
  epoch: 3,
  policyVersion: 701,
  factsRevision: 'facts',
  evidenceRevision: 'official:revision',
  state: 'WAITING_BUDGET',
  reason: 'DAY_LIMIT',
  recovery: 'BUDGET_AVAILABLE',
  retryAt: '2027-01-01T02:05:00Z',
};
const authority = { authority: 'V2', epoch: 3 };
const read = (rows: unknown[], at = '2027-01-01T02:00:00Z') =>
  reconcilePlannerAdmissionState(
    [target],
    { version: 'PLANNER_V2_ADMISSION_READ_V1', complete: true, outcomes: rows },
    authority,
    at,
  )[0]!;
describe('durable admission outcome projection', () => {
  it('projects budget recovery without adding an attempt or satisfying coverage', () => {
    const t = read([outcome]);
    expect(t.compatibilityBlockers?.[0]).toMatchObject({
      code: 'BLOCKED_BUDGET',
      state: 'WAITING_BUDGET',
      recovery: { on: 'BUDGET_AVAILABLE', notBefore: outcome.retryAt },
    });
    expect(t.attempts).toBe(target.attempts);
    expect(t.coverage).toBe(target.coverage);
  });
  it('releases a recovered, changed or previous-epoch denial for a fresh preflight', () => {
    expect(read([outcome], outcome.retryAt)).toBe(target);
    for (const change of [
      { epoch: 1 },
      { factsRevision: 'old' },
      { evidenceRevision: 'old' },
      { policyVersion: 700 },
    ])
      expect(read([{ ...outcome, ...change }])).toBe(target);
  });
  it('rejects incomplete or duplicate receipts instead of losing blockers', () => {
    expect(() => read([outcome, outcome])).toThrow('M44_ADMISSION_READ_INVALID');
    expect(() => read([{ ...outcome, retryAt: null }])).toThrow('M44_ADMISSION_READ_INVALID');
  });
});
