import { expect, it, vi, afterEach } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { createAuthenticatedReviewClient } from '../src/authenticated-review-client';

afterEach(() => vi.unstubAllGlobals());
const actor = '11111111-1111-4111-8111-111111111111';
function session(token: string | null, verified: string | null = actor) {
  const getUser = vi.fn(async () => ({
    data: { user: verified ? { id: verified } : null },
    error: verified ? null : new Error('Rejected'),
  }));
  return {
    client: {
      auth: {
        getSession: async () => ({
          data: { session: token ? { access_token: token } : null },
          error: null,
        }),
        getUser,
      },
    } as unknown as SupabaseClient,
    getUser,
  };
}
it('encaminha o bearer original verificado sem trocar por service role', async () => {
  const source = session('original-user-token');
  const fetcher = vi.fn<typeof fetch>(
    async () =>
      new Response('{"ok":true}', { status: 200, headers: { 'Content-Type': 'application/json' } }),
  );
  vi.stubGlobal('fetch', fetcher);
  const client = await createAuthenticatedReviewClient(
    source.client,
    { url: 'http://127.0.0.1:54321', serverKey: 'server-only-key' },
    actor,
  );
  await client.rpc('s27_authenticated_spec_review', { p_case: actor });
  expect(source.getUser).toHaveBeenCalledWith('original-user-token');
  const headers = new Headers(fetcher.mock.calls[0]?.[1]?.headers);
  expect(headers.get('Authorization')).toBe('Bearer original-user-token');
  expect(headers.get('apikey')).toBe('server-only-key');
});
it('rejeita ausência de sessão antes de criar um executor', async () => {
  const source = session(null);
  await expect(
    createAuthenticatedReviewClient(
      source.client,
      { url: 'http://127.0.0.1', serverKey: 'key' },
      actor,
    ),
  ).rejects.toThrow('REVIEW_SESSION_REQUIRED');
  expect(source.getUser).not.toHaveBeenCalled();
});
it('rejeita token não verificado e substituição de ator', async () => {
  for (const verified of [null, '22222222-2222-4222-8222-222222222222']) {
    await expect(
      createAuthenticatedReviewClient(
        session('untrusted', verified).client,
        { url: 'http://127.0.0.1', serverKey: 'key' },
        actor,
      ),
    ).rejects.toThrow('REVIEW_ACTOR_MISMATCH');
  }
});
