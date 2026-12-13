import { describe, expect, it, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { BrandMmvHandoffSupabaseAdapter } from '../src/brand-mmv-handoff-supabase-adapter';
import { CanonicalMmvSupabaseAdapter } from '../src/canonical-mmv-supabase-adapter';
vi.mock('../src/brand-connector-supabase-adapter', () => ({
  BrandConnectorSupabaseAdapter: class {
    async getActiveConnector() {
      return { id: 'connector', allowedDomains: ['ford.com.br'] };
    }
  },
}));
const jobId = '10000000-0000-4000-8000-000000000001';
const runId = '20000000-0000-4000-8000-000000000002';
const actor = '30000000-0000-4000-8000-000000000003';
function client(jobPatch: Record<string, unknown> = {}, parentPatch: Record<string, unknown> = {}) {
  const reads: string[] = [];
  const job = {
    id: jobId,
    job_type: 'MMV_DISCOVERY',
    status: 'RUNNING',
    market: 'BR',
    brand: 'Ford',
    claimed_at: '2026-12-13',
    created_by: actor,
    input: {
      provider: 'classified-sources',
      classifiedBrandRunId: runId,
      s28Planner: { evidenceVersion: 'fingerprint' },
    },
    ...jobPatch,
  };
  const parent = {
    id: runId,
    agent_type: 'BRAND_CONNECTOR',
    status: 'COMPLETED',
    market: 'BR',
    brand: 'Ford',
    input: {
      classificationRevision: 'FORD_LITERAL_IDENTITY_V1',
      classificationFingerprint: 'fingerprint',
      classifiedSources: [],
      sourceFindingId: actor,
    },
    ...parentPatch,
  };
  const db = {
    from(table: string) {
      reads.push(table);
      const q = {
        select: () => q,
        eq: () => q,
        update: () => q,
        single: async () => ({ data: table === 'agent_jobs' ? job : parent, error: null }),
        then: (resolve: (x: unknown) => unknown) =>
          Promise.resolve({ data: [], error: null }).then(resolve),
      };
      return q;
    },
  } as unknown as SupabaseClient;
  return { db, reads };
}
describe('classified Brand/MMV adapter scope', () => {
  it('reads only a running exact-scope job with the frozen parent fingerprint', async () => {
    const { db } = client();
    expect(
      (await new BrandMmvHandoffSupabaseAdapter(db).context(jobId, 'MMV_DISCOVERY'))
        .classifiedSources,
    ).toEqual([]);
  });
  it.each([
    { status: 'COMPLETED' },
    { brand: 'Jeep' },
    { market: 'US' },
    { input: { provider: 'openai' } },
  ])('rejects invalid job before reading upstream evidence', async (patch) => {
    const { db, reads } = client(patch);
    await expect(
      new BrandMmvHandoffSupabaseAdapter(db).context(jobId, 'MMV_DISCOVERY'),
    ).rejects.toThrow('MMV_HANDOFF_JOB_NOT_CURRENT');
    expect(reads).toEqual(['agent_jobs']);
  });
  it('rejects cross-brand parent', async () => {
    const { db } = client({}, { brand: 'Jeep' });
    await expect(
      new BrandMmvHandoffSupabaseAdapter(db).context(jobId, 'MMV_DISCOVERY'),
    ).rejects.toThrow('MMV_HANDOFF_PARENT_NOT_CURRENT');
  });
  it('rejects stale parent evidence', async () => {
    const { db } = client(
      {},
      {
        input: {
          classificationRevision: 'FORD_LITERAL_IDENTITY_V1',
          classificationFingerprint: 'new',
          classifiedSources: [],
        },
      },
    );
    await expect(
      new BrandMmvHandoffSupabaseAdapter(db).context(jobId, 'MMV_DISCOVERY'),
    ).rejects.toThrow('MMV_HANDOFF_EVIDENCE_STALE');
  });
  it('fails if a job receipt CAS did not update exactly one running attempt', async () => {
    const { db } = client();
    await expect(
      new BrandMmvHandoffSupabaseAdapter(db).preserveJob(jobId, 'claim', {}),
    ).rejects.toThrow('MMV_HANDOFF_RECEIPT_WRITE_FAILED');
  });
  it('uses the existing canonical RPC without a synthetic human finding/review', async () => {
    const rpc = vi.fn(async () => ({ data: [], error: null }));
    const adapter = new CanonicalMmvSupabaseAdapter({ rpc } as unknown as SupabaseClient);
    const proposal = { sourceJobId: jobId, action: 'STAGE_MMV_IDENTITIES' };
    expect(
      await adapter.applyClassifiedProposal({ jobId, actor, proposal, evidenceVersion: 'hash' }),
    ).toEqual([]);
    expect(rpc).toHaveBeenCalledWith('apply_catalog_mmvs', {
      p_finding_id: null,
      p_actor: actor,
      p_proposal: proposal,
      p_expected_fingerprint: 'hash',
    });
  });
  it('does not expose server details or accept another job proposal', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: { message: 'private sql' } }));
    const adapter = new CanonicalMmvSupabaseAdapter({ rpc } as unknown as SupabaseClient);
    await expect(
      adapter.applyClassifiedProposal({
        jobId,
        actor,
        proposal: { sourceJobId: jobId },
        evidenceVersion: 'hash',
      }),
    ).rejects.toThrow('MMV_HANDOFF_CANONICAL_APPLY_FAILED');
    await expect(
      adapter.applyClassifiedProposal({
        jobId,
        actor,
        proposal: { sourceJobId: runId },
        evidenceVersion: 'hash',
      }),
    ).rejects.toThrow('MMV_HANDOFF_PROPOSAL_SCOPE_INVALID');
  });
});
