'use server';

import {
  commitCanonicalSpecReview,
  materializeCanonicalSpecReview,
  type CanonicalSpecReviewAction,
} from '@compra-car/adapter-supabase';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { requireRole } from '@/auth/authorization';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const actionMap = {
  Vincular: 'LINK',
  Aprender: 'LEARN',
  Ambos: 'BOTH',
  Rejeitar: 'REJECT',
} as const;

export async function commitSpecReviewAction(form: FormData) {
  const { profile } = await requireRole('admin');
  if (process.env.CANONICAL_SPEC_REVIEW_ENABLED !== 'true') return { status: 'disabled' as const };

  function field(key: string) {
    const value = form.get(key);
    return typeof value === 'string' ? value : '';
  }
  const caseId = field('caseId');
  const revision = Number(field('revision'));
  const fingerprint = field('fingerprint');
  const idempotencyKey = field('idempotencyKey');
  const label = field('action');
  const action: CanonicalSpecReviewAction | undefined = Object.hasOwn(actionMap, label)
    ? actionMap[label as keyof typeof actionMap]
    : undefined;
  const linkSelection = field('linkSelection') || undefined;
  const aliasSelection = field('aliasSelection') || undefined;
  const note = field('note');
  if (
    !uuid.test(caseId) ||
    !Number.isSafeInteger(revision) ||
    revision < 1 ||
    !fingerprint.trim() ||
    fingerprint.length > 256 ||
    !action ||
    !/^[a-z0-9_-]{6,160}$/i.test(idempotencyKey) ||
    (linkSelection && !/^[a-z0-9_-]{1,128}$/i.test(linkSelection)) ||
    (aliasSelection && !/^[a-z0-9_-]{1,128}$/i.test(aliasSelection)) ||
    (action === 'LINK' || action === 'BOTH') !== Boolean(linkSelection) ||
    (action === 'LEARN' || action === 'BOTH') !== Boolean(aliasSelection) ||
    note.length > 4000
  )
    return { status: 'invalid' as const };
  try {
    const receipt = await commitCanonicalSpecReview(createPrivilegedAdminClient(), {
      caseId,
      revision,
      fingerprint,
      idempotencyKey,
      action,
      linkSelection,
      aliasSelection,
      note,
      actorId: profile.id,
    });
    return { status: 'success' as const, receipt };
  } catch {
    // The caller can retry the same idempotency key after an uncertain transport result.
    return { status: 'unconfirmed' as const };
  }
}

export async function materializeSpecReviewAction(sourceRunId: string) {
  const { profile } = await requireRole('admin');
  if (process.env.CANONICAL_SPEC_REVIEW_ENABLED !== 'true') return { status: 'disabled' as const };
  if (typeof sourceRunId !== 'string' || !uuid.test(sourceRunId))
    return { status: 'invalid' as const };
  try {
    const receipt = await materializeCanonicalSpecReview(
      createPrivilegedAdminClient(),
      sourceRunId,
      profile.id,
    );
    return { status: 'success' as const, receipt };
  } catch {
    return { status: 'unconfirmed' as const };
  }
}
