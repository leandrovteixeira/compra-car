import { describe, it, expect, vi, beforeEach } from 'vitest';
import { jeepSpecFixture } from './jeep-spec-fixture';
const mocks = vi.hoisted(() => ({
  readJob: vi.fn(),
  catalog: vi.fn(),
  refreshCoverage: vi.fn(),
  persistRunBundle: vi.fn(),
  source: vi.fn(),
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  SpecSourceOrchestrationSupabaseAdapter: class {
    readJob = mocks.readJob;
    catalog = mocks.catalog;
    refreshCoverage = mocks.refreshCoverage;
  },
  AgentPlatformSupabaseAdapter: class {
    persistRunBundle = mocks.persistRunBundle;
  },
}));
vi.mock('../jeep-spec-source', () => ({ fetchJeepSpecSource: mocks.source }));
import { runJeepSpecSourceJob } from '../jeep-spec-source-job';
import { PriceExecutionDiagnostics, withPriceDiagnostics } from '@compra-car/adapter-openai';
describe('authorized zero-provider Spec worker persistence', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    const { snapshot } = jeepSpecFixture();
    mocks.readJob.mockResolvedValue({ snapshot, evidenceVersion: 'fixture' });
    mocks.source.mockResolvedValue(snapshot);
    mocks.catalog.mockResolvedValue({ catalog: [], aliases: [] });
    mocks.persistRunBundle.mockResolvedValue(undefined);
    mocks.refreshCoverage.mockResolvedValue({ confirmed: 0, pending: 4 });
  });
  it('preserves bundle before persistence and updates existing coverage afterwards', async () => {
    const preserve = vi.fn(async () => {});
    const d = new PriceExecutionDiagnostics('fixture', 'attempt', 'SPEC_INTELLIGENCE');
    const result = await withPriceDiagnostics(d, () =>
      runJeepSpecSourceJob({
        db: {} as never,
        jobId: 'fixture',
        createdAt: '2026-12-12T00:00:00Z',
        preserve,
      }),
    );
    expect(result).toMatchObject({ claims: 4, findings: 4, aiCalls: 0, estimatedCostUsd: 0 });
    expect(preserve.mock.invocationCallOrder[0]).toBeLessThan(
      mocks.persistRunBundle.mock.invocationCallOrder[0]!,
    );
    expect(mocks.refreshCoverage.mock.invocationCallOrder[0]).toBeGreaterThan(
      mocks.persistRunBundle.mock.invocationCallOrder[0]!,
    );
    expect(d.snapshot()).toMatchObject({ sendState: 'NOT_STARTED', resultState: 'PERSISTED' });
  });
  it('does not research or persist before source applicability is approved/current', async () => {
    mocks.readJob.mockRejectedValueOnce(Error('SPEC_SOURCE_CONTEXT_NOT_CURRENT'));
    await expect(
      runJeepSpecSourceJob({ db: {} as never, jobId: 'fixture', createdAt: '', preserve: vi.fn() }),
    ).rejects.toThrow('SPEC_SOURCE_CONTEXT_NOT_CURRENT');
    expect(mocks.source).not.toHaveBeenCalled();
    expect(mocks.persistRunBundle).not.toHaveBeenCalled();
  });
  it('refuses changed source and retains received bundle on persistence error', async () => {
    mocks.source.mockResolvedValueOnce({
      ...jeepSpecFixture().snapshot,
      technicalSha256: 'changed',
    });
    await expect(
      runJeepSpecSourceJob({ db: {} as never, jobId: 'fixture', createdAt: '', preserve: vi.fn() }),
    ).rejects.toThrow('SPEC_SOURCE_DOCUMENT_CHANGED');
    expect(mocks.persistRunBundle).not.toHaveBeenCalled();
    mocks.persistRunBundle.mockRejectedValueOnce(Error('db-failed'));
    const preserve = vi.fn();
    await expect(
      runJeepSpecSourceJob({ db: {} as never, jobId: 'fixture', createdAt: '', preserve }),
    ).rejects.toThrow('db-failed');
    expect(preserve).toHaveBeenCalledTimes(1);
    expect(preserve.mock.calls[0]?.[0].findings).toHaveLength(4);
    expect(mocks.refreshCoverage).not.toHaveBeenCalled();
  });
});
