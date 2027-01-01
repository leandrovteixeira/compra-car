import { afterEach, describe, it, expect, vi } from 'vitest';
const d = vi.hoisted(() => ({ identity: vi.fn(), save: vi.fn(), refresh: vi.fn() }));
vi.mock('@/auth/account-tier-server', () => ({ requireFeatureIdentity23C: d.identity }));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: vi.fn() }));
vi.mock('@compra-car/adapter-supabase', () => ({
  createFlightControlAdapter: () => ({ setSwitch: d.save, setSchedule: d.save }),
}));
vi.mock('next/cache', () => ({ revalidatePath: d.refresh }));
import { setFlightSwitch, setFlightSchedule } from './flight-switch-actions';
const input = { kind: 'brand' as const, key: 'Jeep', enabled: true, expected: 98 };
function setup(role = 'admin') {
  vi.stubEnv('APP_ENV', 'qa');
  vi.stubEnv('SUPABASE_URL', 'https://shfsjyjxmgwnlexmdkcs.supabase.co');
  vi.stubEnv('QA_FLIGHT_OPERATIONAL_POLICY_WRITES', 'true');
  vi.stubEnv('QA_FLIGHT_AGENT_CONTROLS_WRITES', 'true');
  d.identity.mockResolvedValue({ user: { id: 'real-session' }, profile: { role } });
}
afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetAllMocks();
});
describe('S28D direct switch persistence', () => {
  it('writes with server identity and returns a new revision without reason or confirmation input', async () => {
    setup();
    d.save.mockResolvedValue(99);
    expect(await setFlightSwitch(input)).toEqual({ ok: true, revision: 99 });
    expect(d.save).toHaveBeenCalledWith({ ...input, key: 'JEEP', actorId: 'real-session' });
    expect(d.refresh).toHaveBeenCalled();
  });
  it('denies unauthorized profiles and other environments', async () => {
    setup('public');
    expect(await setFlightSwitch(input)).toEqual({ ok: false, code: 'denied' });
    setup();
    vi.stubEnv('APP_ENV', 'production');
    expect(await setFlightSwitch(input)).toEqual({ ok: false, code: 'disabled' });
    expect(d.save).not.toHaveBeenCalled();
  });
  it('reports stale and failed persistence so the client can revert the optimistic switch', async () => {
    setup();
    d.save.mockRejectedValueOnce({ message: 'COST_POLICY_STALE' });
    expect(await setFlightSwitch(input)).toEqual({ ok: false, code: 'stale' });
    d.save.mockRejectedValueOnce(new Error('network'));
    expect(await setFlightSwitch(input)).toEqual({ ok: false, code: 'unavailable' });
  });
  it('rejects unknown agents, non-boolean input and invalid revisions', async () => {
    setup();
    expect((await setFlightSwitch({ ...input, kind: 'agent', key: 'UNKNOWN' })).ok).toBe(false);
    expect((await setFlightSwitch({ ...input, expected: -1 })).ok).toBe(false);
    expect((await setFlightSwitch({ ...input, enabled: 'true' as unknown as boolean })).ok).toBe(
      false,
    );
    expect(d.save).not.toHaveBeenCalled();
  });
});

describe('Agenda por agente', () => {
  it.each([0, 1, 2, 3, 4, 6, 8, 12, 24])(
    'persists %i runs per day without changing the anchor',
    async (frequency) => {
      setup();
      d.save.mockResolvedValue(99);
      const change = { expected: 98, key: 'BRAND_CONNECTOR', frequency, hour: 23, autoRun: false };
      expect(await setFlightSchedule(change)).toEqual({ ok: true, revision: 99 });
      expect(d.save).toHaveBeenCalledWith({ ...change, actorId: 'real-session' });
    },
  );
  it.each([5, 7, 9, 23, 25, 1.5])('rejects unsupported frequency %i', async (frequency) => {
    setup();
    expect(
      await setFlightSchedule({ expected: 98, key: 'WATCHER', frequency, hour: 0, autoRun: true }),
    ).toEqual({ ok: false, code: 'invalid' });
    expect(d.save).not.toHaveBeenCalled();
  });
});
