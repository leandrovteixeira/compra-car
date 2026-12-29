import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { ReviewActionability } from '@compra-car/core/agent-platform';
import { GET } from '../src/app/admin/agents/review-detail/[id]/route';

const mocks = vi.hoisted(() => ({
  agent: 'PRICE_INTELLIGENCE',
  current: {
    revision: 'ACTIONABLE_REVIEW_V1',
    status: 'READY',
    reason: 'CURRENT_VERIFIED_PROOF',
    actions: ['ACCEPT', 'REJECT'],
    agent: null,
    brand: null,
    recovery: null,
  } as ReviewActionability,
}));
const id = '5430b750-8333-45ca-bec9-daf24072a45f';
vi.mock('@/application/admin/agent-platform', () => ({
  loadAgentFinding: async () => ({
    run: { agentType: mocks.agent, runMode: 'QA', brand: 'GWM' },
    finding: {
      id,
      findingType: 'NEW_PRICE',
      title: 'Original finding',
      summary: 'Obsolete gap',
      subject: {},
      proposal: {},
      payload: {
        reasonCode: 'INSUFFICIENT_YEAR_EVIDENCE',
        evidenceAssessment: { readiness: 'INSUFFICIENT' },
      },
    },
    evidence: [],
    reviews: [],
  }),
}));
vi.mock('@/auth/admin-client', () => ({
  createPrivilegedAdminClient: () => ({
    from: () => ({
      select: () => ({
        eq: () => ({
          order: () => ({ limit: () => ({ maybeSingle: async () => ({ data: null }) }) }),
        }),
        limit: async () => ({ error: null }),
      }),
    }),
  }),
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  ActionableReviewSupabaseAdapter: class {
    resolve = async () => new Map([['FINDING:' + id, mocks.current]]);
  },
  PriceFindingReviewSupabaseAdapter: class {
    resolve = async () => new Map();
  },
}));
describe('current review detail contract', () => {
  beforeEach(() => {
    mocks.agent = 'PRICE_INTELLIGENCE';
    mocks.current = {
      ...mocks.current,
      status: 'READY',
      actions: ['ACCEPT', 'REJECT'],
      reason: 'CURRENT_VERIFIED_PROOF',
    };
  });
  it.each([
    'MMV_DISCOVERY',
    'PRODUCT_YEAR',
    'PRICE_INTELLIGENCE',
    'SPEC_INTELLIGENCE',
    'FIPE_MAPPING',
  ])('never restores original diagnostics for %s', async (agent) => {
    mocks.agent = agent;
    const response = await GET(new Request('https://qa.invalid'), {
      params: Promise.resolve({ id }),
    });
    const body = await response.json();
    expect(body.reasonCode).toBe('CURRENT_VERIFIED_PROOF');
    expect(body.evidenceAssessment.readiness).toBe('READY');
    expect(body.reviewContract).toEqual(mocks.current);
    expect(JSON.stringify(body)).not.toContain('INSUFFICIENT_YEAR_EVIDENCE');
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });
  it('reflects a new investigation or decision on the next read', async () => {
    for (const status of ['INVESTIGATING', 'DECIDED'] as const) {
      mocks.current = { ...mocks.current, status, reason: 'SOURCE_CHANGED', actions: [] };
      const response = await GET(new Request('https://qa.invalid'), {
        params: Promise.resolve({ id }),
      });
      expect((await response.json()).reviewContract.status).toBe(status);
    }
  });
});
