import { describe, expect, it, vi } from 'vitest';
import { runModelYearJob } from '../model-year-job';

const id = '9670764e-ea37-46e0-a24d-9d20da73d9f9';
const job = { id, brand: 'Kia', market: 'BR', input: { mmvId: id, parentRunId: id } };
describe('MY queue dispatch', () => {
  it('reuses the parent without entering paid launch and retains canonical scope', async () => {
    const launch = vi.fn();
    const reuse = vi.fn(async (_args, _env, log) => {
      log('Run: ' + id);
      return 0;
    });
    expect(await runModelYearJob(job, {}, () => {}, { launch, reuse })).toBe(id);
    expect(launch).not.toHaveBeenCalled();
    expect(reuse.mock.calls[0]?.[0]).toEqual([
      '--brand',
      'Kia',
      '--provider',
      'openai',
      '--parent-run-id',
      id,
      '--mmv-id',
      id,
      '--no-fipe',
      '--persist-findings',
    ]);
  });
  it('never falls back to paid launch after parent failure or missing persisted run', async () => {
    for (const code of [0, 1]) {
      const launch = vi.fn();
      await expect(
        runModelYearJob(job, {}, () => {}, {
          launch,
          reuse: vi.fn(async () => code),
        }),
      ).rejects.toThrow('MODEL_YEAR_PARENT_REUSE_FAILED');
      expect(launch).not.toHaveBeenCalled();
    }
  });
  it('keeps paid jobs on the admitted launch path', async () => {
    const launch = vi.fn(async () => id);
    const reuse = vi.fn();
    await runModelYearJob({ ...job, input: { mmvId: id } }, {}, () => {}, { launch, reuse });
    expect(launch).toHaveBeenCalledOnce();
    expect(reuse).not.toHaveBeenCalled();
  });
});
