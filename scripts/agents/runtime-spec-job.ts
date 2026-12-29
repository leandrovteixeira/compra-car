import {
  RuntimeSpecSupabaseAdapter,
  type LegacySupabaseClient,
} from '@compra-car/adapter-supabase';
import { monitorBrandSources } from './source-monitor';
import { classifyRuntimeFailure, RuntimeJobFailure } from '@compra-car/core/agents';
export async function investigateVerifiedSpecSources(
  db: LegacySupabaseClient,
  job: string,
  claimed: string,
) {
  const adapter = new RuntimeSpecSupabaseAdapter(db, job, claimed),
    context = await adapter.context();
  try {
    const sources = await monitorBrandSources(db, context.brand, 'BR', {
      maximumEntries: 3,
      technicalPriority: true,
      onObservation: (receipt) => adapter.checkpoint(context.runId, receipt),
    });
    const receipt = {
      version: 'VERIFIED_SPEC_SOURCE_V1',
      sources,
      providerCalls: 0,
      costUsd: 0,
    };
    for (let step = 0; step < 8; step++) {
      const result = await adapter.finish(context.runId, receipt);
      if (result?.done === true) return { runId: context.runId, result };
    }
    throw Error('SPEC_RUNTIME_STEP_LIMIT');
  } catch (error) {
    const failure = classifyRuntimeFailure(error);
    try {
      await adapter.fail(context.runId, failure);
    } catch {
      throw new RuntimeJobFailure({ ...failure, code: 'SPEC_RUNTIME_FAILURE_RECEIPT_FAILED' });
    }
    throw new RuntimeJobFailure(failure);
  }
}
