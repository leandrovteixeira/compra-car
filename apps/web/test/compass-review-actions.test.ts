import { afterEach, expect, it, vi } from 'vitest';
const deps = vi.hoisted(() => ({
  authorize: vi.fn(async () => ({ profile: { id: '11111111-1111-4111-8111-111111111111' } })),
  client: vi.fn(async () => ({ trusted: true })),
  import: vi.fn(),
  decide: vi.fn(async () => ({ decision: 'ACCEPT' })),
}));
vi.mock('@/auth/authorization', () => ({ requireRole: deps.authorize }));
vi.mock('@/auth/review-client', () => ({ createReviewExecutionClient: deps.client }));
vi.mock('@compra-car/adapter-supabase', () => ({
  importCompassReview: deps.import,
  decideCompassReview: deps.decide,
}));
import {
  decideCompassReviewAction,
  importCompassReviewAction,
} from '../src/app/admin/agents/compass-review-actions';
afterEach(() => {
  vi.unstubAllEnvs();
  vi.clearAllMocks();
});
it('mantém toda persistência desligada quando a flag está false', async () => {
  vi.stubEnv('CANONICAL_SPEC_REVIEW_ENABLED', 'false');
  expect(await decideCompassReviewAction(new FormData())).toEqual({ status: 'disabled' });
  expect(await importCompassReviewAction('anything', [])).toEqual({ status: 'disabled' });
  expect(deps.client).not.toHaveBeenCalled();
  expect(deps.import).not.toHaveBeenCalled();
});
it('obtém o ator da sessão e ignora o ator enviado no formulário', async () => {
  vi.stubEnv('CANONICAL_SPEC_REVIEW_ENABLED', 'true');
  const form = new FormData();
  for (const [key, value] of Object.entries({
    caseId: '22222222-2222-4222-8222-222222222222',
    revision: '1',
    fingerprint: 'a'.repeat(64),
    idempotencyKey: 'review-test-001',
    decision: 'ACCEPT',
    reasonCode: 'NEW_COMMERCIAL_VARIANT',
    actorId: 'attacker-controlled',
  }))
    form.set(key, value);
  expect((await decideCompassReviewAction(form)).status).toBe('success');
  expect(deps.client).toHaveBeenCalledWith('11111111-1111-4111-8111-111111111111');
  const call: readonly unknown[] = deps.decide.mock.calls[0] ?? [];
  expect(call[1]).not.toHaveProperty('actorId');
});
