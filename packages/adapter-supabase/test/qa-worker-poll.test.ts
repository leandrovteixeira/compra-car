import { describe, expect, it, vi } from 'vitest';
import { pollFlightWorker } from '../src/qa-worker';

type WorkerDb = Parameters<typeof pollFlightWorker>[0];

describe('QA worker poll diagnostics', () => {
  it('preserves successful rows', async () => {
    const data = [{ id: 'job' }];
    const rpc = vi.fn().mockResolvedValue({ data, error: null });
    expect(await pollFlightWorker({ rpc } as unknown as WorkerDb)).toBe(data);
    expect(rpc).toHaveBeenCalledWith('qa_s28_flight_poll');
  });

  it('reports SQLSTATE and the planner stage without copying raw diagnostics', async () => {
    const rpc = vi.fn().mockResolvedValue({
      error: {
        code: '57014',
        message: 'password=secret',
        details: 'sqlstate=57014 stage=REPLAN_FINGERPRINT token=private',
        hint: 'https://user:password@example.com',
      },
    });
    const result = await pollFlightWorker({ rpc } as unknown as WorkerDb).catch((e: Error) => e);
    expect(result).toBeInstanceOf(Error);
    const message = (result as Error).message;
    expect(message).toContain('sqlstate=57014 stage=REPLAN_FINGERPRINT reason=STATEMENT_TIMEOUT');
    expect(message).toMatch(/durationMs=\d+$/);
    expect(message).not.toMatch(/secret|private|password|example/);
  });

  it('rejects arbitrary codes and stage names', async () => {
    const rpc = vi.fn().mockResolvedValue({
      error: { code: 'secret-code', details: 'stage=PASSWORD_SECRET' },
    });
    await expect(pollFlightWorker({ rpc } as unknown as WorkerDb)).rejects.toThrow(
      'sqlstate=UNKNOWN stage=FLIGHT_POLL reason=DATABASE_ERROR',
    );
  });
});
