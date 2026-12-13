import type { SupabaseClient } from '@supabase/supabase-js';
import { assertAgentUuid, type AgentObject } from '@compra-car/core/agent-platform';
import { validateConnectorDefinition, type ClassifiedBrandSource } from '@compra-car/core/agents';
import { BrandConnectorSupabaseAdapter } from './brand-connector-supabase-adapter';

export class BrandMmvHandoffSupabaseAdapter {
  constructor(private readonly client: SupabaseClient) {}

  async knownAmbiguities(fingerprints: readonly string[]): Promise<ReadonlySet<string>> {
    if (!fingerprints.length) return new Set();
    const { data, error } = await this.client
      .from('agent_findings')
      .select('fingerprint')
      .eq('finding_type', 'AMBIGUOUS_MMV')
      .in('fingerprint', [...new Set(fingerprints)].slice(0, 100));
    if (error) throw Error('MMV_HANDOFF_AMBIGUITY_READ_FAILED');
    return new Set((data ?? []).map((row) => String(row.fingerprint)));
  }

  async context(jobId: string, kind: 'BRAND_CONNECTOR' | 'MMV_DISCOVERY') {
    assertAgentUuid(jobId);
    const { data: job, error } = await this.client
      .from('agent_jobs')
      .select('id,job_type,status,market,brand,input,created_by,claimed_at,created_at')
      .eq('id', jobId)
      .single();
    if (
      error ||
      !job ||
      job.status !== 'RUNNING' ||
      job.job_type !== kind ||
      job.market !== 'BR' ||
      job.brand !== 'Ford' ||
      job.input?.provider !== 'classified-sources' ||
      !job.claimed_at
    )
      throw Error('MMV_HANDOFF_JOB_NOT_CURRENT');
    const sourceRunId =
      kind === 'BRAND_CONNECTOR'
        ? job.input.brandIdentitySourceRunId
        : job.input.classifiedBrandRunId;
    assertAgentUuid(sourceRunId);
    const { data: run, error: runError } = await this.client
      .from('agent_runs')
      .select('id,agent_type,status,market,brand,input,summary')
      .eq('id', sourceRunId)
      .single();
    if (
      runError ||
      !run ||
      run.agent_type !== 'BRAND_CONNECTOR' ||
      run.status !== 'COMPLETED' ||
      run.brand !== job.brand ||
      run.market !== job.market
    )
      throw Error('MMV_HANDOFF_PARENT_NOT_CURRENT');
    const connector = await new BrandConnectorSupabaseAdapter(this.client).getActiveConnector(
      job.brand,
      job.market,
    );
    if (
      !connector ||
      connector.allowedDomains.some((d) => !['ford.com.br', 'www.ford.com.br'].includes(d))
    )
      throw Error('MMV_HANDOFF_OFFICIAL_CONNECTOR_REQUIRED');
    if (kind === 'MMV_DISCOVERY') {
      if (
        run.input.classificationRevision !== 'FORD_LITERAL_IDENTITY_V1' ||
        run.input.classificationFingerprint !== job.input.s28Planner?.evidenceVersion ||
        !Array.isArray(run.input.classifiedSources)
      )
        throw Error('MMV_HANDOFF_EVIDENCE_STALE');
      assertAgentUuid(run.input.sourceFindingId);
      return {
        job,
        run,
        connector,
        sources: [] as { type: string; url: string; priority: number }[],
        sourceFindingId: String(run.input.sourceFindingId),
        classifiedSources: run.input.classifiedSources as ClassifiedBrandSource[],
      };
    }
    const { data: findings, error: findingError } = await this.client
      .from('agent_findings')
      .select('id,proposal')
      .eq('run_id', run.id)
      .in('finding_type', ['NEW_BRAND_CONNECTOR', 'CONNECTOR_DRIFT', 'CONNECTOR_HEALTHY']);
    if (findingError || findings?.length !== 1) throw Error('MMV_HANDOFF_SOURCE_FINDING_REQUIRED');
    const definition = validateConnectorDefinition(findings[0]!.proposal);
    if (
      definition.brand !== job.brand ||
      definition.market !== job.market ||
      definition.allowedDomains.some((d) => !connector.allowedDomains.includes(d))
    )
      throw Error('MMV_HANDOFF_SENSITIVE_CONNECTOR_CHANGE');
    return {
      job,
      run,
      connector,
      sources: definition.sourceEntries,
      sourceFindingId: findings[0]!.id as string,
      classifiedSources: [] as ClassifiedBrandSource[],
    };
  }

  async latestSnapshot(url: string) {
    const { data, error } = await this.client
      .from('agent_source_snapshots')
      .select('id,http_status,content_sha256,normalized_sha256')
      .eq('market', 'BR')
      .eq('source_url', url)
      .order('observed_at', { ascending: false })
      .limit(1)
      .maybeSingle();
    if (error) throw Error('MMV_HANDOFF_SNAPSHOT_READ_FAILED');
    return data;
  }

  async snapshot(input: {
    url: string;
    type: string;
    httpStatus: number;
    sha256: string | null;
    normalizedSha256: string | null;
    bytes: number | null;
    brandIdentityId: string | null;
  }) {
    const { data, error } = await this.client
      .from('agent_source_snapshots')
      .insert({
        market: 'BR',
        brand: 'Ford',
        brand_identity_id: input.brandIdentityId,
        source_url: input.url,
        source_type: input.type,
        http_status: input.httpStatus,
        content_sha256: input.sha256,
        normalized_sha256: input.normalizedSha256,
        content_length: input.bytes,
      })
      .select('id')
      .single();
    if (error || !data) throw Error('MMV_HANDOFF_SNAPSHOT_WRITE_FAILED');
    return String(data.id);
  }

  async preserveJob(jobId: string, claimedAt: string, input: AgentObject) {
    const { data, error } = await this.client
      .from('agent_jobs')
      .update({ input })
      .eq('id', jobId)
      .eq('status', 'RUNNING')
      .eq('claimed_at', claimedAt)
      .select('id');
    if (error || data?.length !== 1) throw Error('MMV_HANDOFF_RECEIPT_WRITE_FAILED');
  }
}
