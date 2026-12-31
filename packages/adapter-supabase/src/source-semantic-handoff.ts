import type { SupabaseClient } from '@supabase/supabase-js';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import type { SourceDocument } from '@compra-car/core/agents';
import type { CommercialIdentityHistory } from '@compra-car/core/agents';

export type SemanticJobContext = {
  job: {
    id: string;
    job_type: 'BRAND_CONNECTOR' | 'MMV_DISCOVERY';
    brand: string;
    market: string;
    claimed_at: string;
    created_at: string;
    created_by: string;
    input: Record<string, unknown>;
  };
  evidence: {
    eventId: string;
    sourceUrl: string;
    sourceType: string;
    snapshotId: string;
    contentSha256: string;
    observedAt: string;
    document: SourceDocument;
  };
};
export class SourceSemanticHandoffAdapter {
  constructor(private readonly db: SupabaseClient) {}
  async identityHistory(
    brand: string,
    market: string,
  ): Promise<readonly CommercialIdentityHistory[]> {
    const { data, error } = await this.db.rpc('qa_source_identity_history', {
      p_brand: brand,
      p_market: market,
    });
    if (error || !Array.isArray(data)) throw Error('SOURCE_IDENTITY_HISTORY_READ_FAILED');
    return data as CommercialIdentityHistory[];
  }
  async context(id: string, claimed: string): Promise<SemanticJobContext> {
    const { data, error } = await this.db.rpc('qa_s28g_context', { p_job: id, p_claimed: claimed });
    if (error || !data?.job || !data?.evidence) throw Error('SEMANTIC_JOB_CONTEXT_FAILED');
    return data as SemanticJobContext;
  }
  async knownFindings(fingerprints: readonly string[]) {
    if (!fingerprints.length) return new Set<string>();
    const { data, error } = await this.db
      .from('agent_findings')
      .select('fingerprint')
      .in('fingerprint', [...fingerprints]);
    if (error) throw Error('SEMANTIC_FINDING_READ_FAILED');
    return new Set((data ?? []).map((r) => String(r.fingerprint)));
  }
  async preserve(context: SemanticJobContext, bundle: AgentRunBundle) {
    const { data, error } = await this.db
      .from('agent_jobs')
      .update({ input: { ...context.job.input, semanticBundle: bundle } })
      .eq('id', context.job.id)
      .eq('status', 'RUNNING')
      .eq('claimed_at', context.job.claimed_at)
      .select('id');
    if (error || data?.length !== 1) throw Error('SEMANTIC_RECEIPT_WRITE_FAILED');
  }
}
