import 'server-only';
import { createAuthenticatedReviewClient } from '@compra-car/adapter-supabase';
import { createReadOnlyServerClient } from './server-client';

export async function createReviewExecutionClient(actorId: string) {
  return createAuthenticatedReviewClient(
    await createReadOnlyServerClient(),
    {
      url: process.env.SUPABASE_URL ?? '',
      serverKey: process.env.SUPABASE_SERVER_KEY ?? '',
    },
    actorId,
  );
}
