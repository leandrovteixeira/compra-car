'use server';

import { requireRole } from '@/auth/authorization';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { requestFipeInvestigation, readFipeInvestigation } from '@compra-car/adapter-supabase';

export async function investigateProductFipe(
  productId: string,
  code: string,
  officialReference?: string,
) {
  const { profile } = await requireRole('admin');
  if (!/^\d+$/.test(productId) || !/^\d{5,6}-\d$/.test(code.trim()) || code.length > 32)
    return { ok: false as const, message: 'Informe um código FIPE no formato 096018-7.' };
  if (officialReference && officialReference.length > 2000)
    return { ok: false as const, message: 'A referência deve ter até 2.000 caracteres.' };
  try {
    const receipt = await requestFipeInvestigation(createPrivilegedAdminClient(), {
      productId,
      code,
      actorId: profile.id,
      ...(officialReference?.trim() ? { officialReference: officialReference.trim() } : {}),
    });
    return { ok: true as const, requestId: receipt.requestId ?? receipt.jobId };
  } catch {
    return {
      ok: false as const,
      message: 'Não foi possível solicitar a investigação agora. Tente novamente.',
    };
  }
}

export async function productFipeInvestigationStatus(jobId: string) {
  const { profile } = await requireRole('admin');
  if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(jobId))
    throw new Error('FIPE_REQUEST_INVALID');
  return readFipeInvestigation(createPrivilegedAdminClient(), jobId, profile.id);
}
