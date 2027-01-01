import { describe, expect, it, vi } from 'vitest';
import type { LegacySupabaseClient } from '../src/client';
import { PlannerContinuousShadow } from '../src/planner-v2-continuous-shadow';
vi.mock('../src/planner-v2-m3-ledger', () => ({
  preparePlannerM3Frame: () => ({
    metadata: { capturedAt: 'fixed' },
    items: Array.from({ length: 205 }, (_, i) => ({ key: String(i) })),
  }),
}));
const worker = { boot: '2026-12-31T22:00:00Z', commit: 'a'.repeat(40) };
describe('continuous shadow metadata consumer', () => {
  it('reuses the SQL-certified idle frame without rebuilding or granting execution', async () => {
    const rpc = vi.fn().mockResolvedValue({ error: null, data: { phase: 'IDLE' } });
    const c = new PlannerContinuousShadow({ rpc } as unknown as LegacySupabaseClient, worker);
    await c.tick();
    expect(c.complete).toBe(true);
    expect(rpc).toHaveBeenCalledTimes(1);
    expect(rpc.mock.calls[0]?.[0]).toBe('qa_planner_v2_shadow_acquire');
    rpc.mockResolvedValueOnce({ error: null, data: { phase: 'BUSY' } });
    await c.tick();
    expect(c.complete).toBe(false);
  });
  it('does not reuse a frame when the authority fence rejects the read', async () => {
    const rpc = vi
      .fn()
      .mockResolvedValue({ error: { message: 'SHADOW_AUTHORITY_STALE' }, data: null });
    const c = new PlannerContinuousShadow({ rpc } as unknown as LegacySupabaseClient, worker);
    await expect(c.tick()).rejects.toThrow('SHADOW_RECONCILIATION_RETRY_REQUIRED');
    expect(c.complete).toBe(false);
  });
  it('stages bounded chunks and never calls operational materialize/claim/reserve/send', async () => {
    const calls: { name: string; args: Record<string, unknown> }[] = [];
    let phase = 'NEW',
      staged = 0;
    const rpc = vi.fn(async (name: string, args: Record<string, unknown>) => {
      calls.push({ name, args });
      if (name === 'qa_planner_v2_shadow_acquire')
        return {
          error: null,
          data: {
            id: 'cycle',
            token: 'token',
            phase,
            staged,
            snapshot: {},
            executionAuthorized: false,
          },
        };
      const op = args.p_operation;
      if (op === 'BEGIN') phase = 'STAGING';
      if (op === 'STAGE') staged += (args.p_payload as { items: unknown[] }).items.length;
      if (op === 'SEAL') phase = 'APPLYING';
      if (op === 'APPLY') phase = 'CONSUMING';
      if (op === 'CONSUME') phase = 'COMPLETE';
      return { error: null, data: { id: 'cycle', phase, staged, executionAuthorized: false } };
    });
    const c = new PlannerContinuousShadow({ rpc } as unknown as LegacySupabaseClient, worker);
    for (let i = 0; i < 9; i++) await c.tick();
    expect(
      calls
        .filter((x) => x.args.p_operation === 'STAGE')
        .map((x) => (x.args.p_payload as { items: unknown[] }).items.length),
    ).toEqual([100, 100, 5]);
    expect(calls.every((x) => /^qa_planner_v2_shadow_(acquire|step)$/u.test(x.name))).toBe(true);
    expect(phase).toBe('COMPLETE');
  });
  it('resumes a durable partial frame and records a recoverable failure', async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        error: null,
        data: {
          id: 'cycle',
          token: 'token',
          phase: 'STAGING',
          staged: 100,
          snapshot: {},
          executionAuthorized: false,
        },
      })
      .mockResolvedValueOnce({ error: { message: 'M3_STEP_FAILURE' }, data: null })
      .mockResolvedValueOnce({ error: null, data: null });
    const observe = vi.fn();
    const c = new PlannerContinuousShadow(
      { rpc } as unknown as LegacySupabaseClient,
      worker,
      observe,
    );
    await c.tick();
    await expect(c.tick()).rejects.toThrow('SHADOW_RECONCILIATION_RETRY_REQUIRED');
    expect(rpc.mock.calls[1]?.[1].p_operation).toBe('STAGE');
    expect(rpc.mock.calls[2]?.[0]).toBe('qa_planner_v2_shadow_failure');
    expect(observe).toHaveBeenLastCalledWith(
      expect.objectContaining({
        phase: 'FAILED',
        reason: 'M3_STEP_FAILURE',
        executionAuthorized: false,
      }),
    );
  });
});
