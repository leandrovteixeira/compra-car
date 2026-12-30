import type { SupabaseClient } from '@supabase/supabase-js';
import { assertLegacyServerRuntime } from './client';

export interface AutonomyProductCoverage {
  id: number;
  brand: string;
  model: string;
  version: string;
  model_year: number;
  mm: boolean;
  mmv: boolean;
  fipe: boolean;
  my: boolean;
  published_price: boolean;
  current_price: boolean;
  spec_values: number;
  spec_coverage: {
    status: string;
    reason: string | null;
    confirmed: number;
    pending: number;
    inherited: number;
  } | null;
  identity_retry_at: string | null;
  identity_outcome: string | null;
  scheduled_reassessment_at: string | null;
}
export interface AutonomyCoverage {
  revision: 'AUTONOMY_COVERAGE_V1';
  policyVersion: number;
  observedAt: string;
  total: number;
  truncated: boolean;
  products: AutonomyProductCoverage[];
}
export async function readAutonomyCoverage(client: SupabaseClient): Promise<AutonomyCoverage> {
  assertLegacyServerRuntime();
  const { data, error } = await client.rpc('qa_autonomy_coverage');
  if (error || data?.revision !== 'AUTONOMY_COVERAGE_V1' || !Array.isArray(data.products))
    throw Error('AUTONOMY_COVERAGE_UNAVAILABLE');
  return data as AutonomyCoverage;
}
