import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { LegacyDiscovery } from '../src/application/admin/agent-review-projection';
import { loadReviewInbox } from '../src/application/admin/agent-review-inbox';

const mocks = vi.hoisted(() => ({
  findings: [] as LegacyDiscovery[],
  receipts: [] as { finding_id: string; scope_key: string; status: 'APPROVED' | 'REJECTED' }[],
  from: vi.fn(),
  blocked: new Set<string>(),
  investigations: [] as Record<string, unknown>[],
  decisions: [] as Record<string, unknown>[],
}));
vi.mock('@/auth/account-tier-server', () => ({
  requireFeatureIdentity23C: async () => ({ profile: { id: 'fixture-operator' } }),
}));
vi.mock('@/auth/admin-client', () => ({
  createPrivilegedAdminClient: () => ({ from: mocks.from }),
}));
vi.mock('@/application/admin/fipe-review-inbox', () => ({ loadFipeReviewItems: async () => [] }));
vi.mock('@compra-car/adapter-supabase', () => ({
  ActionableReviewSupabaseAdapter: class {
    investigations = async (page = 1) => ({
      items: mocks.investigations.slice((page - 1) * 25, page * 25),
      total: mocks.investigations.length,
    });
    decisions = async (page = 1) => ({
      items: mocks.decisions.slice((page - 1) * 25, page * 25),
      total: mocks.decisions.length,
    });
    resolve = async (items: { kind: string; id: string }[]) =>
      new Map(
        items.map((item) => [
          item.kind + ':' + item.id,
          {
            revision: 'ACTIONABLE_REVIEW_V1',
            status: mocks.blocked.has(item.id) ? 'INVESTIGATING' : 'HUMAN',
            actions: mocks.blocked.has(item.id) ? [] : ['RESOLVE_MMV', 'REJECT'],
            reason: 'FIXTURE_IDENTITY_OPTIONS',
          },
        ]),
      );
  },
  ReviewArchiveSupabaseAdapter: class {
    listActiveFindings = async () => mocks.findings;
  },
  MmvResolutionSupabaseAdapter: class {
    listOperationalResolutions = async () => mocks.receipts;
  },
  PriceFindingReviewSupabaseAdapter: class {
    resolve = async () => new Map();
  },
  SpecSourceValidityReviewSupabaseAdapter: class {
    listAppliedCanonicalCases = async () => ({ data: [], error: null });
    listForInbox = async () => [];
  },
}));
const run = {
  id: 'run',
  agent_type: 'MMV_DISCOVERY',
  brand: 'GWM',
  market: 'BR',
  status: 'COMPLETED',
  started_at: '2026-12-27T15:00:00Z',
};
function gap(id: string, productId = '1173', version = 'BEV'): LegacyDiscovery {
  return {
    id,
    run_id: 'run',
    finding_type: 'AMBIGUOUS_MMV',
    fingerprint: id,
    subject_key: 'legacy-product:' + productId,
    title: 'Identity gap',
    summary: null,
    confidence: null,
    subject: {
      brand: 'GWM',
      model: 'Ora 5',
      officialVersionLabel: version,
      productId,
      modelYear: 2027,
    },
    payload: { reasonCode: 'LEGACY_PRODUCT_IDENTITY_GAP' },
    proposal: null,
    created_at: id === 'old' ? '2026-12-27T15:00:00Z' : '2026-12-27T21:00:00Z',
  };
}
describe('resolved MMV inbox projection and counts', () => {
  beforeEach(() => {
    mocks.findings = [
      gap('old'),
      gap('current', '1173', 'BEV58'),
      gap('other', '100'),
      {
        ...gap('independent', '1173', 'OTHER'),
        finding_type: 'NEW_VERSION',
        subject_key: 'independent-version',
        payload: { reasonCode: 'NEW_COMMERCIAL_VARIANT' },
        proposal: {
          action: 'STAGE_MMV_IDENTITIES',
          identities: [
            {
              identityKey: 'independent',
              brand: 'GWM',
              model: 'Ora 5',
              officialVersionLabel: 'OTHER',
            },
          ],
        },
      },
    ];
    mocks.receipts = [];
    mocks.blocked.clear();
    mocks.investigations = [];
    mocks.decisions = [];
    mocks.from.mockImplementation((table: string) => {
      const chain: Record<string, unknown> = {};
      for (const method of ['select', 'eq', 'in', 'order', 'limit', 'range'])
        chain[method] = () => chain;
      const response = Promise.resolve({ data: table === 'agent_runs' ? [run] : [], error: null });
      chain.then = response.then.bind(response);
      return chain;
    });
  });
  it.each(['APPROVED', 'REJECTED'] as const)(
    'updates %s counts before filtering, preserving other obligations and history',
    async (status) => {
      const before = await loadReviewInbox({ status: 'WAITING' });
      expect(before.total).toBe(3);
      mocks.receipts = [
        { finding_id: 'old', scope_key: 'product:1173', status },
        { finding_id: 'current', scope_key: 'product:1173', status },
      ];
      const waiting = await loadReviewInbox({ status: 'WAITING' });
      expect(waiting.items.map((row) => row.findingId).sort()).toEqual(['independent', 'other']);
      expect(waiting.statusCounts.WAITING).toBe(2);
      expect(waiting.statusCounts.RESOLVED).toBe(1);
      const all = await loadReviewInbox({ status: 'ALL' });
      expect(all.total).toBe(3);
      expect(all.items.find((r) => r.findingId === 'current')?.status).toBe('RESOLVED');
      // A second refresh/tab sees the same state without another decision/write.
      expect(await loadReviewInbox({ status: 'WAITING' })).toEqual(waiting);
      expect(mocks.findings).toHaveLength(4);
    },
  );
  it('removes the older BEV row when it is the only active source row remaining', async () => {
    mocks.findings = [gap('old')];
    mocks.receipts = [{ finding_id: 'old', scope_key: 'product:1173', status: 'APPROVED' }];
    const result = await loadReviewInbox({ status: 'WAITING' });
    expect(result.items).toEqual([]);
    expect(result.total).toBe(0);
    expect(result.statusCounts.WAITING).toBe(0);
  });
  it('excludes an incomplete latest review without deleting the underlying discoveries', async () => {
    mocks.blocked.add('current');
    const result = await loadReviewInbox({ status: 'WAITING' });
    expect(result.items.map((row) => row.findingId).sort()).toEqual(['independent', 'other']);
    expect(mocks.findings).toHaveLength(4);
  });
  it('uses the same reconciled evidence reason for every active row, retaining original audit data', async () => {
    const result = await loadReviewInbox({ status: 'WAITING' });
    expect(result.items.length).toBeGreaterThan(0);
    for (const row of result.items) {
      expect(row.reasonCode).toBe('FIXTURE_IDENTITY_OPTIONS');
      expect(row.recommendation).toBe('Conferir marca, modelo e versão');
    }
    expect(mocks.findings[0]?.payload?.reasonCode).toBe('LEGACY_PRODUCT_IDENTITY_GAP');
  });
  it('keeps blocked cases in the same table and makes INVESTIGANDO searchable/filterable', async () => {
    mocks.blocked.add('current');
    const result = await loadReviewInbox({ status: 'INVESTIGATING', search: 'Ora 5' });
    expect(result.items.map((row) => row.findingId)).toEqual(['current']);
    expect(result.statusCounts.INVESTIGATING).toBe(1);
    expect(result.items[0]?.status).toBe('INVESTIGATING');
    expect(
      (await loadReviewInbox({ status: 'WAITING' })).items.map((row) => row.findingId),
    ).not.toContain('current');
  });
  it('merges investigation pages and decision history without duplicate findings', async () => {
    mocks.investigations = [
      {
        entity_id: 'current',
        entity_kind: 'FINDING',
        agent: 'MMV_DISCOVERY',
        brand: 'GWM',
        model: 'Ora 5',
        version: 'BEV58',
        title: 'Same case',
        run_id: 'run',
        observed_at: '2026-12-29',
        reason: 'IDENTITY_REQUIRED',
        recovery: 'NEW_EVIDENCE',
      },
      {
        entity_id: 'wey',
        entity_kind: 'FINDING',
        agent: 'PRICE_INTELLIGENCE',
        brand: 'GWM',
        model: 'Wey 07',
        version: 'PHEV',
        title: 'Price investigation',
        run_id: 'run',
        observed_at: '2026-12-29',
        reason: 'NO_VERIFIED_PRICE_SEGMENT',
        recovery: 'NEW_EVIDENCE',
      },
    ];
    mocks.decisions = [
      {
        id: 'receipt-new',
        finding_id: 'resolved',
        agent: 'PRICE_INTELLIGENCE',
        brand: 'GWM',
        model: 'H6',
        version: 'HEV',
        title: 'Price decision',
        run_id: 'run',
        decision: 'ACCEPT',
        decided_at: '2026-12-29',
      },
      {
        id: 'receipt-old',
        finding_id: 'resolved',
        agent: 'PRICE_INTELLIGENCE',
        brand: 'GWM',
        model: 'H6',
        version: 'HEV',
        title: 'Older receipt',
        run_id: 'run',
        decision: 'REJECT',
        decided_at: '2026-12-28',
      },
    ];
    const result = await loadReviewInbox({ status: 'ALL' });
    expect(result.items.filter((row) => row.findingId === 'current')).toHaveLength(1);
    expect(result.items.filter((row) => row.findingId === 'resolved')).toHaveLength(1);
    expect(result.statusCounts.INVESTIGATING).toBe(1);
    expect(result.statusCounts.RESOLVED).toBe(1);
    expect((await loadReviewInbox({ status: 'RESOLVED' })).items[0]?.title).toBe('Price decision');
    expect((await loadReviewInbox({ status: 'APPROVED' })).items[0]?.status).toBe('RESOLVED');
    expect(
      (await loadReviewInbox({ status: 'INVESTIGATING', agent: 'PRICE_INTELLIGENCE' })).items[0]
        ?.findingId,
    ).toBe('wey');
  });
  it('paginates investigations together with the original table and preserves stable totals', async () => {
    mocks.investigations = Array.from({ length: 26 }, (_, i) => ({
      entity_id: 'investigation-' + i,
      entity_kind: 'FINDING',
      agent: 'PRICE_INTELLIGENCE',
      brand: 'KIA',
      model: 'Niro',
      version: 'HEV',
      title: 'Price investigation',
      run_id: 'run',
      observed_at: '2026-12-29',
      reason: 'NO_VERIFIED_PRICE_SEGMENT',
      recovery: 'NEW_EVIDENCE',
    }));
    const first = await loadReviewInbox({ status: 'INVESTIGATING', page: 1, limit: 25 });
    const second = await loadReviewInbox({ status: 'INVESTIGATING', page: 2, limit: 25 });
    expect(first.total).toBe(26);
    expect(first.items).toHaveLength(25);
    expect(second.items).toHaveLength(1);
    expect(new Set([...first.items, ...second.items].map((row) => row.caseId)).size).toBe(26);
  });
});
