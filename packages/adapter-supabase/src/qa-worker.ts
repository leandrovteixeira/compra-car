import type { createLegacySupabaseClient } from './client';
type WorkerDb = ReturnType<typeof createLegacySupabaseClient>;

export async function readQaWorkerPolicy(client: WorkerDb) {
  const { data, error } = await client.rpc('qa_s28e_worker_policy');
  if (error || !data) throw Error('WORKER_POLICY_UNAVAILABLE');
  return data;
}

export async function recoverQaBrand(client: WorkerDb, boot: string) {
  const { data, error } = await client.rpc('qa_s28e_recover_brand', { p_boot: boot });
  if (error || !data?.status) throw Error('WORKER_RECOVERY_UNAVAILABLE');
  return data;
}
