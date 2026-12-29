import 'server-only';
import { ActionableReviewSupabaseAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';

export async function loadReviewInvestigations(page = 1) {
  await requireFeatureIdentity23C('agents', 'write');
  return new ActionableReviewSupabaseAdapter(createPrivilegedAdminClient()).investigations(page);
}
export async function loadCompletedReviewDecisions(page = 1) {
  await requireFeatureIdentity23C('agents', 'write');
  return new ActionableReviewSupabaseAdapter(createPrivilegedAdminClient()).decisions(page);
}
