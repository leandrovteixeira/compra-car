import type { LegacySupabaseClient } from './client';
import { validateEntitySourceResearch } from '@compra-car/core/entity-source-research';

export async function readEntitySourceResearch(
  db: LegacySupabaseClient,
  job: string,
  claimed: string,
) {
  const { data, error } = await db.rpc('qa_m41_entity_research_context', {
    p_job: job,
    p_claimed: claimed,
  });
  if (error || !data || typeof data.brand !== 'string' || typeof data.model !== 'string')
    throw Error('SOURCE_RESEARCH_CONTEXT_INVALID');
  const request = validateEntitySourceResearch(data.request);
  if (
    data.sourceUrls !== undefined &&
    (!Array.isArray(data.sourceUrls) ||
      data.sourceUrls.length < 1 ||
      data.sourceUrls.length > 2 ||
      data.sourceUrls.some((v: unknown) => typeof v !== 'string'))
  )
    throw Error('SOURCE_RESEARCH_CONTEXT_INVALID');
  return {
    request,
    brand: data.brand as string,
    model: data.model as string,
    ...(Array.isArray(data.sourceUrls)
      ? {
          sourceUrls: data.sourceUrls as string[],
          watcherModel: typeof data.watcherModel === 'string' ? data.watcherModel : undefined,
        }
      : {}),
  };
}
export async function checkpointEntitySourceResearch(
  db: LegacySupabaseClient,
  job: string,
  claimed: string,
  receipt: unknown,
) {
  const { error } = await db.rpc('qa_m41_entity_research_checkpoint', {
    p_job: job,
    p_claimed: claimed,
    p_receipt: receipt,
  });
  if (error) throw Error('SOURCE_RESEARCH_CHECKPOINT_FAILED');
}
export async function registerEntitySourceResearch(
  db: LegacySupabaseClient,
  boot: string,
  commit: string,
) {
  const { error } = await db.rpc('qa_m41_register_entity_worker', {
    p_boot: boot,
    p_commit: commit,
  });
  if (error) throw Error('SOURCE_RESEARCH_REGISTRATION_FAILED');
}
