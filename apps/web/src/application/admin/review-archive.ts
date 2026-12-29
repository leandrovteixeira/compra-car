import 'server-only';
import {
  ReviewArchiveSupabaseAdapter,
  ActionableReviewSupabaseAdapter,
} from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';

export async function loadReviewArchive(page = 1) {
  await requireFeatureIdentity23C('agents', 'write');
  return new ReviewArchiveSupabaseAdapter(createPrivilegedAdminClient()).history(page, 25);
}
export async function loadReviewOperationalState(id: string) {
  await requireFeatureIdentity23C('agents', 'write');
  return new ActionableReviewSupabaseAdapter(createPrivilegedAdminClient()).state('FINDING', id);
}
