import { describe, expect, it, vi } from 'vitest';
import { assertRuntimeClaim, recordRuntimeFailure } from '../src/runtime-job-policy';
import { classifyRuntimeFailure } from '@compra-car/core/agents';
describe('runtime admission adapter', () => {
  it('fails closed when the claim policy changes', async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { allowed: false }, error: null });
    await expect(assertRuntimeClaim({ rpc } as never, 'job', 'claim')).rejects.toThrow(
      'AGENT_JOB_ADMISSION_CHANGED',
    );
  });
  it('binds the allowlisted failure receipt to the existing claim', async () => {
    const rpc = vi.fn().mockResolvedValue({ error: null });
    const failure = classifyRuntimeFailure(Error('SOURCE_TIMEOUT'));
    await recordRuntimeFailure({ rpc } as never, 'job', 'claim', failure);
    expect(rpc).toHaveBeenCalledWith('qa_runtime_record_failure', {
      p_job: 'job',
      p_claimed: 'claim',
      p_failure: failure,
    });
  });
});
