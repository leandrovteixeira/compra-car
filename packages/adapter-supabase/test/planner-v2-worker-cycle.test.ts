import { describe, expect, it, vi } from 'vitest';
import { PlannerV2WorkerCycle } from '../src/planner-v2-worker-cycle';
const id = '11111111-1111-4111-8111-111111111111';
const token = (authority: 'V1' | 'V2', epoch: number) =>
  ({ protocol: 'PLANNER_AUTHORITY_V1', authority, epoch }) as const;
function port() {
  return {
    reconcile: vi.fn(async () => ({ complete: true })),
    ready: vi.fn(async () => [{ id, revision: 1 }]),
    materialize: vi.fn(async () => ({ admitted: true })),
  };
}
describe('existing Worker ledger integration', () => {
  it('does not reconcile, select or admit work when explicitly pinned to DRAINING', async () => {
    const p = port();
    await new PlannerV2WorkerCycle(
      { protocol: 'PLANNER_AUTHORITY_V1', authority: 'DRAINING', epoch: 4 },
      p,
    ).tick();
    expect(p.reconcile).not.toHaveBeenCalled();
    expect(p.ready).not.toHaveBeenCalled();
    expect(p.materialize).not.toHaveBeenCalled();
  });
  it('physically excludes V2 ready/admission requests in V1, including rollback epochs', async () => {
    for (const epoch of [1, 5]) {
      const p = port();
      await new PlannerV2WorkerCycle(token('V1', epoch), p).tick();
      expect(p.reconcile).toHaveBeenCalledOnce();
      expect(p.ready).not.toHaveBeenCalled();
      expect(p.materialize).not.toHaveBeenCalled();
    }
  });
  it('reconciles before bounded admission and reconciles outcomes again', async () => {
    const order: string[] = [];
    const p = port();
    p.reconcile.mockImplementation(async () => {
      order.push('reconcile');
      return { complete: true };
    });
    p.materialize.mockImplementation(async () => {
      order.push('admit');
      return { admitted: true };
    });
    const c = new PlannerV2WorkerCycle(token('V2', 3), p);
    await c.tick();
    c.invalidate();
    await c.tick();
    expect(order).toEqual(['reconcile', 'admit', 'reconcile', 'admit']);
  });
  it('does not admit a partial frame or hide a stale epoch/revision failure', async () => {
    const p = port();
    const c = new PlannerV2WorkerCycle(token('V2', 3), p);
    p.reconcile.mockResolvedValueOnce({ complete: false });
    await c.tick();
    expect(p.ready).not.toHaveBeenCalled();
    p.materialize.mockRejectedValueOnce(Error('PLANNER_AUTHORITY_STALE'));
    await expect(c.tick()).rejects.toThrow('PLANNER_AUTHORITY_STALE');
    await c.tick();
    expect(p.reconcile).toHaveBeenCalledTimes(3);
  });
  it('coalesces simultaneous ticks and recovers after a failed reconciliation', async () => {
    const p = port();
    const c = new PlannerV2WorkerCycle(token('V2', 3), p);
    await Promise.all([c.tick(), c.tick(), c.tick()]);
    expect(p.materialize).toHaveBeenCalledOnce();
    p.reconcile.mockRejectedValueOnce(Error('CRASH'));
    await expect(c.tick()).rejects.toThrow('CRASH');
    await c.tick();
    expect(p.materialize).toHaveBeenCalledTimes(2);
  });
});
