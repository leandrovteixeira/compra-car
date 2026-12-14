import { describe, it, expect, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { FordSpecSupabaseAdapter } from '../src/ford-spec-supabase-adapter';

describe('Ford source-first persistence', () => {
  it('refuses a stale or foreign source context before transport', async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { extractionRevision: 'OTHER' }, error: null });
    await expect(
      new FordSpecSupabaseAdapter({ rpc } as unknown as SupabaseClient).context('job'),
    ).rejects.toThrow('FORD_SPEC_CONTEXT_NOT_CURRENT');
    expect(rpc).toHaveBeenCalledWith('qa_s28b_read_spec_source_job', { p_job: 'job' });
  });
  it.each([true, false])(
    'persists against the running claim and detects lost claim: %s',
    async (saved) => {
      const read = { input: { agentRecoveryBundle: { run: 'received' } }, claimed_at: 'claim' };
      const chain = {
        select: vi.fn(),
        eq: vi.fn(),
        single: vi.fn().mockResolvedValue({ data: read, error: null }),
        update: vi.fn(),
        maybeSingle: vi.fn().mockResolvedValue({ data: saved ? { id: 'job' } : null, error: null }),
      };
      for (const method of [chain.select, chain.eq, chain.update]) method.mockReturnValue(chain);
      const adapter = new FordSpecSupabaseAdapter({
        from: vi.fn().mockReturnValue(chain),
      } as unknown as SupabaseClient);
      const result = adapter.recordTransport('job', { httpStatus: 200 });
      if (saved) await expect(result).resolves.toBeUndefined();
      else await expect(result).rejects.toThrow('FORD_SPEC_TRANSPORT_PERSIST_FAILED');
      expect(chain.update).toHaveBeenCalledWith({
        input: { ...read.input, sourceReceipt: { httpStatus: 200 } },
      });
      expect(chain.eq).toHaveBeenCalledWith('claimed_at', 'claim');
    },
  );
});
