import { describe, it, expect, vi, beforeEach } from 'vitest';
import { jeepSpecFixture } from './jeep-spec-fixture';
const mocks = vi.hoisted(() => ({
  catalog: vi.fn(),
  rules: vi.fn(),
  persist: vi.fn(),
  reconcile: vi.fn(),
  coverage: vi.fn(),
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  SpecSourceOrchestrationSupabaseAdapter: class {
    catalog = mocks.catalog;
    extractionRules = mocks.rules;
    reconcileRaster = mocks.reconcile;
    refreshCoverage = mocks.coverage;
  },
  AgentPlatformSupabaseAdapter: class {
    persistRunBundle = mocks.persist;
  },
}));
import {
  runJeepRasterDocumentJob,
  recoverJeepRasterDocumentJob,
} from '../jeep-raster-document-job';
describe('raster shared Worker result and reconciliation', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.catalog.mockResolvedValue({ catalog: [], aliases: [] });
    mocks.rules.mockResolvedValue([]);
    mocks.persist.mockResolvedValue(undefined);
    mocks.reconcile.mockResolvedValue({ applied: 42, pending: 28 });
    mocks.coverage.mockResolvedValue({ confirmed: 42, pending: 28 });
  });
  const input = () => ({
    db: {} as never,
    jobId: 'fixture',
    createdAt: '2026-12-12T00:00:00Z',
    live: jeepSpecFixture().snapshot,
    preserve: vi.fn<(bundle?: unknown) => Promise<void>>(async () => {}),
    context: {
      extractionRevision: 'JEEP_RASTER_V1',
      originalFindings: [
        { id: 'old-power', label: 'Potência máxima', rawValue: '272' },
        { id: 'old-gears', label: 'Número de marchas', rawValue: '9' },
        { id: 'old-roof', label: 'Teto solar panorâmico', rawValue: 'presente' },
        { id: 'old-drive', label: 'Tração', rawValue: '4x4' },
      ],
    },
  });
  it('reuses four original observations, preserves all region evidence and reconciles after persistence', async () => {
    const i = input(),
      r = await runJeepRasterDocumentJob(i);
    expect(r).toMatchObject({
      claims: 70,
      findings: 66,
      aiCalls: 0,
      estimatedCostUsd: 0,
      reconciliation: { applied: 42 },
    });
    const b = mocks.persist.mock.calls[0]![0];
    expect(b.run.summary.originalFindingRefs).toHaveLength(4);
    expect(b.findings).toHaveLength(66);
    expect(
      b.findings.every((f: { evidence: { excerpt: string }[] }) => !!f.evidence[0]?.excerpt),
    ).toBe(true);
    expect(i.preserve.mock.invocationCallOrder[0]).toBeLessThan(
      mocks.persist.mock.invocationCallOrder[0]!,
    );
    expect(mocks.reconcile.mock.invocationCallOrder[0]).toBeGreaterThan(
      mocks.persist.mock.invocationCallOrder[0]!,
    );
    expect(mocks.coverage.mock.invocationCallOrder[0]).toBeGreaterThan(
      mocks.reconcile.mock.invocationCallOrder[0]!,
    );
  });
  it('preserves a received bundle if recording fails and never commits values first', async () => {
    mocks.persist.mockRejectedValueOnce(Error('DB_FAILURE'));
    const i = input();
    await expect(runJeepRasterDocumentJob(i)).rejects.toThrow('DB_FAILURE');
    expect(i.preserve).toHaveBeenCalledTimes(1);
    expect(mocks.reconcile).not.toHaveBeenCalled();
  });
  it('retains the persisted extraction when reconciliation fails', async () => {
    mocks.reconcile.mockRejectedValueOnce(Error('WRITE_FAILURE'));
    await expect(runJeepRasterDocumentJob(input())).rejects.toThrow('WRITE_FAILURE');
    expect(mocks.persist).toHaveBeenCalledOnce();
    expect(mocks.coverage).not.toHaveBeenCalled();
  });
  it('rejects an unrecognized extraction revision before reading rules or writing', async () => {
    const i = input();
    i.context.extractionRevision = 'OTHER';
    await expect(runJeepRasterDocumentJob(i)).rejects.toThrow('SPEC_RASTER_REVISION_UNSUPPORTED');
    expect(mocks.persist).not.toHaveBeenCalled();
  });
  it('recovers a persisted run without extraction, a new bundle, or catalog research', async () => {
    const r = await recoverJeepRasterDocumentJob({
      db: {} as never,
      jobId: 'same',
      runId: 'same',
      snapshot: jeepSpecFixture().snapshot,
    });
    expect(r).toMatchObject({ runId: 'same', recoveredPersistedResult: true, aiCalls: 0 });
    expect(mocks.persist).not.toHaveBeenCalled();
    expect(mocks.catalog).not.toHaveBeenCalled();
    expect(mocks.rules).not.toHaveBeenCalled();
    expect(mocks.reconcile).toHaveBeenCalledWith('same');
  });
});
