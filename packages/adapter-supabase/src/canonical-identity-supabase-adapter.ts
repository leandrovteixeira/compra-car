import type { AdministrativeVehicleInput } from '@compra-car/core';
import type { MmvResolutionIdentity, MmvResolutionSearch } from '@compra-car/contracts';
import type { LegacySupabaseClient } from './client';
import { assertLegacyServerRuntime } from './client';
import { LegacySupabaseAdapter } from './legacy-supabase-adapter';
import { MmvResolutionError } from './mmv-resolution-supabase-adapter';

export interface CanonicalProductIntent {
  readonly commandId: string;
  readonly contextToken: string;
  readonly confirmedNew: boolean;
  readonly targetId: string | null;
}
export class CanonicalIdentitySupabaseAdapter {
  constructor(private readonly db: LegacySupabaseClient) {
    assertLegacyServerRuntime();
  }
  private async rpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await this.db.rpc(name, args);
    if (error || data == null)
      throw new MmvResolutionError(
        error?.message?.match(/\bMMV_[A-Z_]+\b/u)?.[0] ?? 'MMV_REQUEST_FAILED',
      );
    return data as T;
  }
  search(identity: MmvResolutionIdentity, query = '') {
    return this.rpc<MmvResolutionSearch>('qa_canonical_identity_search', {
      p_identity: identity,
      p_query: query,
    });
  }
  register(identity: MmvResolutionIdentity, actorId: string, commandId: string) {
    return this.rpc<{
      identityLevel: 'MM' | 'MMV';
      modelId: string;
      mmvId: string | null;
      replayed?: boolean;
    }>('qa_register_incremental_identity', {
      p_identity: identity,
      p_actor: actorId,
      p_command: commandId,
    });
  }
  productContext(productId: string, actorId: string) {
    return this.rpc<{
      contextToken: string;
      mmvId: string | null;
      product: { brand: string; model: string; version: string; modelYear: number };
    }>('qa_canonical_product_context', { p_product: productId, p_actor: actorId });
  }
  save(
    productId: string | null,
    actorId: string,
    input: AdministrativeVehicleInput,
    intent: CanonicalProductIntent,
  ) {
    return this.rpc<{
      status: 'created' | 'updated' | 'duplicate' | 'not_found';
      productId: string;
      mmvId: string | null;
    }>('qa_canonical_product_save', {
      p_product: productId,
      p_actor: actorId,
      p_input: input,
      p_token: intent.contextToken,
      p_command: intent.commandId,
      p_confirmed: intent.confirmedNew,
      p_target: intent.targetId,
    });
  }
  async registry() {
    const [models, watcher, versions, years] = await Promise.all([
      this.db
        .from('catalog_models')
        .select('id,brand,model,status')
        .eq('status', 'ACTIVE')
        .order('brand')
        .order('model')
        .limit(200),
      this.db
        .from('watcher_candidates')
        .select('id,brand,model_hint,status')
        .eq('status', 'OBSERVED')
        .order('created_at', { ascending: false })
        .limit(200),
      this.db
        .from('catalog_mmvs')
        .select('id,model_id,brand,model,official_version_label')
        .eq('status', 'ACTIVE')
        .not('official_version_label', 'is', null)
        .limit(1000),
      this.db.from('catalog_mmv_model_years').select('mmv_id').eq('status', 'ACTIVE').limit(1000),
    ]);
    if (models.error || watcher.error || versions.error || years.error)
      throw new MmvResolutionError('MMV_REQUEST_FAILED');
    return {
      models: (models.data ?? []).map((model) => {
        const ids = new Set(
          (versions.data ?? []).filter((v) => v.model_id === model.id).map((v) => v.id),
        );
        return {
          ...model,
          commercialVersions: ids.size,
          confirmedYears: (years.data ?? []).filter((y) => ids.has(y.mmv_id)).length,
        };
      }),
      pendingModels: watcher.data ?? [],
      versions: versions.data ?? [],
    };
  }
}

/** Reuses the administrative domain validation and read contract; writes are one canonical transaction. */
export class CanonicalAdministrativeVehicleSupabaseAdapter extends LegacySupabaseAdapter {
  private readonly canonical: CanonicalIdentitySupabaseAdapter;
  constructor(
    db: LegacySupabaseClient,
    private readonly actorId: string,
    private readonly intent: CanonicalProductIntent,
  ) {
    super(db);
    this.canonical = new CanonicalIdentitySupabaseAdapter(db);
  }
  override async createAdministrativeVehicle(input: AdministrativeVehicleInput) {
    const result = await this.canonical.save(null, this.actorId, input, this.intent);
    if (result.status === 'duplicate') return { status: 'duplicate' } as const;
    if (result.status !== 'created') throw new MmvResolutionError('MMV_REQUEST_FAILED');
    return { status: 'created', id: result.productId } as const;
  }
  override async updateAdministrativeVehicle(id: string, input: AdministrativeVehicleInput) {
    const result = await this.canonical.save(id, this.actorId, input, this.intent);
    if (result.status === 'duplicate') return { status: 'duplicate' } as const;
    if (result.status === 'not_found') return { status: 'not_found' } as const;
    if (result.status !== 'updated') throw new MmvResolutionError('MMV_REQUEST_FAILED');
    return { status: 'updated' } as const;
  }
}
