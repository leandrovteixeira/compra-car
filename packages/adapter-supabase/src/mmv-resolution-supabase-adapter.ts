import type {
  MmvResolutionCommand,
  MmvResolutionContext,
  MmvResolutionIdentity,
  MmvResolutionReceipt,
  MmvResolutionSearch,
} from '@compra-car/contracts';
import type { LegacySupabaseClient } from './client';
import { assertLegacyServerRuntime } from './client';

export class MmvResolutionError extends Error {
  constructor(readonly code: string) {
    super(code);
    this.name = 'MmvResolutionError';
  }
}

export class MmvResolutionSupabaseAdapter {
  constructor(private readonly db: LegacySupabaseClient) {
    assertLegacyServerRuntime();
  }

  private async invoke<T>(rpc: string, args: Record<string, unknown>): Promise<T> {
    const { data, error } = await this.db.rpc(rpc, args);
    if (error || data == null) {
      if (error?.code === '55000' && error.message === 'REVIEW_ITEM_ARCHIVED_OR_SUPERSEDED') {
        throw new MmvResolutionError('MMV_REVIEW_NOT_ACTIVE');
      }
      throw new MmvResolutionError(
        error?.message?.match(/\bMMV_[A-Z_]+\b/u)?.[0] ?? 'MMV_REQUEST_FAILED',
      );
    }
    return data as T;
  }

  context(findingId: string, identityKey: string | null, actorId: string) {
    return this.invoke<MmvResolutionContext>('qa_mmv_resolution_context', {
      p_finding: findingId,
      p_identity_key: identityKey,
      p_actor: actorId,
    });
  }

  search(
    findingId: string,
    identityKey: string | null,
    actorId: string,
    identity: MmvResolutionIdentity,
    query: string,
  ) {
    return this.invoke<MmvResolutionSearch>('qa_mmv_resolution_search', {
      p_finding: findingId,
      p_identity_key: identityKey,
      p_actor: actorId,
      p_identity: identity,
      p_query: query,
    });
  }

  commit(
    findingId: string,
    identityKey: string | null,
    actorId: string,
    command: MmvResolutionCommand,
  ) {
    return this.invoke<MmvResolutionReceipt>('qa_mmv_resolution_commit', {
      p_finding: findingId,
      p_identity_key: identityKey,
      p_actor: actorId,
      p_command: command,
    });
  }

  async listResolvedScopes(
    findingIds: readonly string[],
  ): Promise<readonly { finding_id: string; scope_key: string }[]> {
    const ids = [...new Set(findingIds)];
    const resolved: { finding_id: string; scope_key: string }[] = [];
    for (let offset = 0; offset < ids.length; offset += 100) {
      const { data, error } = await this.db
        .from('qa_mmv_resolution_decisions')
        .select('finding_id,scope_key')
        .in('finding_id', ids.slice(offset, offset + 100));
      if (error || !data) throw new MmvResolutionError('MMV_RESOLUTIONS_UNAVAILABLE');
      resolved.push(...data);
    }
    return resolved;
  }

  async listOperationalResolutions(findingIds: readonly string[]): Promise<
    readonly {
      finding_id: string;
      scope_key: string;
      status: 'APPROVED' | 'REJECTED';
    }[]
  > {
    const ids = [...new Set(findingIds)];
    const result: { finding_id: string; scope_key: string; status: 'APPROVED' | 'REJECTED' }[] = [];
    for (let offset = 0; offset < ids.length; offset += 100) {
      const rows = await this.invoke<typeof result>('qa_mmv_operational_resolutions', {
        p_findings: ids.slice(offset, offset + 100),
      });
      if (
        !Array.isArray(rows) ||
        rows.some(
          (row) =>
            typeof row.finding_id !== 'string' ||
            typeof row.scope_key !== 'string' ||
            !['APPROVED', 'REJECTED'].includes(row.status),
        )
      )
        throw new MmvResolutionError('MMV_RESOLUTIONS_UNAVAILABLE');
      result.push(...rows);
    }
    return result;
  }
}
