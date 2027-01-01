import { ReviewArchiveSupabaseAdapter } from '@compra-car/adapter-supabase';
import 'server-only';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';

export type FipeReviewItem = {
  id: string;
  brand: string;
  model: string;
  version: string | null;
  fipeCode: string;
  fipeLabel: string;
  confidence: number;
  decision: string;
  sourceUrl: string;
  dependencyState: string;
  createdAt: string;
};
export async function loadFipeReviewItems(): Promise<FipeReviewItem[]> {
  await requireFeatureIdentity23C('agents', 'write');
  const client = createPrivilegedAdminClient();
  const data = await new ReviewArchiveSupabaseAdapter(client).listActiveFipeCandidates();
  if (!data.length) return [];
  const ids = [...new Set(data.map((item) => item.mmv_id))];
  const [mmvs, deps] = await Promise.all([
    client.from('catalog_mmvs').select('id,brand,model,official_version_label').in('id', ids),
    client
      .from('agent_dependency_nodes')
      .select('node_key,state')
      .in(
        'node_key',
        data.map((item) => 'fipe-candidate:' + item.id),
      ),
  ]);
  if (mmvs.error || !mmvs.data || deps.error || !deps.data)
    throw new Error('FIPE_REVIEW_DEPENDENCIES_UNAVAILABLE');
  const byMmv = new Map(mmvs.data.map((m) => [m.id, m]));
  const byDependency = new Map(deps.data.map((n) => [n.node_key, n.state]));
  // Collapse repeated observations of the exact same MMV/FIPE code, keeping
  // the ready candidate. Distinct codes are still shown for operator resolution.
  const projected = data.flatMap((item) => {
    const mmv = byMmv.get(item.mmv_id);
    if (!mmv) return [];
    return [
      {
        mmvId: item.mmv_id,
        id: item.id,
        brand: mmv.brand,
        model: mmv.model,
        version: mmv.official_version_label,
        fipeCode: item.fipe_code,
        fipeLabel: item.fipe_model_label,
        confidence: Number(item.match_confidence),
        decision: item.decision,
        sourceUrl: item.source_url,
        createdAt: item.created_at,
        dependencyState: byDependency.get('fipe-candidate:' + item.id) ?? 'BLOCKED',
      },
    ];
  });
  const rank = (state: string) =>
    state === 'READY' || state === 'APPLIED' ? 2 : state === 'BLOCKED' ? 1 : 0;
  const unique = new Map<string, (typeof projected)[number]>();
  for (const item of projected) {
    const key = JSON.stringify([item.mmvId, item.fipeCode]);
    const existing = unique.get(key);
    if (
      !existing ||
      rank(item.dependencyState) > rank(existing.dependencyState) ||
      (rank(item.dependencyState) === rank(existing.dependencyState) &&
        (item.confidence > existing.confidence ||
          (item.confidence === existing.confidence && item.createdAt > existing.createdAt)))
    )
      unique.set(key, item);
  }
  return [...unique.values()].map(({ mmvId, ...item }) => {
    void mmvId;
    return item;
  });
}
