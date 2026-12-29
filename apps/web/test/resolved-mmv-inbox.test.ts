import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { LegacyDiscovery } from '../src/application/admin/agent-review-projection';
import { loadReviewInbox } from '../src/application/admin/agent-review-inbox';

const mocks = vi.hoisted(() => ({
  findings: [] as LegacyDiscovery[],
  receipts: [] as { finding_id: string; scope_key: string; status: 'APPROVED' | 'REJECTED' }[],
  from: vi.fn(),
  blocked: new Set<string>(),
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
      expect(waiting.statusCounts[status]).toBe(1);
      const all = await loadReviewInbox({ status: 'ALL' });
      expect(all.total).toBe(3);
      expect(all.items.find((r) => r.findingId === 'current')?.status).toBe(status);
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
});
