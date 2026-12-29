import 'server-only';
import {
  ReviewArchiveSupabaseAdapter,
  ActionableReviewSupabaseAdapter,
} from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { reconciledReviewPresentation } from '@compra-car/core/agent-platform';

export async function loadReconciledReviewPresentation(id: string) {
  await requireFeatureIdentity23C('agents', 'write');
  const states = await new ActionableReviewSupabaseAdapter(createPrivilegedAdminClient()).resolve([
    { kind: 'FINDING', id },
  ]);
  return reconciledReviewPresentation(states.get('FINDING:' + id));
}

export async function loadReviewArchive(page = 1) {
  await requireFeatureIdentity23C('agents', 'write');
  return new ReviewArchiveSupabaseAdapter(createPrivilegedAdminClient()).history(page, 25);
}
export async function loadReviewOperationalState(id: string) {
  await requireFeatureIdentity23C('agents', 'write');
  return new ActionableReviewSupabaseAdapter(createPrivilegedAdminClient()).state('FINDING', id);
}
