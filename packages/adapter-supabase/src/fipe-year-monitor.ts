import type { LegacySupabaseClient } from './client';

export interface FipeYearMonitor {
  code: string;
  path: string;
  brand: string;
  label: string;
  latest: number;
}

export async function readFipeYearMonitor(client: LegacySupabaseClient, mid: string) {
  const { data, error } = await client.rpc('qa_s28l_fipe_monitor', { mid });
  if (error) throw new Error('FIPE_MONITOR_UNAVAILABLE');
  return data as FipeYearMonitor | null;
}

export async function recordFipeValuations(
  client: LegacySupabaseClient,
  rows: readonly Record<string, unknown>[],
) {
  if (!rows.length) return;
  const { error } = await client.from('agent_fipe_valuation_history').upsert([...rows], {
    onConflict: 'fipe_code,model_year,fuel_code,reference_year,reference_month,source_provider',
    ignoreDuplicates: true,
  });
  if (error) throw new Error('FIPE_VALUATION_PERSIST_FAILED');
}
