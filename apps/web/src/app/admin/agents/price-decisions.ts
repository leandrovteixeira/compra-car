'use server';
import { revalidatePath } from 'next/cache';
import { PriceFindingReviewSupabaseAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createMutableServerClient } from '@/auth/server-client';
export type PriceDecisionState = { status: 'idle' | 'success' | 'error'; message: string };
const value = (d: FormData, k: string) => {
  const v = d.get(k);
  return typeof v === 'string' ? v.trim() : '';
};
export async function reviewPriceFindingAction(
  _previous: PriceDecisionState,
  data: FormData,
): Promise<PriceDecisionState> {
  await requireFeatureIdentity23C('agents', 'write');
  if (process.env.APP_ENV !== 'qa')
    return { status: 'error', message: 'Decisão integrada disponível apenas em QA.' };
  const findingId = value(data, 'findingId'),
    fingerprint = value(data, 'fingerprint'),
    decision = value(data, 'decision'),
    expectedReviewId = value(data, 'expectedReviewId') || null,
    startsOn = value(data, 'startsOn') || null;
  if (
    !/^[a-f0-9-]{36}$/iu.test(findingId) ||
    !/^[a-f0-9]{64}$/u.test(fingerprint) ||
    (expectedReviewId !== null && !/^[a-f0-9-]{36}$/iu.test(expectedReviewId)) ||
    !['ACCEPT', 'REJECT', 'DEFER'].includes(decision)
  )
    return { status: 'error', message: 'Decisão inválida. Recarregue o detalhe.' };
  if (
    decision === 'ACCEPT' &&
    (!startsOn ||
      !/^\d{4}-\d{2}-\d{2}$/u.test(startsOn) ||
      !Number.isFinite(Date.parse(startsOn + 'T00:00:00Z')) ||
      new Date(startsOn + 'T00:00:00Z').toISOString().slice(0, 10) !== startsOn)
  )
    return {
      status: 'error',
      message: 'Informe a data de início da vigência para aprovar e publicar.',
    };
  const client = await createMutableServerClient();
  const { error } = await new PriceFindingReviewSupabaseAdapter(client).decide({
    findingId,
    fingerprint,
    expectedReviewId,
    decision,
    startsOn,
  });
  if (error) {
    const code = error.message?.match(/S28_PRICE_[A-Z_]+/u)?.[0];
    return {
      status: 'error',
      message:
        code === 'S28_PRICE_REVIEW_STALE' || code === 'S28_PRICE_CANONICAL_CHANGED'
          ? 'A revisão ou o preço canônico mudou. Recarregue antes de decidir.'
          : 'A decisão não foi aplicada. Verifique vínculo, vigência, permissões e preços já publicados.',
    };
  }
  revalidatePath('/admin/agents');
  revalidatePath('/admin/prices');
  return {
    status: 'success',
    message:
      decision === 'ACCEPT'
        ? 'Preço aprovado e publicado com auditoria na mesma operação.'
        : 'Decisão registrada. Nenhum preço foi publicado.',
  };
}
