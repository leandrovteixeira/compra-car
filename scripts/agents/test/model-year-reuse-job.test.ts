import { describe, expect, it, vi, beforeEach } from 'vitest';
import { AgentExecutionDiagnostics, withAgentDiagnostics } from '@compra-car/adapter-openai';
import type * as CoreAgents from '@compra-car/core/agents';

const f = vi.hoisted(() => ({ read: vi.fn(), persist: vi.fn(), build: vi.fn() }));
vi.mock('@compra-car/adapter-supabase', () => ({
  createLegacySupabaseClient: () => ({}),
  ModelYearReuseSupabaseAdapter: class {
    read = f.read;
  },
  AgentPlatformSupabaseAdapter: class {
    persistRunBundle = f.persist;
  },
}));
vi.mock('@compra-car/core/agents', async (importOriginal) => ({
  ...(await importOriginal<typeof CoreAgents>()),
  reuseModelYearEvidence: f.build,
}));
import { runModelYearReuseJob } from '../run-model-year-reuse-job';

describe('MY reuse persistence in shared worker', () => {
  beforeEach(() => {
    vi.resetAllMocks();
    f.read.mockResolvedValue({ evidenceVersion: 'current' });
    f.build.mockReturnValue({ run: { id: 'run' }, findings: [] });
    f.persist.mockResolvedValue(undefined);
  });
  it('preserves the immutable bundle before persisting the result', async () => {
    const receipt = vi.fn(async () => {
      expect(f.persist).not.toHaveBeenCalled();
    });
    const d = new AgentExecutionDiagnostics('job', 'attempt', 'PRODUCT_YEAR');
    await withAgentDiagnostics(d, () => runModelYearReuseJob('job', {}, receipt));
    expect(receipt).toHaveBeenCalledWith({ run: { id: 'run' }, findings: [] });
    expect(d.snapshot()).toMatchObject({
      resultState: 'PERSISTED',
      sendState: 'NOT_STARTED',
      runId: 'run',
    });
  });
  it('does not continue after source or receipt failure', async () => {
    f.read.mockRejectedValueOnce(Error('STALE_EVIDENCE'));
    await expect(runModelYearReuseJob('job', {}, vi.fn())).rejects.toThrow('STALE_EVIDENCE');
    expect(f.build).not.toHaveBeenCalled();
    const receipt = vi.fn(async () => {
      throw Error('RECEIPT_FAILED');
    });
    await expect(runModelYearReuseJob('job', {}, receipt)).rejects.toThrow('RECEIPT_FAILED');
    expect(f.persist).not.toHaveBeenCalled();
  });
  it('keeps the received bundle when canonical persistence fails', async () => {
    const receipt = vi.fn(async () => {});
    f.persist.mockRejectedValueOnce(Error('PERSISTENCE_FAILED'));
    const d = new AgentExecutionDiagnostics('job', 'attempt', 'PRODUCT_YEAR');
    await expect(
      withAgentDiagnostics(d, () => runModelYearReuseJob('job', {}, receipt)),
    ).rejects.toThrow('PERSISTENCE_FAILED');
    expect(receipt).toHaveBeenCalledOnce();
    expect(d.snapshot()).toMatchObject({
      stage: 'PERSIST_RESULT',
      runId: 'run',
      sendState: 'NOT_STARTED',
    });
  });
});
