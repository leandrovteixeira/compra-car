import { afterEach, describe, expect, it, vi } from 'vitest';
import { parseOperationalPolicy } from './flight-operational-policy';
import { flightAgents } from './flight-agent-labels';

const deps = vi.hoisted(() => ({
  identity: vi.fn(),
  editPolicy: vi.fn(),
  refresh: vi.fn(),
}));
vi.mock('@/auth/account-tier-server', () => ({ requireFeatureIdentity23C: deps.identity }));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: vi.fn() }));
vi.mock('@compra-car/adapter-supabase', () => ({
  createFlightControlAdapter: () => ({ editPolicy: deps.editPolicy }),
}));
vi.mock('next/cache', () => ({ revalidatePath: deps.refresh }));
vi.mock('next/navigation', () => ({
  redirect: (url: string) => {
    throw new Error(url);
  },
}));
import { changeOperationalPolicy } from './flight-operational-actions';

function budget(overrides: Record<string, string> = {}) {
  const data = new FormData();
  for (const [key, value] of Object.entries({
    operation: 'budget',
    revision: '1',
    reason: 'Ajuste local autorizado',
    confirmed: 'yes',
    monthUsd: '10',
    dayUsd: '1',
    agentDayUsd: '0.5',
    globalSlots: '1',
    jobUsd: '0.05',
    ...overrides,
  }))
    data.set(key, value);
  return data;
}

function configure(role = 'admin') {
  vi.stubEnv('APP_ENV', 'qa');
  vi.stubEnv('SUPABASE_URL', 'https://shfsjyjxmgwnlexmdkcs.supabase.co');
  vi.stubEnv('QA_FLIGHT_OPERATIONAL_POLICY_WRITES', 'true');
  vi.stubEnv('QA_FLIGHT_RUN_LAUNCHER', 'false');
  deps.identity.mockResolvedValue({ user: { id: 'session-actor' }, profile: { role } });
}

afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetAllMocks();
});

describe('Flight Control operational policy', () => {
  it('accepts only the eight canonical agent switches and requires confirmation', () => {
    for (const agent of flightAgents) {
      for (const enabled of ['false', 'true']) {
        expect(
          parseOperationalPolicy(budget({ operation: 'agent', agent: agent.key, enabled }))
            ?.changes,
        ).toEqual({ agent: agent.key, enabled: enabled === 'true' });
      }
    }
    expect(
      parseOperationalPolicy(budget({ operation: 'agent', agent: 'MODEL_YEAR', enabled: 'true' })),
    ).toBeNull();
    expect(
      parseOperationalPolicy(
        budget({ operation: 'agent', agent: 'WATCHER', enabled: 'false', confirmed: '' }),
      ),
    ).toBeNull();
  });

  it('dispatches an agent update only with the dedicated QA flag and the server actor', async () => {
    const form = budget({ operation: 'agent', agent: 'FIPE_DISCOVERY', enabled: 'false' });
    configure();
    vi.stubEnv('QA_FLIGHT_AGENT_CONTROLS_WRITES', 'false');
    await expect(changeOperationalPolicy(form)).rejects.toThrow('policyResult=disabled');
    expect(deps.editPolicy).not.toHaveBeenCalled();
    vi.stubEnv('QA_FLIGHT_AGENT_CONTROLS_WRITES', 'true');
    deps.editPolicy.mockResolvedValue(1);
    await expect(changeOperationalPolicy(form)).rejects.toThrow('policyResult=unchanged');
    expect(deps.editPolicy).toHaveBeenCalledWith({
      actorId: 'session-actor',
      expected: 1,
      reason: 'Ajuste local autorizado',
      changes: { agent: 'FIPE_DISCOVERY', enabled: false },
    });
  });

  it('requires explicit confirmation and rejects fractional concurrency', () => {
    expect(parseOperationalPolicy(budget({ confirmed: '' }))).toBeNull();
    expect(parseOperationalPolicy(budget({ globalSlots: '1.5' }))).toBeNull();
    expect(parseOperationalPolicy(budget({ monthUsd: '1500' }))).toBeNull();
  });

  it('validates modes independently of the frontend', () => {
    for (const mode of ['SUPERVISED', 'AUTONOMOUS']) {
      expect(
        parseOperationalPolicy(budget({ operation: 'gate', mode, paused: 'false' }))?.changes,
      ).toMatchObject({ mode });
    }
  });

  it('validates the full pilot envelope without a note', () => {
    const pilot = { dayUsd: '0.10', agentDayUsd: '0.10', reason: '' };
    expect(parseOperationalPolicy(budget(pilot))?.changes.jobUsd).toBe(0.05);
    for (const jobUsd of ['', '0', '0.100001', '0.0000001', 'NaN'])
      expect(parseOperationalPolicy(budget({ ...pilot, jobUsd }))).toBeNull();
  });
  it('writes through the audited RPC using the server identity and refreshes', async () => {
    configure('master');
    deps.editPolicy.mockResolvedValue(2);
    await expect(changeOperationalPolicy(budget({ actorId: 'forged-id' }))).rejects.toThrow(
      'policyResult=saved',
    );
    expect(deps.editPolicy).toHaveBeenCalledWith({
      actorId: 'session-actor',
      expected: 1,
      reason: 'Ajuste local autorizado',
      changes: { monthUsd: 10, dayUsd: 1, agentDayUsd: 0.5, globalSlots: 1, jobUsd: 0.05 },
    });
    expect(deps.refresh).toHaveBeenCalledWith('/admin/agents/flight-control');
  });

  it('rejects unauthorized profiles and keeps edits disabled when launch is enabled', async () => {
    configure('corporate');
    await expect(changeOperationalPolicy(budget())).rejects.toThrow('policyResult=denied');
    configure();
    vi.stubEnv('QA_FLIGHT_RUN_LAUNCHER', 'true');
    await expect(changeOperationalPolicy(budget())).rejects.toThrow('policyResult=disabled');
    expect(deps.editPolicy).not.toHaveBeenCalled();
  });

  it('reports a concurrent revision or bounds rejection', async () => {
    configure();
    deps.editPolicy.mockRejectedValueOnce({ message: 'COST_POLICY_STALE' });
    await expect(changeOperationalPolicy(budget())).rejects.toThrow('policyResult=stale');
    deps.editPolicy.mockRejectedValueOnce({ message: 'COST_POLICY_EDIT_INVALID' });
    await expect(changeOperationalPolicy(budget())).rejects.toThrow('policyResult=invalid');
  });
});
