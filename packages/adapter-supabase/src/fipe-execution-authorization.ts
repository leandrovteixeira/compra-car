import type { LegacySupabaseClient } from './client';
import { RuntimeJobFailure } from '@compra-car/core/agents';

/** A current canonical refusal is different from a failed authorization RPC. Neither permits I/O. */
export async function assertFipeExecutionAuthorization(client: LegacySupabaseClient, job: string) {
  const { data, error } = await client.rpc('qa_s28b_can_start_fipe', { p_job: job });
  if (error || typeof data !== 'boolean') {
    const sqlstate =
      typeof error?.code === 'string' && /^[A-Z0-9]{5}$/u.test(error.code) ? error.code : null;
    throw new RuntimeJobFailure({
      version: 'RUNTIME_FAILURE_V1',
      failureClass: sqlstate === '57014' ? 'TIMEOUT' : 'INFRASTRUCTURE_FAILURE',
      code: 'FIPE_AUTHORIZATION_CHECK_FAILED',
      sqlstate,
      recovery: 'BOUNDED_AUTHORIZATION_RETRY_WITHOUT_SOURCE_OR_PROVIDER_CALL',
      retryAfterMs: 60000,
      maximumAttempts: 3,
    });
  }
  if (!data)
    throw new RuntimeJobFailure({
      version: 'RUNTIME_FAILURE_V1',
      failureClass: 'INSUFFICIENT_EVIDENCE',
      code: 'FIPE_CANONICAL_EVIDENCE_CHANGED',
      sqlstate: null,
      recovery: 'RECONCILE_CURRENT_CANONICAL_FACTS_AND_EVIDENCE',
      retryAfterMs: null,
      maximumAttempts: 3,
    });
}
