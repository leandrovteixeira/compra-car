import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const rpc = vi.hoisted(() => vi.fn());
vi.mock('@compra-car/adapter-supabase', () => ({
  createLegacySupabaseClient: () => ({ rpc }),
}));

beforeEach(() => {
  vi.resetModules();
  vi.useFakeTimers();
  vi.setSystemTime(new Date('2026-12-20T11:06:37Z'));
  vi.stubEnv('APP_ENV', 'qa');
  vi.stubEnv('SUPABASE_URL', 'https://shfsjyjxmgwnlexmdkcs.supabase.co');
  vi.stubEnv('SUPABASE_SERVER_KEY', 'test-only');
  vi.stubEnv('WATCHER_SCHEDULER_ENQUEUE_ENABLED', 'true');
  vi.spyOn(console, 'log').mockImplementation(() => {});
  vi.spyOn(console, 'error').mockImplementation(() => {});
  rpc.mockReset().mockResolvedValue({ data: [], error: null });
  vi.stubEnv('WATCHER_SCHEDULER_CONTRACT', 'LEGACY');
});
afterEach(() => {
  process.exitCode = undefined;
  vi.unstubAllEnvs();
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe('Watcher scheduler CLI', () => {
  it('uses bounded recovery admission outside legacy clock slots and exposes a disabled policy', async () => {
    vi.stubEnv('WATCHER_SCHEDULER_CONTRACT', 'RECOVERY_V1');
    vi.setSystemTime(new Date('2026-12-30T17:00:00Z'));
    rpc.mockResolvedValue({
      data: { status: 'BLOCKED_AGENT_DISABLED', inserted: 0, aiCalls: 0 },
      error: null,
    });
    await import('../watcher-scheduler-cli');
    await vi.waitFor(() => expect(console.log).toHaveBeenCalledOnce());
    expect(rpc).toHaveBeenCalledWith('qa_watcher_schedule_tick');
    expect(JSON.parse(vi.mocked(console.log).mock.calls[0]![0])).toMatchObject({
      status: 'BLOCKED_AGENT_DISABLED',
      enqueueEnabled: true,
      aiCalls: 0,
    });
  });
  it('exits normally when SQL denies admission, with the same behavior after restart', async () => {
    for (let restart = 0; restart < 2; restart++) {
      vi.resetModules();
      await import('../watcher-scheduler-cli');
      await vi.waitFor(() => expect(console.log).toHaveBeenCalledTimes(restart + 1));
      expect(process.exitCode).toBeUndefined();
    }
    expect(rpc).toHaveBeenCalledWith('watcher_enqueue_schedule_job', {
      p_source_id: 'motor1-br-pilot',
      p_window_utc: '2026-12-20T11:00:00+00:00',
    });
    expect(JSON.parse(vi.mocked(console.log).mock.calls[0]![0])).toMatchObject({
      status: 'SKIPPED',
      reason: 'POLICY_OR_WINDOW_NOT_ADMITTED',
      aiCalls: 0,
    });
  });
  it.each(['paused', 'outside-window'])('does not call SQL when %s', async (mode) => {
    if (mode === 'paused') vi.stubEnv('WATCHER_SCHEDULER_ENQUEUE_ENABLED', 'false');
    else vi.setSystemTime(new Date('2026-12-20T20:00:00Z'));
    await import('../watcher-scheduler-cli');
    expect(rpc).not.toHaveBeenCalled();
    expect(process.exitCode).toBeUndefined();
    expect(console.log).toHaveBeenCalledOnce();
  });
  it.each([
    [{ data: null, error: null }, 'WATCHER_SCHEDULER_RECEIPT_INVALID'],
    [{ data: null, error: { message: 'private diagnostic' } }, 'WATCHER_SCHEDULER_ENQUEUE_FAILED'],
  ])('preserves genuine errors without exposing database details', async (response, code) => {
    rpc.mockResolvedValue(response);
    await import('../watcher-scheduler-cli');
    await vi.waitFor(() => expect(console.error).toHaveBeenCalledWith(code));
    expect(process.exitCode).toBe(1);
    expect(console.log).not.toHaveBeenCalled();
  });
  it('refuses another environment before accessing the database', async () => {
    vi.stubEnv('APP_ENV', 'production');
    await import('../watcher-scheduler-cli');
    await vi.waitFor(() => expect(console.error).toHaveBeenCalledWith('WATCHER_SCHEDULER_QA_ONLY'));
    expect(rpc).not.toHaveBeenCalled();
  });
});
