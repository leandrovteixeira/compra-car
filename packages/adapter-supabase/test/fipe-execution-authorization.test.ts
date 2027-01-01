import { describe, expect, it, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { classifyRuntimeFailure } from '@compra-car/core/agents';
import { assertFipeExecutionAuthorization } from '../src/fipe-execution-authorization';

describe('FIPE current execution authorization', () => {
  it('accepts only the existing gate affirmative receipt', async () => {
    const rpc = vi.fn().mockResolvedValue({ data: true, error: null });
    await expect(
      assertFipeExecutionAuthorization({ rpc } as unknown as SupabaseClient, 'job'),
    ).resolves.toBeUndefined();
    expect(rpc).toHaveBeenCalledExactlyOnceWith('qa_s28b_can_start_fipe', { p_job: 'job' });
  });
  it.each([
    [
      { data: false, error: null },
      'INSUFFICIENT_EVIDENCE',
      'FIPE_CANONICAL_EVIDENCE_CHANGED',
      null,
    ],
    [{ data: null, error: { code: '57014' } }, 'TIMEOUT', 'FIPE_AUTHORIZATION_CHECK_FAILED', 60000],
    [
      { data: null, error: { code: 'PGRST202' } },
      'INFRASTRUCTURE_FAILURE',
      'FIPE_AUTHORIZATION_CHECK_FAILED',
      60000,
    ],
    [
      { data: 'true', error: null },
      'INFRASTRUCTURE_FAILURE',
      'FIPE_AUTHORIZATION_CHECK_FAILED',
      60000,
    ],
  ])(
    'preserves a distinct non-authorizing outcome for %j',
    async (result, failureClass, code, retryAfterMs) => {
      const rpc = vi.fn().mockResolvedValue(result);
      const failure = await assertFipeExecutionAuthorization(
        { rpc } as unknown as SupabaseClient,
        'job',
      ).catch(classifyRuntimeFailure);
      expect(failure).toMatchObject({
        version: 'RUNTIME_FAILURE_V1',
        failureClass,
        code,
        retryAfterMs,
        maximumAttempts: 3,
      });
      expect(rpc).toHaveBeenCalledTimes(1);
    },
  );
});
