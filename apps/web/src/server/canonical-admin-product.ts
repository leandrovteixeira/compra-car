import 'server-only';
import { CanonicalAdministrativeVehicleSupabaseAdapter } from '@compra-car/adapter-supabase';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { mmvUuid } from '@/application/admin/mmv-resolution-request';

export function canonicalAdminProductRepository(actorId: string, form: FormData) {
  const commandId = form.get('canonicalCommandId');
  const targetId = form.get('canonicalTargetId');
  if (!mmvUuid(commandId) || (targetId && !mmvUuid(targetId)))
    throw new Error('CANONICAL_FORM_REQUIRED');
  return new CanonicalAdministrativeVehicleSupabaseAdapter(createPrivilegedAdminClient(), actorId, {
    commandId,
    contextToken: String(form.get('canonicalContextToken') ?? ''),
    confirmedNew: form.get('canonicalConfirmed') === 'true',
    targetId: mmvUuid(targetId) ? targetId : null,
  });
}
