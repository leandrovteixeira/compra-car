import type { LegacySupabaseClient } from './client';

export function fipeInvestigationRepository(client: LegacySupabaseClient) {
  return {
    async target(mmvId: string) {
      const { data, error } = await client
        .from('catalog_mmvs')
        .select('id,brand,model,official_version_label')
        .eq('id', mmvId)
        .eq('market', 'BR')
        .eq('status', 'ACTIVE')
        .single();
      if (error || !data) throw new Error('FIPE_TARGET_INVALID');
      return data as {
        id: string;
        brand: string;
        model: string;
        official_version_label: string | null;
      };
    },
    async modelYears(mmvId: string) {
      const { data, error } = await client
        .from('catalog_mmv_model_years')
        .select('model_year')
        .eq('mmv_id', mmvId)
        .eq('status', 'ACTIVE');
      if (error) throw new Error('FIPE_MMV_YEARS_UNAVAILABLE');
      return (data ?? []).map((y) => Number(y.model_year));
    },
    async stageCandidate(candidate: Record<string, unknown>) {
      const { error } = await client
        .from('agent_fipe_mapping_candidates')
        .upsert(candidate, { onConflict: 'mmv_id,fipe_code,provider', ignoreDuplicates: true });
      if (error) throw new Error('FIPE_CANDIDATE_PERSIST_FAILED');
    },
  };
}

export async function requestFipeInvestigation(
  client: LegacySupabaseClient,
  input: {
    productId: string;
    code: string;
    actorId: string;
    officialReference?: string;
  },
): Promise<{ jobId: string | null; requestId: string; status: string }> {
  const { data, error } = await client.rpc(
    input.officialReference ? 'qa_request_fipe_with_reference' : 'qa_request_fipe_investigation',
    {
      p_product: input.productId,
      p_code: input.code,
      p_actor: input.actorId,
      ...(input.officialReference ? { p_reference: input.officialReference } : {}),
    },
  );
  if (error || !data || typeof data !== 'object' || Array.isArray(data))
    throw new Error('FIPE_REQUEST_FAILED');
  const receipt = data as Record<string, unknown>;
  const reference = typeof receipt.requestId === 'string' ? receipt.requestId : receipt.jobId;
  if (
    typeof reference !== 'string' ||
    (receipt.jobId !== null && typeof receipt.jobId !== 'string') ||
    typeof receipt.status !== 'string'
  )
    throw new Error('FIPE_REQUEST_RECEIPT_INVALID');
  return { jobId: receipt.jobId as string | null, requestId: reference, status: receipt.status };
}

export async function readFipeInvestigation(
  client: LegacySupabaseClient,
  jobId: string,
  actorId: string,
) {
  const { data, error } = await client.rpc('qa_read_fipe_investigation', {
    p_job: jobId,
    p_actor: actorId,
  });
  if (error || !data || typeof data !== 'object' || Array.isArray(data))
    throw new Error('FIPE_REQUEST_UNAVAILABLE');
  return data as { status: string; outcome: string | null; reason: string | null };
}
