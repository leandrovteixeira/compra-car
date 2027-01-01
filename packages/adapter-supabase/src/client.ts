import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import {
  configuredPlannerAuthority,
  plannerAuthorityHeaders,
  plannerExecutionHeaders,
  type PlannerAuthorityToken,
} from '@compra-car/core/planner-authority';

import { LegacyAdapterConfigurationError, LegacyAdapterServerOnlyError } from './errors';

export type LegacySupabaseClient = SupabaseClient;
let qaBootAuthority: PlannerAuthorityToken | undefined;

export interface LegacySupabaseClientConfig {
  readonly url: string;
  readonly serverKey: string;
  readonly authority?: PlannerAuthorityToken;
}

export function assertLegacyServerRuntime(): void {
  if (typeof window !== 'undefined') {
    throw new LegacyAdapterServerOnlyError(
      'O LegacySupabaseAdapter só pode ser criado em runtime de servidor.',
    );
  }
}

function requiredSecret(value: string | undefined, name: string): string {
  if (!value?.trim()) {
    throw new LegacyAdapterConfigurationError(`Variável de ambiente obrigatória ausente: ${name}.`);
  }

  return value.trim();
}

export function createLegacySupabaseClient(config: LegacySupabaseClientConfig): SupabaseClient {
  assertLegacyServerRuntime();

  const url = requiredSecret(config.url, 'SUPABASE_URL');
  const serverKey = requiredSecret(config.serverKey, 'SUPABASE_SERVER_KEY');

  return createClient(url, serverKey, {
    ...(url.replace(/\/$/u, '') === 'https://shfsjyjxmgwnlexmdkcs.supabase.co'
      ? {
          global: {
            fetch: (input, init) => {
              const headers = new Headers(input instanceof Request ? input.headers : undefined);
              new Headers(init?.headers).forEach((value, key) => headers.set(key, value));
              const target = new URL(input instanceof Request ? input.url : String(input));
              if (target.origin === 'https://shfsjyjxmgwnlexmdkcs.supabase.co')
                for (const [key, value] of Object.entries(plannerExecutionHeaders()))
                  headers.set(key, value);
              return fetch(input, { ...init, headers });
            },
            headers: plannerAuthorityHeaders(
              config.authority ??
                (qaBootAuthority ??= configuredPlannerAuthority(
                  process.env.BOOTSY_PLANNER_AUTHORITY,
                  process.env.BOOTSY_PLANNER_EPOCH,
                  process.env.BOOTSY_PLANNER_REQUIRE_EXPLICIT === 'true',
                )),
            ),
          },
        }
      : {}),
    auth: {
      autoRefreshToken: false,
      detectSessionInUrl: false,
      persistSession: false,
    },
  });
}

export function createLegacySupabaseClientFromEnv(): SupabaseClient {
  return createLegacySupabaseClient({
    url: process.env.SUPABASE_URL ?? '',
    serverKey: process.env.SUPABASE_SERVER_KEY ?? '',
  });
}
