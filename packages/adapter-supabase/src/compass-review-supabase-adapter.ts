import type { SupabaseClient } from '@supabase/supabase-js';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import { assertLegacyServerRuntime } from './client';

const row = (value: object) =>
  Object.fromEntries(
    Object.entries(value).map(([key, v]) => [
      key.replace(/[A-Z]/gu, (c) => '_' + c.toLowerCase()),
      v,
    ]),
  );

/** Trusted worker only. Never expose raw bundle ingestion as a browser action. */
export async function ingestTrustedCompassSource(client: SupabaseClient, bundle: AgentRunBundle) {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('s27_ingest_compass_source', {
    p_bundle: {
      run: row(bundle.run),
      findings: bundle.findings.map((e) => ({
        finding: row(e.finding),
        evidence: e.evidence.map(row),
      })),
    },
  });
  if (error || !data || typeof data.runId !== 'string')
    throw new Error('COMPASS_SOURCE_INGEST_REJECTED');
  return data as { runId: string; sourceHash: string };
}

export async function importCompassReview(
  client: SupabaseClient,
  sourceRunId: string,
  expected: readonly { scopeKey: string; revision: number; fingerprint: string | null }[],
) {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('s27_import_compass_review', {
    p_source_run: sourceRunId,
    p_expected: expected,
  });
  if (error || !Array.isArray(data)) throw new Error('COMPASS_REVIEW_IMPORT_REJECTED');
  return data as readonly { caseId: string; revision: number; fingerprint: string }[];
}

export async function decideCompassReview(
  client: SupabaseClient,
  command: {
    caseId: string;
    revision: number;
    fingerprint: string;
    idempotencyKey: string;
    decision: 'ACCEPT' | 'REJECT' | 'DEFER';
    reasonCode: 'NEW_COMMERCIAL_VARIANT' | 'SAME_LABEL_DISTINCT_POWERTRAIN';
  },
) {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('s27_decide_compass_review', {
    p_case: command.caseId,
    p_revision: command.revision,
    p_fingerprint: command.fingerprint,
    p_idempotency: command.idempotencyKey,
    p_decision: command.decision,
    p_reason: command.reasonCode,
  });
  if (error || !data || data.decision !== command.decision)
    throw new Error('COMPASS_REVIEW_DECISION_REJECTED');
  return data as { decision: typeof command.decision; mmvId: string | null; replayed: boolean };
}

export async function listPersistentCompassReviewCases(client: SupabaseClient) {
  assertLegacyServerRuntime();
  const result: {
    id: string;
    scopeKey: string;
    findingId: string;
    fingerprint: string;
    revision: number;
    status: 'WAITING' | 'APPROVED' | 'REJECTED' | 'POSTPONED';
    observedAt: string;
  }[] = [];
  for (let offset = 0; offset < 5000; offset += 500) {
    const { data, error } = await client
      .from('agent_review_cases')
      .select(
        'id,scope_key,source_ref,source_snapshot_fingerprint,revision,status,source_observed_at',
      )
      .like('scope_key', 's27-compass:%')
      .order('id')
      .range(offset, offset + 499);
    if (error || !data) throw new Error('COMPASS_REVIEW_QUEUE_UNAVAILABLE');
    for (const item of data) {
      const revision = Number(item.revision);
      if (!Number.isSafeInteger(revision) || revision < 1)
        throw new Error('COMPASS_REVIEW_VERSION_INVALID');
      result.push({
        id: item.id,
        scopeKey: item.scope_key,
        findingId: item.source_ref,
        fingerprint: item.source_snapshot_fingerprint,
        revision,
        status: item.status,
        observedAt: item.source_observed_at,
      });
    }
    if (data.length < 500) return result;
  }
  throw new Error('COMPASS_REVIEW_QUEUE_LIMIT');
}
