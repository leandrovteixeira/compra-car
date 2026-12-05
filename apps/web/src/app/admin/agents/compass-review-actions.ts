'use server';
import { decideCompassReview, importCompassReview } from '@compra-car/adapter-supabase';
import { requireRole } from '@/auth/authorization';
import { createReviewExecutionClient } from '@/auth/review-client';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** IDs and optimistic versions only. No client-supplied source evidence or actor. */
export async function importCompassReviewAction(
  sourceRunId: string,
  expected: {
    scopeKey: string;
    revision: number;
    fingerprint: string | null;
  }[],
) {
  const { profile } = await requireRole('admin');
  if (process.env.CANONICAL_SPEC_REVIEW_ENABLED !== 'true') return { status: 'disabled' as const };
  if (!uuid.test(sourceRunId) || !Array.isArray(expected) || expected.length !== 5)
    return { status: 'invalid' as const };
  try {
    const cases = await importCompassReview(
      await createReviewExecutionClient(profile.id),
      sourceRunId,
      expected,
    );
    return { status: 'success' as const, cases };
  } catch {
    return { status: 'unconfirmed' as const };
  }
}

export async function decideCompassReviewAction(form: FormData) {
  const { profile } = await requireRole('admin');
  if (process.env.CANONICAL_SPEC_REVIEW_ENABLED !== 'true') return { status: 'disabled' as const };
  const text = (key: string) => (typeof form.get(key) === 'string' ? String(form.get(key)) : '');
  const caseId = text('caseId'),
    revision = Number(text('revision')),
    fingerprint = text('fingerprint');
  const idempotencyKey = text('idempotencyKey'),
    decision = text('decision'),
    reasonCode = text('reasonCode');
  if (
    !uuid.test(caseId) ||
    !Number.isSafeInteger(revision) ||
    revision < 1 ||
    !/^[a-f0-9]{64}$/.test(fingerprint) ||
    !/^[a-z0-9_-]{6,160}$/i.test(idempotencyKey) ||
    !['ACCEPT', 'REJECT', 'DEFER'].includes(decision) ||
    !['NEW_COMMERCIAL_VARIANT', 'SAME_LABEL_DISTINCT_POWERTRAIN'].includes(reasonCode)
  )
    return { status: 'invalid' as const };
  try {
    const receipt = await decideCompassReview(await createReviewExecutionClient(profile.id), {
      caseId,
      revision,
      fingerprint,
      idempotencyKey,
      decision: decision as 'ACCEPT' | 'REJECT' | 'DEFER',
      reasonCode: reasonCode as 'NEW_COMMERCIAL_VARIANT' | 'SAME_LABEL_DISTINCT_POWERTRAIN',
    });
    return { status: 'success' as const, receipt };
  } catch {
    return { status: 'unconfirmed' as const };
  }
}

export async function decideCompassReviewFormAction(
  _state: { status: 'idle' | 'success' | 'error'; message: string },
  form: FormData,
): Promise<{ status: 'idle' | 'success' | 'error'; message: string }> {
  const result = await decideCompassReviewAction(form);
  return result.status === 'success'
    ? { status: 'success', message: 'Decisão individual registrada.' }
    : {
        status: 'error',
        message:
          result.status === 'disabled'
            ? 'Revisão ainda indisponível.'
            : 'Não foi possível confirmar a decisão. Recarregue o caso.',
      };
}
