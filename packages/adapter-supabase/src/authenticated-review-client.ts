import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime, type LegacySupabaseClientConfig } from './client';

/** Keep the original Auth token. Never mint delegated service-role JWTs or copy claims. */
export async function createAuthenticatedReviewClient(
  session: SupabaseClient,
  config: LegacySupabaseClientConfig,
  expectedActorId: string,
): Promise<SupabaseClient> {
  assertLegacyServerRuntime();
  const { data: sessionData, error: sessionError } = await session.auth.getSession();
  const token = sessionData.session?.access_token;
  if (sessionError || !token) throw new Error('REVIEW_SESSION_REQUIRED');
  // Verify this exact token with Auth; getSession alone is not an identity check.
  const { data, error } = await session.auth.getUser(token);
  if (error || !data.user || data.user.id !== expectedActorId)
    throw new Error('REVIEW_ACTOR_MISMATCH');
  if (!config.url || !config.serverKey) throw new Error('REVIEW_SERVER_CONFIG_REQUIRED');
  // apikey stays server-side; PostgREST's effective role comes from the user bearer,
  // so direct table writes remain subject to authenticated grants/RLS.
  return createClient(config.url, config.serverKey, {
    global: { headers: { Authorization: 'Bearer ' + token } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}
