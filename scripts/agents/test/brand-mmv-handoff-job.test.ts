import { beforeEach, describe, expect, it, vi } from 'vitest';
import { classifyFordIdentitySource, type ClassifiedBrandSource } from '@compra-car/core/agents';
import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';
type TestContext = {
  job: {
    id: string;
    claimed_at: string;
    created_by: string;
    input: Record<string, unknown> & { s28Planner: { evidenceVersion: string } };
  };
  run: { id: string };
  connector: { id: string; fingerprint: string };
  sourceFindingId: string;
  classifiedSources: readonly ClassifiedBrandSource[];
  sources: readonly { type: string; url: string; priority: number }[];
};
const state = vi.hoisted(() => ({
  context: {} as TestContext,
  persist: vi.fn(),
  preserve: vi.fn(),
  apply: vi.fn(),
  known: vi.fn(),
  snapshot: vi.fn(),
  latest: vi.fn(),
}));
vi.mock('@compra-car/adapter-supabase/brand-mmv-handoff', () => ({
  BrandMmvHandoffSupabaseAdapter: class {
    async context() {
      return state.context;
    }
    preserveJob = state.preserve;
    knownAmbiguities = state.known;
    snapshot = state.snapshot;
    latestSnapshot = state.latest;
  },
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  AgentPlatformSupabaseAdapter: class {
    persistRunBundle = state.persist;
  },
  CanonicalMmvSupabaseAdapter: class {
    async listCanonicalMmvs() {
      return [];
    }
    applyClassifiedProposal = state.apply;
  },
}));
import { runBrandIdentityClassification, runClassifiedMmvHandoff } from '../brand-mmv-handoff-job';
const db = {} as LegacySupabaseClient;
const jobId = '10000000-0000-4000-8000-000000000001';
const sha = 'a'.repeat(64);
const html =
  '<span class="cmp-billboard__headline headline">Transit Chassi</span><script>' +
  'FMC.context.site.make="Ford";FMC.context.site.country="BR";' +
  'FMC.context.vehicle={"displayName":"Transit Chassi","modelYear":"2026","trims":[{"trimName":"Transit Chassi 350E MT","displayName":"Transit Chassi 350E MT"}]};</script>';
const source = classifyFordIdentitySource({
  url: 'https://www.ford.com.br/ford-pro/transit-chassi/',
  sourceType: 'MODEL_PAGE',
  sha256: sha,
  snapshotId: 'snapshot',
  html,
  httpStatus: 200,
});
beforeEach(() => {
  vi.clearAllMocks();
  state.persist.mockResolvedValue(undefined);
  state.preserve.mockResolvedValue(undefined);
  state.apply.mockResolvedValue([]);
  state.known.mockResolvedValue(new Set());
  state.snapshot.mockResolvedValue('snapshot');
  state.latest.mockResolvedValue(null);
  state.context = {
    job: {
      id: jobId,
      claimed_at: 'claimed',
      created_by: 'actor',
      input: { s28Planner: { evidenceVersion: 'hash' } },
    },
    run: { id: 'parent' },
    connector: { id: 'connector', fingerprint: 'connector-hash' },
    sourceFindingId: 'finding',
    classifiedSources: [source],
    sources: [{ type: 'MODEL_PAGE', url: source.url, priority: 1 }],
  };
});
describe('deterministic Brand to MMV Worker job', () => {
  it('consumes classified evidence without refetching or invoking a provider', async () => {
    const fetcher = vi.fn();
    vi.stubGlobal('fetch', fetcher);
    const run = await runClassifiedMmvHandoff(db, jobId);
    expect(run).toMatch(/^[a-f0-9-]{36}$/u);
    expect(fetcher).not.toHaveBeenCalled();
    vi.unstubAllGlobals();
    expect(state.preserve).toHaveBeenCalledBefore(state.persist);
    expect(state.persist).toHaveBeenCalledBefore(state.apply);
    const bundle = state.persist.mock.calls[0]![0];
    expect(bundle.run.summary).toMatchObject({ aiCalls: 0, newIdentities: 1 });
    expect(bundle.findings).toHaveLength(0);
    expect(state.apply.mock.calls[0]![0].proposal.identities[0]).toMatchObject({
      model: 'Transit Chassi',
      officialVersionLabel: '350E MT',
      modelYear: 2026,
    });
  });
  it('keeps ambiguous evidence independent of unequivocal identities and reuses prior findings', async () => {
    state.context.classifiedSources = [
      source,
      {
        ...source,
        url: 'https://www.ford.com.br/ford-pro/transit-furgao/',
        status: 'AMBIGUOUS',
        reason: 'VISIBLE_AND_STRUCTURED_MODEL_CONFLICT',
        variants: [],
        ambiguities: ['Transit / E-Transit'],
      },
    ];
    state.known.mockImplementation(async (keys) => new Set(keys));
    await runClassifiedMmvHandoff(db, jobId);
    expect(state.persist.mock.calls[0]![0].findings).toHaveLength(0);
    expect(state.persist.mock.calls[0]![0].run.summary.reusedAmbiguities).toBe(1);
    expect(state.apply.mock.calls[0]![0].proposal.identities).toHaveLength(1);
  });
  it('preserves the frozen bundle before run persistence fails and does not partially apply canonical data', async () => {
    state.persist.mockRejectedValue(Error('storage unavailable'));
    await expect(runClassifiedMmvHandoff(db, jobId)).rejects.toThrow('storage unavailable');
    expect(state.preserve.mock.calls[0]![2].mmvHandoffBundle).toBeDefined();
    expect(state.apply).not.toHaveBeenCalled();
  });
  it('recovers an existing frozen run without rebuilding proposals or fetching sources', async () => {
    const bundle = { run: { id: 'existing-run' }, findings: [] };
    state.context.job.input.mmvHandoffBundle = bundle;
    state.context.job.input.canonicalProposal = { sourceJobId: jobId, identities: [] };
    expect(await runClassifiedMmvHandoff(db, jobId)).toBe('existing-run');
    expect(state.known).not.toHaveBeenCalled();
    expect(state.preserve).not.toHaveBeenCalled();
    expect(state.apply).toHaveBeenCalledTimes(1);
  });
  it('retains transport receipts before snapshot persistence fails', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(html, { headers: { 'content-type': 'text/html' } })),
    );
    state.snapshot.mockRejectedValue(Error('MMV_HANDOFF_SNAPSHOT_WRITE_FAILED'));
    await expect(runBrandIdentityClassification(db, jobId)).rejects.toThrow(
      'MMV_HANDOFF_SNAPSHOT_WRITE_FAILED',
    );
    expect(state.preserve.mock.calls[0]![2].sourceReceipts[0]).toMatchObject({
      httpStatus: 200,
      responseReceived: true,
    });
    expect(state.persist).not.toHaveBeenCalled();
    vi.unstubAllGlobals();
  });
  it('recovers after canonical commit without overwriting the enriched immutable run', async () => {
    state.context.job.input.mmvHandoffRunId = 'committed-run';
    state.context.job.input.mmvCanonicalReceipt = {
      evidenceVersion: 'hash',
      runId: 'committed-run',
    };
    expect(await runClassifiedMmvHandoff(db, jobId)).toBe('committed-run');
    expect(state.persist).not.toHaveBeenCalled();
    expect(state.apply).not.toHaveBeenCalled();
  });
});
