import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';
import {
  readEntitySourceResearch,
  checkpointEntitySourceResearch,
} from '@compra-car/adapter-supabase/entity-source-research';
import { monitorBrandSources } from './source-monitor';

/** Existing Worker/Source Monitor only. No AI client, publication or fake product. */
export async function investigateEntitySources(
  db: LegacySupabaseClient,
  job: string,
  claimed: string,
) {
  const context = await readEntitySourceResearch(db, job, claimed);
  const observations: unknown[] = [];
  const checkpoint = (outcome: string) =>
    checkpointEntitySourceResearch(db, job, claimed, {
      version: 'ENTITY_SOURCE_RESEARCH_V1',
      request: context.request,
      outcome,
      observations,
      providerCalls: 0,
      costUsd: 0,
      satisfiesCoverage: false,
      applicationAuthorized: false,
      recovery: 'VERIFY_ENTITY_EVIDENCE_THEN_REASSESS_DOMAIN_APPLICATION',
    });
  await checkpoint('INVESTIGATING');
  try {
    const result = await monitorBrandSources(db, context.brand, 'BR', {
      maximumEntries: 3,
      technicalPriority: context.request.goal === 'SPEC_RESEARCH',
      researchModel: context.model,
      ...(context.sourceUrls
        ? { sourceUrls: context.sourceUrls, watcherModel: context.watcherModel }
        : {}),
      onObservation: async (receipt) => {
        observations.push(receipt);
        await checkpoint('INVESTIGATING');
      },
    });
    const outcome =
      result.checked > result.unavailable
        ? 'SOURCE_OBSERVED_APPLICABILITY_NOT_ESTABLISHED'
        : 'SOURCE_UNAVAILABLE';
    await checkpoint(outcome);
    return { outcome, checked: result.checked, providerCalls: 0, costUsd: 0 };
  } catch (error) {
    if (error instanceof Error && error.message === 'BRAND_CONNECTOR_REQUIRED') {
      await checkpoint('SOURCE_UNAVAILABLE');
      return { outcome: 'SOURCE_UNAVAILABLE', checked: 0, providerCalls: 0, costUsd: 0 };
    }
    await checkpoint('SOURCE_INVESTIGATION_FAILED');
    throw error;
  }
}
