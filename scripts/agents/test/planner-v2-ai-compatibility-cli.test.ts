import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
const oldArguments = [...process.argv];
beforeEach(() => {
  vi.resetModules();
  process.argv = ['node', 'watcher-ai-automation-cli.ts', '--once'];
  vi.stubEnv('APP_ENV', 'qa');
  vi.stubEnv('SUPABASE_URL', 'https://shfsjyjxmgwnlexmdkcs.supabase.co');
  vi.stubEnv('WATCHER_AI_PROJECT_REF', 'shfsjyjxmgwnlexmdkcs');
  vi.stubEnv('WATCHER_AI_AUTOMATION_ENABLED', 'false');
  vi.stubEnv('BOOTSY_PLANNER_REQUIRE_EXPLICIT', 'true');
  vi.spyOn(console, 'log').mockImplementation(() => {});
  vi.spyOn(console, 'error').mockImplementation(() => {});
});
afterEach(() => {
  process.argv = [...oldArguments];
  process.exitCode = undefined;
  vi.unstubAllEnvs();
  vi.restoreAllMocks();
});
describe('AI compatibility binary under explicit epochs', () => {
  it.each([
    ['V1', '1'],
    ['DRAINING', '2'],
    ['V2', '3'],
    ['V1', '5'],
  ])(
    'keeps %s/%s physically free of claims, reservations and providers',
    async (authority, epoch) => {
      vi.stubEnv('BOOTSY_PLANNER_AUTHORITY', authority);
      vi.stubEnv('BOOTSY_PLANNER_EPOCH', epoch);
      await import('../watcher-ai-automation-cli');
      await vi.waitFor(() => expect(console.log).toHaveBeenCalledOnce());
      expect(JSON.parse(vi.mocked(console.log).mock.calls[0]![0])).toMatchObject({
        status: 'PAUSED',
        authority,
        epoch: Number(epoch),
        aiCalls: 0,
      });
      expect(console.error).not.toHaveBeenCalled();
    },
  );
  it('fails closed instead of reopening the legacy paid path', async () => {
    vi.stubEnv('BOOTSY_PLANNER_AUTHORITY', 'V2');
    vi.stubEnv('BOOTSY_PLANNER_EPOCH', '3');
    vi.stubEnv('WATCHER_AI_AUTOMATION_ENABLED', 'true');
    await import('../watcher-ai-automation-cli');
    await vi.waitFor(() =>
      expect(console.error).toHaveBeenCalledWith('WATCHER_AI_LEGACY_EXECUTION_FORBIDDEN'),
    );
    expect(console.log).not.toHaveBeenCalled();
    expect(process.exitCode).toBe(1);
  });
});
