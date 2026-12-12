import { randomUUID } from 'node:crypto';
import { reuseModelYearEvidence } from '@compra-car/core/agents';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import {
  AgentPlatformSupabaseAdapter,
  createLegacySupabaseClient,
  ModelYearReuseSupabaseAdapter,
} from '@compra-car/adapter-supabase';
import { currentAgentDiagnostics } from '@compra-car/adapter-openai';

export async function runModelYearReuseJob(
  jobId: string,
  env: Readonly<Record<string, string | undefined>>,
  preserveBundle: (bundle: AgentRunBundle) => Promise<void>,
): Promise<string> {
  const diagnostics = currentAgentDiagnostics();
  diagnostics?.stage('SOURCE_RESEARCH');
  const client = createLegacySupabaseClient({
    url: env.SUPABASE_URL!,
    serverKey: env.SUPABASE_SERVER_KEY!,
  });
  const snapshot = await new ModelYearReuseSupabaseAdapter(client).read(jobId);
  diagnostics?.stage('RESPONSE_PARSING');
  const bundle = reuseModelYearEvidence({
    ...snapshot,
    runId: randomUUID(),
    now: new Date().toISOString(),
  });
  diagnostics?.result(bundle.run.id, 'NOT_PERSISTED');
  diagnostics?.stage('PERSIST_RECEIPT');
  await preserveBundle(bundle);
  diagnostics?.stage('PERSIST_RESULT');
  diagnostics?.result(bundle.run.id, 'PERSISTING');
  await new AgentPlatformSupabaseAdapter(client).persistRunBundle(bundle);
  diagnostics?.result(bundle.run.id, 'PERSISTED');
  return bundle.run.id;
}
