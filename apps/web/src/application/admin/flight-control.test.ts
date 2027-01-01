import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  flightArea,
  flightCatalogFilters,
  flightLaunchEnabled,
  gateFromPolicy,
  parsePolicyChange,
  proposalState,
  qaFlightProject,
} from './flight-control-model';

const deps = vi.hoisted(() => ({
  identity: vi.fn(),
  client: vi.fn(),
  policy: vi.fn(),
  pause: vi.fn(),
  save: vi.fn(),
  launchSource: vi.fn(),
  launchForce: vi.fn(),
}));
vi.mock('@/application/admin/agent-runner', () => ({
  launchSourceMonitor: deps.launchSource,
  launchForceMmv: deps.launchForce,
}));
vi.mock('@/auth/account-tier-server', () => ({ requireFeatureIdentity23C: deps.identity }));
vi.mock('@/auth/admin-client', () => ({ createPrivilegedAdminClient: deps.client }));
vi.mock('@compra-car/adapter-supabase', () => ({
  createFlightControlAdapter: () => ({ readPolicy: deps.policy, pause: deps.pause }),
  createBrandPlannerSupabaseAdapter: () => ({ recordSettings: deps.save }),
}));
vi.mock('next/navigation', () => ({
  redirect: (location: string) => {
    throw new Error(location);
  },
}));

import { changeFlightPolicy } from './flight-control-actions';
import { launchSourceMonitorAction, launchForceMmvAction } from '@/app/admin/agents/run-actions';

const policy = {
  version: 1,
  mode: 'DISABLED',
  paused: true,
  month_usd: 100,
  day_usd: 3,
  agent_day_usd: 1,
  global_slots: 3,
  brand_slots: 1,
  profiles: {},
};

function form(operation = 'pause') {
  const data = new FormData();
  data.set('operation', operation);
  data.set('revision', '1');
  data.set('reason', 'Teste local');
  data.set('actorId', 'fake');
  return data;
}

afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetAllMocks();
});

describe('Flight Control', () => {
  it('rejects direct launch actions before enqueueing in read-only QA', async () => {
    vi.stubEnv('APP_ENV', 'qa');
    vi.stubEnv('SUPABASE_URL', 'https://shfsjyjxmgwnlexmdkcs.supabase.co');
    vi.stubEnv('QA_FLIGHT_RUN_LAUNCHER', 'false');
    const state = { status: 'idle', message: '', jobId: null } as const;
    const request = new FormData();
    request.set('brand', 'Jeep');
    await expect(launchSourceMonitorAction(state, request)).resolves.toMatchObject({
      status: 'error',
    });
    await expect(launchForceMmvAction(state, request)).resolves.toMatchObject({ status: 'error' });
    expect(deps.launchSource).not.toHaveBeenCalled();
    expect(deps.launchForce).not.toHaveBeenCalled();
  });
  it('requires an explicit QA opt-in for the launch affordance', () => {
    const env = { APP_ENV: 'qa', SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co' };
    expect(flightLaunchEnabled(env)).toBe(false);
    expect(flightLaunchEnabled({ ...env, QA_FLIGHT_RUN_LAUNCHER: 'true' })).toBe(true);
    expect(
      flightLaunchEnabled({ ...env, APP_ENV: 'production', QA_FLIGHT_RUN_LAUNCHER: 'true' }),
    ).toBe(false);
  });

  it('normalizes catalog filters without admitting wildcard or malformed MY', () => {
    expect(
      flightCatalogFilters({ brand: ' Jeep* ', model: 'Compass', version: 'Sport%', my: '2027' }),
    ).toEqual({ brand: 'Jeep', model: 'Compass', version: 'Sport', my: '2027' });
    expect(flightCatalogFilters({ my: ['2027'] }).my).toBe('');
  });
  it('rejects unsupported areas and ambiguous environments', () => {
    expect(flightArea('budget')).toBe('budget');
    expect(flightArea('__proto__')).toBe('overview');
    expect(
      qaFlightProject({
        APP_ENV: 'qa',
        SUPABASE_URL: 'https://shfsjyjxmgwnlexmdkcs.supabase.co.example.com',
      }),
    ).toBe(false);
  });

  it('distinguishes OFF, missing data and review from policy blocks', () => {
    expect(gateFromPolicy(policy)).toBe('OFF');
    expect(gateFromPolicy(null)).toBe('Indisponível');
    expect(proposalState('DEPENDENCY_OR_REVIEW_BLOCKED', false, false, true, 'OFF')).toBe(
      'Aguardando revisão',
    );
    expect(proposalState('PRICE_COMPACT_PERMIT_REQUIRED', false, true, true, 'OFF')).toBe(
      'Bloqueado por política',
    );
    expect(proposalState('ELIGIBLE', false, true, false, 'OFF')).toContain('SHADOW');
  });

  it('rejects attempts to change the operating mode and invalid numeric input', () => {
    expect(parsePolicyChange(form('AUTONOMOUS'))).toBeNull();
    const data = form('planner');
    data.set('agePromotionMs', '1000000');
    data.set('maxBatchSize', '21');
    expect(parsePolicyChange(data)).toBeNull();
  });
});

describe('Flight Control policy action', () => {
  function configure(role = 'admin') {
    vi.stubEnv('APP_ENV', 'qa');
    vi.stubEnv('SUPABASE_URL', 'https://shfsjyjxmgwnlexmdkcs.supabase.co');
    vi.stubEnv('QA_FLIGHT_POLICY_WRITES', 'true');
    deps.identity.mockResolvedValue({ user: { id: 'verified-user' }, profile: { role } });
    deps.policy.mockResolvedValue(policy);
  }

  it('denies a non-administrative profile before using the backend', async () => {
    configure('corporate');
    await expect(changeFlightPolicy(form())).rejects.toThrow('result=denied');
    expect(deps.client).not.toHaveBeenCalled();
  });

  it('keeps writes off without the server feature flag', async () => {
    configure('master');
    vi.stubEnv('QA_FLIGHT_POLICY_WRITES', 'false');
    await expect(changeFlightPolicy(form())).rejects.toThrow('result=disabled');
    expect(deps.client).not.toHaveBeenCalled();
  });

  it('rejects a stale form without calling a write RPC', async () => {
    configure();
    deps.policy.mockResolvedValue({ ...policy, version: 2 });
    await expect(changeFlightPolicy(form())).rejects.toThrow('result=stale');
    expect(deps.pause).not.toHaveBeenCalled();
  });

  it('passes only the authenticated actor and handles a revision race at the write RPC', async () => {
    configure('master');
    deps.pause.mockRejectedValue({ message: 'COST_POLICY_STALE' });
    await expect(changeFlightPolicy(form())).rejects.toThrow('result=stale');
    expect(deps.pause).toHaveBeenCalledWith(1, 'verified-user', 'Teste local');
  });

  it('reports a failed policy read without writing', async () => {
    configure();
    deps.policy.mockRejectedValue(new Error('connection lost'));
    await expect(changeFlightPolicy(form())).rejects.toThrow('result=unavailable');
    expect(deps.pause).not.toHaveBeenCalled();
  });

  it('preserves fields outside the edit surface when saving a planner revision', async () => {
    configure();
    const settings = {
      agePromotionMs: 9000,
      maxBatchSize: 5,
      enabledStages: ['FIPE_DISCOVERY'],
      priorityByStage: { FIPE_DISCOVERY: 'P1' },
      limitsByStage: { FIPE_DISCOVERY: { maxAttempts: 2 } },
    };
    deps.policy.mockResolvedValue({ ...policy, profiles: { brandPlanner: settings } });
    const data = form('planner');
    data.set('agePromotionMs', '10000');
    data.set('maxBatchSize', '4');
    data.set('priority:FIPE_DISCOVERY', 'P0');
    await expect(changeFlightPolicy(data)).rejects.toThrow('result=saved');
    expect(deps.save).toHaveBeenCalledWith({
      expectedRevision: 1,
      actorId: 'verified-user',
      reason: 'Teste local',
      settings: {
        ...settings,
        agePromotionMs: 10000,
        maxBatchSize: 4,
        priorityByStage: { FIPE_DISCOVERY: 'P0' },
      },
    });
  });
});
