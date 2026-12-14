import { describe, it, expect, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { SpecSourceValidityReviewSupabaseAdapter } from '../src/spec-source-validity-review-supabase';
describe('source validity existing review adapter', () => {
  it('reads automatic MY and Spec receipts through the existing cases without writing a decision', async () => {
    const q = { select: vi.fn(), eq: vi.fn(), or: vi.fn(), order: vi.fn(), range: vi.fn() };
    for (const method of ['select', 'eq', 'or', 'order'] as const) q[method].mockReturnValue(q);
    q.range.mockResolvedValue({
      data: [
        {
          id: 'case',
          source_ref: 'finding',
          source_snapshot_fingerprint: 'hash',
          status: 'APPROVED',
          revision: 1,
        },
      ],
      error: null,
    });
    const rpc = vi.fn();
    const result = await new SpecSourceValidityReviewSupabaseAdapter({
      from: () => q,
      rpc,
    } as unknown as SupabaseClient).listAppliedCanonicalCases();
    expect(result.data[0]?.status).toBe('APPROVED');
    expect(q.eq).toHaveBeenCalledWith('source_kind', 'AGENT_PLATFORM');
    expect(q.or).toHaveBeenCalledWith(expect.stringContaining('s28d:my-canonical:'));
    expect(rpc).not.toHaveBeenCalled();
  });
  it('forwards the real authenticated decision and optimistic revision unchanged', async () => {
    const rpc = vi.fn(async () => ({ data: { status: 'APPROVED' }, error: null }));
    const adapter = new SpecSourceValidityReviewSupabaseAdapter({
      rpc,
    } as unknown as SupabaseClient);
    await adapter.decide({
      id: 'source-fixture',
      fingerprint: 'a'.repeat(64),
      revision: 2,
      decision: 'APPROVE',
    });
    expect(rpc).toHaveBeenCalledWith('s27f_decide_source_validity', {
      p_source_validity: 'source-fixture',
      p_fingerprint: 'a'.repeat(64),
      p_revision: 2,
      p_decision: 'APPROVE',
    });
  });
  it('lists Ford and Jeep without any decision or write', async () => {
    const q = { select: vi.fn(), eq: vi.fn(), in: vi.fn(), order: vi.fn(), limit: vi.fn() };
    q.select.mockReturnValue(q);
    q.eq.mockReturnValue(q);
    q.in.mockReturnValue(q);
    q.order.mockReturnValue(q);
    q.limit.mockResolvedValue({ data: [], error: null });
    const from = vi.fn(() => q),
      rpc = vi.fn();
    expect(
      await new SpecSourceValidityReviewSupabaseAdapter({
        from,
        rpc,
      } as unknown as SupabaseClient).list(),
    ).toEqual({ policies: [], reviews: [], docs: [] });
    expect(q.in).toHaveBeenCalledWith('brand', ['Ford', 'Jeep']);
    expect(rpc).not.toHaveBeenCalled();
  });
});
