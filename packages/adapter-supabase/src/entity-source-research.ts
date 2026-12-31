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
  return { request, brand: data.brand as string, model: data.model as string };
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
