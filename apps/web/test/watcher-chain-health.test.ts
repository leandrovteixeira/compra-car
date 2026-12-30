import { describe, expect, it, vi } from 'vitest';
import { readFlightOverview } from '../src/application/admin/flight-control-overview';
const mocks = vi.hoisted(() => ({
  chain: {
    revision: 'WATCHER_CHAIN_V1',
    status: 'BLOCKED_AGENT_DISABLED',
    agentEnabled: false,
    articles: 374,
    analyses: 309,
    candidates: 42,
    canonicalHandoffs: 0,
  },
}));
vi.mock('@/auth/account-tier-server', () => ({
  requireFeatureIdentity23C: async () => ({ profile: { id: 'operator' } }),
}));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: () => ({}) }));
vi.mock('@/application/admin/flight-control-model', () => ({ qaFlightProject: () => true }));
vi.mock('@compra-car/adapter-supabase', () => ({
  createFlightControlAdapter: () => ({
    readOperationalEvidence: async () => ({
      runs: [],
      jobs: [],
      handoffs: [],
      watcherJobs: [],
      schedule: { status: 'COMPLETED', created_at: '2026-12-14', completed_at: '2026-12-14' },
    }),
  }),
  readWatcherChainHealth: async () => mocks.chain,
}));
describe('Watcher operational freshness', () => {
  it('never reports an old successful cron as healthy while the chain is blocked or stale', async () => {
    for (const status of ['BLOCKED_AGENT_DISABLED', 'STALE_FEED', 'ANALYSIS_BACKLOG']) {
      mocks.chain.status = status;
      const item = (await readFlightOverview())?.find((agent) => agent.key === 'WATCHER');
      expect(item?.health).toBe('Atenção');
      expect(item?.chain?.candidates).toBe(42);
    }
  });
  it('uses the reconciled chain health for Watcher only', async () => {
    mocks.chain.status = 'CURRENT';
    const rows = await readFlightOverview();
    expect(rows?.find((agent) => agent.key === 'WATCHER')?.health).toBe('Saudável');
    expect(
      rows?.filter((agent) => agent.key !== 'WATCHER').every((agent) => agent.chain === null),
    ).toBe(true);
  });
});
