import type { SupabaseClient } from '@supabase/supabase-js';
import { describe, expect, it, vi } from 'vitest';
import { PriceAgentSupabaseTelemetry } from '../src/price-agent-context';

function fixture(matches: boolean) {
  const write = {
    eq: vi.fn(),
    select: vi.fn(async () => ({ data: matches ? [{ id: 'job' }] : [], error: null })),
  };
  write.eq.mockReturnValue(write);
  const read = {
    eq: vi.fn(),
    single: vi.fn(async () => ({
      data: {
        input: { frozenPrice: { wire: 'frozen' }, priceRecoveryBundle: { run: { id: 'run' } } },
        claimed_at: 'claim',
      },
      error: null,
    })),
  };
  read.eq.mockReturnValue(read);
  const update = vi.fn(() => write);
  const client = { from: vi.fn(() => ({ update, select: vi.fn(() => read) })) };
  return { client: client as unknown as SupabaseClient, write, update };
}
describe('execution receipts in existing jobs', () => {
  it('preserves frozen input and recovery evidence and fences the active claim', async () => {
    const f = fixture(true);
    await new PriceAgentSupabaseTelemetry(f.client).persistCurrentJobDiagnostic('job', {
      stage: 'COMPLETE_JOB',
    });
    expect(f.update).toHaveBeenCalledWith({
      input: {
        frozenPrice: { wire: 'frozen' },
        priceRecoveryBundle: { run: { id: 'run' } },
        executionDiagnostic: { stage: 'COMPLETE_JOB' },
      },
    });
    expect(f.write.eq).toHaveBeenCalledWith('id', 'job');
    expect(f.write.eq).toHaveBeenCalledWith('status', 'RUNNING');
    expect(f.write.eq).toHaveBeenCalledWith('claimed_at', 'claim');
  });
  it('does not report a persisted receipt after losing the claim', async () => {
    const f = fixture(false);
    await expect(
      new PriceAgentSupabaseTelemetry(f.client).persistJobExecution('job', 'claim', {}),
    ).rejects.toThrow('PRICE_EXECUTION_RECEIPT_WRITE_FAILED');
  });
});
