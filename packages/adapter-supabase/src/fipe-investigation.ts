import type { LegacySupabaseClient } from './client';

export async function requestFipeInvestigation(
  client: LegacySupabaseClient,
  input: {
    productId: string;
    code: string;
    actorId: string;
    officialReference?: string;
  },
): Promise<{ jobId: string; status: string }> {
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
  if (typeof receipt.jobId !== 'string' || typeof receipt.status !== 'string')
    throw new Error('FIPE_REQUEST_RECEIPT_INVALID');
  return { jobId: receipt.jobId, status: receipt.status };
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
