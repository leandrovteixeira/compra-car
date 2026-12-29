import type { SupabaseClient } from '@supabase/supabase-js';
import type { RuntimeFailure } from '@compra-car/core/agents';
export async function registerRuntimeWorker(db: SupabaseClient, boot: string, commit: string) {
  const { error } = await db.rpc('qa_runtime_register_worker', { p_boot: boot, p_commit: commit });
  if (error) throw Error('AGENT_JOB_WORKER_REGISTRATION_FAILED');
}
export async function assertRuntimeClaim(db: SupabaseClient, jobId: string, claimedAt: string) {
  const { data, error } = await db.rpc('qa_runtime_assert_claim', {
    p_job: jobId,
    p_claimed: claimedAt,
  });
  if (error || data?.allowed !== true) throw Error('AGENT_JOB_ADMISSION_CHANGED');
  return data as { allowed: true; lane: string; controller: string; reason: string };
}
export async function recordRuntimeFailure(
  db: SupabaseClient,
  jobId: string,
  claimedAt: string,
  failure: RuntimeFailure,
) {
  const { error } = await db.rpc('qa_runtime_record_failure', {
    p_job: jobId,
    p_claimed: claimedAt,
    p_failure: failure,
  });
  if (error) throw Error('AGENT_JOB_FAILURE_RECEIPT_FAILED');
}
