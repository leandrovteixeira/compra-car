import type { LegacySupabaseClient } from './client';
import { CanonicalMmvSupabaseAdapter } from './canonical-mmv-supabase-adapter';
import { CanonicalModelYearSupabaseAdapter } from './canonical-model-year-supabase-adapter';
import type { ModelYearReuseSource } from '@compra-car/core/agents';

export class ModelYearReuseSupabaseAdapter {
  constructor(private readonly client: LegacySupabaseClient) {}
  async read(jobId: string) {
    const { data, error } = await this.client.rpc('qa_s28b_read_my_job', { p_job: jobId });
    if (error)
      throw new Error(
        error.code === '42501'
          ? 'MODEL_YEAR_CONTEXT_PERMISSION_DENIED'
          : 'MODEL_YEAR_CONTEXT_READ_FAILED',
      );
    if (
      !data ||
      typeof data.mmvId !== 'string' ||
      typeof data.evidenceVersion !== 'string' ||
      !Array.isArray(data.sources)
    )
      throw new Error('MODEL_YEAR_REUSE_NOT_CURRENT');
    const mmvs = await new CanonicalMmvSupabaseAdapter(this.client).listCanonicalMmvs({
      market: 'BR',
      brand: data.brand,
      status: 'ACTIVE',
    });
    const mmv = mmvs.find((m) => m.id === data.mmvId);
    if (!mmv) throw new Error('MODEL_YEAR_CANONICAL_MMV_REQUIRED');
    const knownYears = await new CanonicalModelYearSupabaseAdapter(this.client).listModelYears({
      mmvId: mmv.id,
    });
    return {
      mmv,
      knownYears,
      evidenceVersion: data.evidenceVersion as string,
      sources: data.sources as ModelYearReuseSource[],
    };
  }
  async reassess(jobId: string) {
    const { data, error } = await this.client.rpc('qa_s28b_reassess_completed_job', {
      p_job: jobId,
    });
    if (error) throw new Error('AGENT_DEPENDENCY_REASSESS_FAILED');
    return data;
  }
}
