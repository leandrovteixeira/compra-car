import { describe, expect, it } from 'vitest';
import { plannerEntityKey, type PlannerTarget } from '@compra-car/core/planner-v2';
import { reconcilePlannerExecutionState } from '../src/planner-v2-execution-state';

const target = {
  entity: { kind: 'MMV', id: 'canonical', brand: 'GWM', market: 'BR' },
  goal: 'MY',
  attempts: [],
  factsRevision: 'facts',
  evidenceRevision: 'official:revision',
  compatibilityBlockers: [],
  coverage: { state: 'MISSING' },
} as unknown as PlannerTarget;
const attempt = {
  id: 'job',
  goalKey: JSON.stringify([plannerEntityKey(target.entity), target.goal]),
  epoch: 3,
  evidenceRevision: 'official:revision',
  factsRevision: 'facts',
  status: 'RUNNING',
  leaseUntil: '2027-01-01T02:00:00Z',
  paidSendRecorded: false,
  unknownReservation: false,
};
function read(a = attempt, authority = { authority: 'V2', epoch: 3 }) {
  return reconcilePlannerExecutionState(
    [target],
    {
      version: 'PLANNER_V2_EXECUTION_READ_V1',
      complete: true,
      attempts: [a],
    },
    authority,
  )[0]!;
}
describe('immutable execution binding read contract', () => {
  it('maps the exact lease and evidence revision without changing coverage', () => {
    const t = read();
    expect(t.attempts[0]).toMatchObject({
      id: 'job',
      evidenceRevision: 'official:revision',
      leaseValidUntil: attempt.leaseUntil,
      status: 'RUNNING',
    });
    expect(t.coverage).toBe(target.coverage);
    expect(t.compatibilityBlockers).toEqual([]);
  });
  it.each(['QUEUED', 'RUNNING'])('does not adopt a previous epoch %s job', (status) => {
    const t = read({ ...attempt, status, epoch: 1 });
    expect(t.attempts[0]?.leaseValidUntil).toBeNull();
    expect(t.compatibilityBlockers?.[0]?.code).toBe('BOUND_EXECUTION_RECOVERY_REQUIRED');
  });
  it('keeps queued work observable without inventing an execution lease', () => {
    const t = read({ ...attempt, status: 'QUEUED' });
    expect(t.attempts[0]?.leaseValidUntil).toBeNull();
    expect(t.attempts[0]?.admissionVerified).toBe(true);
    expect(t.compatibilityBlockers).toEqual([]);
  });
  it('keeps COMPLETED and UNKNOWN separate from proven coverage', () => {
    const t = read({ ...attempt, status: 'COMPLETED', unknownReservation: true });
    expect(t.attempts[0]).toMatchObject({ outcome: 'UNKNOWN', unknownReservation: true });
    expect(t.coverage).toBe(target.coverage);
  });
  it('preserves unrelated jobs and rejects duplicate receipts', () => {
    expect(read({ ...attempt, goalKey: 'another' })).toBe(target);
    expect(() =>
      reconcilePlannerExecutionState(
        [target],
        {
          version: 'PLANNER_V2_EXECUTION_READ_V1',
          complete: true,
          attempts: [attempt, attempt],
        },
        { authority: 'V2', epoch: 3 },
      ),
    ).toThrow('M43_EXECUTION_READ_INVALID');
  });
  it.each([false, true])(
    'replaces a legacy blocker only for its exact bound paid job (UNKNOWN=%s)',
    (unknownReservation) => {
      const legacy = {
        ...target,
        attempts: [{ id: 'job', status: 'COMPLETED', paidSendRecorded: true }],
        compatibilityBlockers: [{ code: 'LEGACY_PAID_NO_REPLAY' }],
      } as unknown as PlannerTarget;
      const result = reconcilePlannerExecutionState(
        [legacy],
        {
          version: 'PLANNER_V2_EXECUTION_READ_V1',
          complete: true,
          attempts: [
            {
              ...attempt,
              status: 'COMPLETED',
              paidSendRecorded: true,
              unknownReservation,
              outcome: 'INSUFFICIENT_EVIDENCE',
            },
          ],
        },
        { authority: 'V2', epoch: 3 },
      )[0]!;
      expect(result.compatibilityBlockers).toEqual([]);
      expect(result.attempts[0]).toMatchObject({ paidSendRecorded: true, unknownReservation });
      expect(result.attempts[0]?.outcome).toBe(
        unknownReservation ? 'UNKNOWN' : 'INSUFFICIENT_EVIDENCE',
      );
      expect(result.coverage).toBe(target.coverage);
    },
  );
  it('preserves the legacy paid blocker when even one unbound paid job remains', () => {
    const legacy = {
      ...target,
      attempts: [{ id: 'old-v1', paidSendRecorded: true }],
      compatibilityBlockers: [{ code: 'LEGACY_PAID_NO_REPLAY' }],
    } as unknown as PlannerTarget;
    const result = reconcilePlannerExecutionState(
      [legacy],
      {
        version: 'PLANNER_V2_EXECUTION_READ_V1',
        complete: true,
        attempts: [attempt],
      },
      { authority: 'V2', epoch: 3 },
    )[0]!;
    expect(result.compatibilityBlockers?.[0]?.code).toBe('LEGACY_PAID_NO_REPLAY');
    expect(result.attempts.map((a) => a.id)).toEqual(['old-v1', 'job']);
  });
});
