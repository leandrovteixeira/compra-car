import type { createLegacySupabaseClient } from './client';
type Db = ReturnType<typeof createLegacySupabaseClient>;

export async function reconcileVolkswagenJob(db: Db, id: string, claimed: string) {
  const { data, error } = await db.rpc('qa_s28f_execute', { p_job: id, p_claimed: claimed });
  if (error || typeof data !== 'string')
    throw Error('VW_RECONCILIATION_FAILED_' + (error?.code ?? 'NO_RUN'));
  return data;
}

export async function readUnmappedFipeTargets(db: Db, mmvId?: string) {
  let query = db
    .from('agent_fipe_unmapped_mmvs')
    .select('mmv_id,brand,model,official_version_label');
  if (mmvId) query = query.eq('mmv_id', mmvId);
  return query.order('brand').limit(100);
}
