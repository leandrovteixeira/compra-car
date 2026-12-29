import { describe, expect, it, vi } from 'vitest';
const monitor = vi.hoisted(() => vi.fn());
vi.mock('../source-monitor', () => ({ monitorBrandSources: monitor }));
import { investigateVerifiedSpecSources } from '../runtime-spec-job';
describe('generic verified-source Spec Worker path', () => {
  it.each(['BAIC', 'GWM', 'JEEP', 'KIA', 'VOLKSWAGEN'])(
    'uses the same source contract for %s and never a paid provider',
    async (brand) => {
      monitor.mockResolvedValue({ checked: 1, unavailable: 0, receipts: [] });
      const rpc = vi.fn(async (name: string) => ({
        data:
          name === 'qa_runtime_spec_context'
            ? { runId: 'run', brand }
            : { done: true, findings: 0 },
        error: null,
      }));
      const result = await investigateVerifiedSpecSources({ rpc } as never, 'job', 'claimed');
      expect(result.runId).toBe('run');
      expect(monitor).toHaveBeenLastCalledWith(
        expect.anything(),
        brand,
        'BR',
        expect.objectContaining({ maximumEntries: 3, technicalPriority: true }),
      );
      expect(rpc).toHaveBeenLastCalledWith(
        'qa_runtime_spec_finish',
        expect.objectContaining({
          p_job: 'job',
          p_claimed: 'claimed',
          p_receipt: expect.objectContaining({ providerCalls: 0, costUsd: 0 }),
        }),
      );
    },
  );
  it('preserves partial source receipts and failure classification', async () => {
    monitor.mockImplementationOnce(async (_db, _brand, _market, options) => {
      await options.onObservation({ sourceUrl: 'https://official.example/model', httpStatus: 200 });
      throw Error('SOURCE_TRANSPORT_FAILED');
    });
    const rpc = vi.fn(async (name: string) => ({
      data: name === 'qa_runtime_spec_context' ? { runId: 'run', brand: 'EXAMPLE' } : null,
      error: null,
    }));
    await expect(
      investigateVerifiedSpecSources({ rpc } as never, 'job', 'claimed'),
    ).rejects.toMatchObject({ failure: { failureClass: 'SOURCE_UNAVAILABLE' } });
    expect(rpc).toHaveBeenCalledWith(
      'qa_runtime_spec_checkpoint',
      expect.objectContaining({ p_run: 'run', p_failed: false }),
    );
    expect(rpc).toHaveBeenLastCalledWith(
      'qa_runtime_spec_checkpoint',
      expect.objectContaining({
        p_run: 'run',
        p_failed: true,
        p_receipt: expect.objectContaining({ failureClass: 'SOURCE_UNAVAILABLE' }),
      }),
    );
  });
  it('continues only database steps, never repeats source fetches', async () => {
    monitor.mockResolvedValueOnce({ checked: 1, unavailable: 0, receipts: [] });
    let steps = 0;
    const rpc = vi.fn(async (name: string) => ({
      data:
        name === 'qa_runtime_spec_context'
          ? { runId: 'run', brand: 'EXAMPLE' }
          : { done: ++steps === 2 },
      error: null,
    }));
    const before = monitor.mock.calls.length;
    await investigateVerifiedSpecSources({ rpc } as never, 'job', 'claimed');
    expect(steps).toBe(2);
    expect(monitor.mock.calls.length - before).toBe(1);
  });
});
