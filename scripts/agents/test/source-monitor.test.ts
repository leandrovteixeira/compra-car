import { afterEach, describe, expect, it, vi } from 'vitest';
vi.mock('@compra-car/adapter-supabase/brand-connectors', () => ({
  BrandConnectorSupabaseAdapter: class {
    async resolveBrandIdentity() {
      return { id: 'brand', canonicalName: 'Ford', aliases: [] };
    }
    async getActiveConnector() {
      return {
        allowedDomains: ['ford.com.br'],
        sourceEntries: [{ url: 'https://www.ford.com.br/test.pdf', type: 'TECHNICAL_SHEET' }],
      };
    }
  },
}));
import { monitorBrandSources } from '../source-monitor';
import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';

function database(options: { writeFails?: boolean; previous?: Record<string, unknown> } = {}) {
  const inserts: { table: string; value: Record<string, unknown> }[] = [];
  return {
    inserts,
    client: {
      from(table: string) {
        let inserted: Record<string, unknown> | null = null;
        const q = {
          select: () => q,
          eq: () => q,
          order: () => q,
          limit: () => q,
          maybeSingle: async () => ({
            data: table === 'agent_source_snapshots' ? (options.previous ?? null) : null,
            error: null,
          }),
          insert(value: Record<string, unknown>) {
            inserts.push({ table, value });
            inserted = value;
            return q;
          },
          single: async () => ({
            data: options.writeFails ? null : { id: 'snapshot', ...inserted },
            error: options.writeFails ? { message: 'private' } : null,
          }),
          then(resolve: (v: unknown) => unknown) {
            return Promise.resolve({ data: null, error: null }).then(resolve);
          },
        };
        return q;
      },
    } as unknown as LegacySupabaseClient,
  };
}
afterEach(() => vi.unstubAllGlobals());
describe('source monitor evidence and persisted receipts', () => {
  it('keeps first observations as confirmed baselines, without pretending they are changes', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('PDF', { status: 200 })),
    );
    const db = database();
    const receipts: unknown[] = [];
    const result = await monitorBrandSources(db.client, 'Ford', 'BR', {
      onObservation: async (r) => {
        receipts.push(r);
      },
    });
    expect(result).toMatchObject({ checked: 1, baselined: 1, changed: 0, unavailable: 0 });
    expect(receipts).toMatchObject([
      { snapshotId: 'snapshot', evidenceState: 'FIRST_OBSERVATION', httpStatus: 200 },
    ]);
    expect(db.inserts.find((x) => x.table === 'agent_source_change_events')?.value).toMatchObject({
      change_type: 'FIRST_OBSERVATION',
      confirmation_status: 'CONFIRMED',
    });
  });
  it('reports real HTTP failures as unavailable and does not create usable evidence', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('denied', { status: 403 })),
    );
    const db = database();
    const result = await monitorBrandSources(db.client, 'Ford');
    expect(result).toMatchObject({ unavailable: 1, baselined: 0, changed: 0 });
    expect(result.receipts[0]).toMatchObject({
      httpStatus: 403,
      code: 'SOURCE_HTTP_ERROR',
      evidenceState: 'UNUSABLE_EVIDENCE',
    });
  });
  it('preserves successful transport receipt when snapshot persistence fails', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('PDF', { status: 200 })),
    );
    const db = database({ writeFails: true });
    const receipts: unknown[] = [];
    await expect(
      monitorBrandSources(db.client, 'Ford', 'BR', {
        onObservation: async (r) => {
          receipts.push(r);
        },
      }),
    ).rejects.toThrow('SOURCE_MONITOR_SNAPSHOT_WRITE_FAILED');
    expect(receipts).toMatchObject([
      {
        snapshotId: null,
        httpStatus: 200,
        contentSha256: expect.any(String),
        evidenceState: 'SNAPSHOT_WRITE_FAILED',
      },
    ]);
  });
  it('refuses recovery URLs outside the active connector before sending', async () => {
    const fetcher = vi.fn();
    vi.stubGlobal('fetch', fetcher);
    await expect(
      monitorBrandSources(database().client, 'Ford', 'BR', {
        sourceUrls: ['https://evil.example'],
      }),
    ).rejects.toThrow('SOURCE_MONITOR_SCOPE_INVALID');
    expect(fetcher).not.toHaveBeenCalled();
  });
});
