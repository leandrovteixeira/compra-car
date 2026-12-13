import { randomUUID } from 'node:crypto';
import {
  AgentPlatformSupabaseAdapter,
  SpecSourceOrchestrationSupabaseAdapter,
  createLegacySupabaseClient,
} from '@compra-car/adapter-supabase';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import type { JeepSpecProduct } from '@compra-car/core/agents';
import { fetchJeepSpecSource } from './jeep-spec-source';

export async function stageJeepSpecSource(
  env: Readonly<Record<string, string | undefined>>,
  productId: JeepSpecProduct,
) {
  if (
    env.APP_ENV !== 'qa' ||
    env.SUPABASE_URL !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' ||
    !env.SUPABASE_SERVER_KEY
  )
    throw Error('SPEC_SOURCE_SCOPE_INVALID');
  const db = createLegacySupabaseClient({
    url: env.SUPABASE_URL,
    serverKey: env.SUPABASE_SERVER_KEY,
  });
  const snapshot = await fetchJeepSpecSource(productId);
  const now = new Date().toISOString(),
    id = randomUUID();
  const bundle: AgentRunBundle = {
    run: {
      id,
      agentType: 'SPEC_INTELLIGENCE',
      status: 'COMPLETED',
      market: 'BR',
      brand: 'Jeep',
      provider: 'deterministic',
      runMode: 'OFFICIAL_SPEC_SOURCE_BINDING',
      schemaVersion: 'S28B-SPEC-SOURCE.1',
      startedAt: now,
      completedAt: now,
      input: { targetProductId: productId, pdfUrl: snapshot.pdfUrl, pdfSha256: snapshot.pdfSha256 },
      summary: {
        sourceQualityGate: 'S28B_JEEP_OFFICIAL_VERSION_V1',
        documentIdentity:
          productId === 1240
            ? 'JEEP COMPASS BLACKHAWK 2.0T FLEX HURRICANE'
            : 'JEEP COMPASS SÉRIE S MHEV',
        snapshot,
        aiCalls: 0,
        estimatedCostUsd: 0,
        sourceBindingOnly: true,
        sourceClassificationPolicy: 'CONTENT_CANONICAL_MMV_MY_OR_REAL_AMBIGUITY',
      },
      configSnapshot: { qaOnly: true, maximumUsd: 0, maximumProviderCalls: 0 },
      error: null,
      sourceCommitSha: null,
      createdBy: null,
      createdAt: now,
      updatedAt: now,
    },
    findings: [],
  };
  await new AgentPlatformSupabaseAdapter(db).persistRunBundle(bundle);
  return {
    snapshot,
    receipt: await new SpecSourceOrchestrationSupabaseAdapter(db).stage(productId, id),
  };
}
