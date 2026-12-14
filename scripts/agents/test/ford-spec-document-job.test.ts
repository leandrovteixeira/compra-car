import { beforeEach, describe, expect, it, vi } from 'vitest';
import { fordDocumentManifest } from '@compra-car/core/agents';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';
const state = vi.hoisted(() => ({
  context: vi.fn(),
  saved: vi.fn(),
  receipt: vi.fn(),
  persist: vi.fn(),
  reconcile: vi.fn(),
  coverage: vi.fn(),
  fetch: vi.fn(),
}));
vi.mock('@compra-car/adapter-supabase/ford-spec', () => ({
  FordSpecSupabaseAdapter: class {
    context = state.context;
    savedRun = state.saved;
    recordTransport = state.receipt;
  },
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  AgentPlatformSupabaseAdapter: class {
    persistRunBundle = state.persist;
  },
  SpecSourceOrchestrationSupabaseAdapter: class {
    reconcileRaster = state.reconcile;
    refreshCoverage = state.coverage;
  },
}));
vi.mock('../source-monitor-transport', () => ({ fetchSourceObservation: state.fetch }));
import { runFordSpecDocumentJob } from '../ford-spec-document-job';
const m = fordDocumentManifest('Transit Chassi', '350E MT', 2026)!;
const id = '10000000-0000-4000-8000-000000000001';
const input = () => ({
  db: {} as LegacySupabaseClient,
  jobId: id,
  createdAt: '2026-12-14T00:00:00Z',
  preserve: vi.fn().mockResolvedValue(undefined),
});
beforeEach(() => {
  vi.resetAllMocks();
  state.context.mockResolvedValue({
    snapshot: {
      productId: 10000,
      mmvId: 'mmv',
      model: m.model,
      version: m.version,
      modelYear: m.modelYear,
      pdfUrl: m.pdfUrl,
      pdfSha256: m.pdfSha256,
      technicalSha256: 'b'.repeat(64),
      manifest: m,
    },
  });
  state.saved.mockResolvedValue(null);
  state.fetch.mockResolvedValue({
    receipt: { httpStatus: 200, contentSha256: m.pdfSha256 },
    bytes: new Uint8Array([1]),
    response: { url: m.pdfUrl },
  });
  state.receipt.mockResolvedValue(undefined);
  state.persist.mockResolvedValue(undefined);
  state.reconcile.mockResolvedValue({ applied: 17, pending: 0 });
  state.coverage.mockResolvedValue({ confirmed: 17 });
});
describe('Ford shared Spec Worker deterministic path', () => {
  it('persists the transport and frozen result before reconciliation', async () => {
    const i = input();
    await runFordSpecDocumentJob(i);
    expect(state.receipt.mock.invocationCallOrder[0]).toBeLessThan(
      i.preserve.mock.invocationCallOrder[0]!,
    );
    expect(i.preserve.mock.invocationCallOrder[0]).toBeLessThan(
      state.persist.mock.invocationCallOrder[0]!,
    );
    expect(state.persist.mock.invocationCallOrder[0]).toBeLessThan(
      state.reconcile.mock.invocationCallOrder[0]!,
    );
    const b = state.persist.mock.calls[0]![0] as AgentRunBundle;
    expect(b.findings).toHaveLength(17);
    expect(b.run.summary.aiCalls).toBe(0);
    expect(b.findings.every((f) => /^[a-f0-9]{64}$/u.test(f.finding.fingerprint))).toBe(true);
  });
  it('preserves HTTP failure evidence without canonical writes', async () => {
    state.fetch.mockResolvedValue({
      receipt: { httpStatus: 404 },
      bytes: null,
      response: { url: m.pdfUrl },
    });
    await expect(runFordSpecDocumentJob(input())).rejects.toThrow(
      'FORD_SPEC_DOCUMENT_CHANGED_OR_UNAVAILABLE',
    );
    expect(state.receipt).toHaveBeenCalled();
    expect(state.persist).not.toHaveBeenCalled();
    expect(state.reconcile).not.toHaveBeenCalled();
  });
  it('holds changed documents and redirects before extracting claims', async () => {
    state.fetch.mockResolvedValue({
      receipt: { httpStatus: 200, contentSha256: 'f'.repeat(64) },
      bytes: new Uint8Array([1]),
      response: { url: 'https://example.com' },
    });
    await expect(runFordSpecDocumentJob(input())).rejects.toThrow(
      'FORD_SPEC_DOCUMENT_CHANGED_OR_UNAVAILABLE',
    );
    expect(state.persist).not.toHaveBeenCalled();
  });
  it('keeps a received result recoverable when persistence fails', async () => {
    const i = input();
    state.persist.mockRejectedValue(Error('DB_WRITE_FAILED'));
    await expect(runFordSpecDocumentJob(i)).rejects.toThrow('DB_WRITE_FAILED');
    expect(i.preserve).toHaveBeenCalledOnce();
    expect(state.reconcile).not.toHaveBeenCalled();
    const bundle = i.preserve.mock.calls[0]![0] as AgentRunBundle;
    state.persist.mockResolvedValue(undefined);
    state.fetch.mockClear();
    await runFordSpecDocumentJob({ ...input(), recoveryBundle: bundle });
    expect(state.fetch).not.toHaveBeenCalled();
    expect(state.reconcile).toHaveBeenCalledOnce();
  });
  it('recovers a committed run without refetching or replacing its summary', async () => {
    state.saved.mockResolvedValue({
      id,
      run_mode: 'OFFICIAL_VERIFIED_SPEC_DOCUMENT',
      summary: { reconciliation: { applied: 17 } },
    });
    const r = await runFordSpecDocumentJob(input());
    expect(r).toMatchObject({ recoveredPersistedResult: true, aiCalls: 0 });
    expect(state.fetch).not.toHaveBeenCalled();
    expect(state.persist).not.toHaveBeenCalled();
  });
  it('honors context refusal before any transport', async () => {
    state.context.mockRejectedValue(Error('FORD_SPEC_CONTEXT_NOT_CURRENT'));
    await expect(runFordSpecDocumentJob(input())).rejects.toThrow('FORD_SPEC_CONTEXT_NOT_CURRENT');
    expect(state.fetch).not.toHaveBeenCalled();
  });
});
