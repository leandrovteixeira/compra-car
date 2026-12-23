import type { MsrpReference } from '@compra-car/core';
import type { SupabaseClient } from '@supabase/supabase-js';

export const msrpColumns =
  'id,product_id,amount,currency_code,starts_on,ends_on,price_status,source,last_observed_at,commercial_terms';
export interface MsrpRow {
  id: number;
  product_id: number;
  amount: number | string;
  currency_code: 'BRL';
  starts_on: string;
  ends_on: string | null;
  price_status: 'CURRENT' | 'LAST_KNOWN';
  source: string | null;
  last_observed_at: string | null;
  commercial_terms: string | null;
}
export function msrpReference(row?: MsrpRow): MsrpReference {
  const priceStatus = row?.price_status ?? 'UNAVAILABLE';
  return {
    amount: row ? Number(row.amount) : null,
    currency: row?.currency_code ?? null,
    source: row?.source ?? null,
    effectiveStartsOn: row?.starts_on ?? null,
    effectiveEndsOn: row?.ends_on ?? null,
    lastObservedAt: row?.last_observed_at ?? null,
    commercialTerms: row?.commercial_terms ?? null,
    priceStatus,
    isCurrent: priceStatus === 'CURRENT',
    isLastKnown: priceStatus === 'LAST_KNOWN',
  };
}

export async function readMsrpReferences(client: SupabaseClient) {
  const data: MsrpRow[] = [];
  for (;;) {
    const page = await client
      .from('vw_current_product_public_prices')
      .select(msrpColumns)
      .order('product_id')
      .range(data.length, data.length + 499);
    if (page.error) return { data, error: page.error };
    data.push(...((page.data ?? []) as MsrpRow[]));
    if (!page.data || page.data.length < 500) return { data, error: null };
  }
}
