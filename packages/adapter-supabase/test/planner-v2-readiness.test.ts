import { describe, expect, it, vi } from 'vitest';
import type { LegacySupabaseClient } from '../src/client';
import { PlannerV2ReadinessAdapter } from '../src/planner-v2-readiness';

describe('M4.2A prepared transport', () => {
  it('has no fallback to a V1 planner when operational V2 is forbidden', async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: null,
      error: { message: 'M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN' },
    });
    const adapter = new PlannerV2ReadinessAdapter({ rpc } as unknown as LegacySupabaseClient);
    await expect(
      adapter.claim({ boot: '2026-12-31T22:00:00Z', commit: 'a'.repeat(40) }),
    ).rejects.toThrow('M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN');
    expect(rpc).toHaveBeenCalledTimes(1);
    expect(rpc.mock.calls[0]?.[0]).toBe('qa_planner_v2_claim');
  });
  it('discards raw SQL/provider errors and malformed receipts', async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({ error: { message: 'private payload' }, data: null })
      .mockResolvedValueOnce({ error: null, data: [] });
    const adapter = new PlannerV2ReadinessAdapter({ rpc } as unknown as LegacySupabaseClient);
    await expect(adapter.prepare('id', 1)).rejects.toThrow('V2_RPC_FAILED');
    await expect(adapter.prepare('id', 1)).rejects.toThrow('V2_RECEIPT_INVALID');
  });
});
