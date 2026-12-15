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

export function flightLedger(db: WorkerDb, job: string, claimed: string) {
  const args = { p_job: job, p_claimed: claimed };
  return {
    job,
    async checkpoint(outcome: Record<string, unknown>) {
      const { error } = await db.rpc('qa_s28_flight_checkpoint', { ...args, p_outcome: outcome });
      if (error) throw Error('MMV_CHECKPOINT_FAILED');
    },
    async reserve(): Promise<string> {
      const { data, error } = await db.rpc('qa_s28_flight_reserve', args);
      if (error || typeof data !== 'string') throw Error('COST_ADMISSION_FAILED');
      return data;
    },
    async finish(receipt: Record<string, unknown> | null): Promise<string | null> {
      const { data, error } = await db.rpc('qa_s28_flight_finish', { ...args, p_receipt: receipt });
      if (error) throw Error('FLIGHT_RECEIPT_FAILED');
      return data;
    },
  };
}

export async function pollFlightWorker(db: WorkerDb) {
  const { data, error } = await db.rpc('qa_s28_flight_poll');
  if (error) throw Error('AGENT_JOB_CLAIM_FAILED');
  return data;
}
