import type { SupabaseClient } from '@supabase/supabase-js';

interface PageResult {
  data: unknown[] | null;
  error: unknown;
}
async function allPages(read: (from: number, to: number) => PromiseLike<PageResult>) {
  const rows: unknown[] = [];
  for (;;) {
    const page = await read(rows.length, rows.length + 499);
    if (page.error) return { data: rows, error: page.error };
    rows.push(...(page.data ?? []));
    if (!page.data || page.data.length < 500) return { data: rows, error: null };
    if (rows.length >= 100_000) throw Error('SELLER_SCORE_COVERAGE_BOUND_EXCEEDED');
  }
}

/** A server page cap must not silently remove the benchmark maximum or a specification. */
export function readSellerScoreCategories(
  client: SupabaseClient,
  productIds: readonly number[],
  categories: readonly string[],
) {
  return allPages((from, to) =>
    client
      .from('vw_product_value_by_category')
      .select('product_id,category,perceived_value')
      .in('product_id', [...productIds])
      .in('category', [...categories])
      .order('product_id')
      .order('category')
      .range(from, to),
  );
}

export function readSellerScoreSpecifications(
  client: SupabaseClient,
  productIds: readonly number[],
  specIds: readonly number[],
) {
  return allPages((from, to) =>
    client
      .from('product_specs')
      .select('product_id,equipment_id,value,is_present')
      .in('product_id', [...productIds])
      .in('equipment_id', [...specIds])
      .order('product_id')
      .order('equipment_id')
      .range(from, to),
  );
}
