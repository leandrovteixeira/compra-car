import type { SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime } from './client';

export type CanonicalSpecReviewAction = 'LINK' | 'LEARN' | 'BOTH' | 'REJECT';
export interface CanonicalSpecReviewCommand {
  caseId: string;
  revision: number;
  fingerprint: string;
  actorId: string;
  idempotencyKey: string;
  action: CanonicalSpecReviewAction;
  linkSelection?: string;
  aliasSelection?: string;
  note?: string;
}
export interface CanonicalSpecReviewReceipt {
  id: string;
  status: 'APPROVED' | 'REJECTED';
  replayed: boolean;
}

export async function commitCanonicalSpecReview(
  client: SupabaseClient,
  command: CanonicalSpecReviewCommand,
): Promise<CanonicalSpecReviewReceipt> {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('s27_commit_spec_review', {
    p_case: command.caseId,
    p_revision: command.revision,
    p_fingerprint: command.fingerprint,
    p_actor: command.actorId,
    p_idempotency: command.idempotencyKey,
    p_action: command.action,
    p_link: command.linkSelection ?? null,
    p_alias: command.aliasSelection ?? null,
    p_note: command.note ?? null,
  });
  if (error) throw new Error('SPEC_REVIEW_TRANSACTION_REJECTED');
  const receipt = data as Partial<CanonicalSpecReviewReceipt> | null;
  if (
    !receipt ||
    typeof receipt.id !== 'string' ||
    typeof receipt.replayed !== 'boolean' ||
    receipt.status !== (command.action === 'REJECT' ? 'REJECTED' : 'APPROVED')
  )
    throw new Error('SPEC_REVIEW_RECEIPT_INVALID');
  return { id: receipt.id, status: receipt.status, replayed: receipt.replayed };
}

export async function materializeCanonicalSpecReview(
  client: SupabaseClient,
  sourceRunId: string,
  actorId: string,
) {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('s27_materialize_spec_cases', {
    p_source_run: sourceRunId,
    p_actor: actorId,
  });
  const receipt = data as {
    runId: string | null;
    created: number;
    revised: number;
    unchanged: number;
  } | null;
  if (
    error ||
    !receipt ||
    ![receipt.created, receipt.revised, receipt.unchanged].every(
      (n) => Number.isSafeInteger(n) && n >= 0,
    )
  )
    throw new Error('SPEC_REVIEW_MATERIALIZATION_REJECTED');
  return receipt;
}
