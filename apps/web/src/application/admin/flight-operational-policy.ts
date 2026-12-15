import { qaFlightProject } from './flight-control-model';
import { flightAgents } from './flight-agent-labels';

export const canEditFlightOperations = (env: Record<string, string | undefined>) =>
  qaFlightProject(env) &&
  env.QA_FLIGHT_OPERATIONAL_POLICY_WRITES === 'true' &&
  env.QA_FLIGHT_POLICY_WRITES !== 'true' &&
  env.QA_FLIGHT_RUN_LAUNCHER !== 'true';

export const canEditAgentControls = (env: Record<string, string | undefined>) =>
  canEditFlightOperations(env) && env.QA_FLIGHT_AGENT_CONTROLS_WRITES === 'true';

export function parseOperationalPolicy(form: FormData): {
  expected: number;
  reason: string;
  changes: Record<string, string | number | boolean>;
} | null {
  const expectedText = form.get('revision');
  const expected = Number(expectedText);
  const suppliedReason = form.get('reason');
  const reason =
    typeof suppliedReason === 'string' && suppliedReason.trim()
      ? suppliedReason.trim()
      : `Flight Control: ${String(form.get('operation') ?? 'alteração')} confirmado na UX`;
  if (
    typeof expectedText !== 'string' ||
    !/^[1-9][0-9]*$/u.test(expectedText) ||
    !Number.isSafeInteger(expected) ||
    reason.trim().length < 8 ||
    reason.trim().length > 500 ||
    form.get('confirmed') !== 'yes'
  )
    return null;
  const operation = form.get('operation');
  if (operation === 'brand') {
    const brand = form.get('brand');
    const enabled = form.get('enabled');
    const mode = form.get('mode');
    const agents = form.getAll('agents');
    if (
      typeof brand !== 'string' ||
      !brand.trim() ||
      brand.length > 100 ||
      !['true', 'false'].includes(String(enabled)) ||
      !['DISABLED', 'SHADOW', 'SUPERVISED', 'AUTONOMOUS', 'WATCH'].includes(String(mode)) ||
      agents.some((agent) => !flightAgents.some((a) => a.key === agent))
    )
      return null;
    return {
      expected,
      reason,
      changes: {
        brand: brand.trim().toUpperCase(),
        enabled: enabled === 'true',
        mode: String(mode),
        agents: [...new Set(agents)].join(','),
      },
    };
  }
  if (operation === 'agent') {
    const agent = form.get('agent');
    const enabled = form.get('enabled');
    if (
      !flightAgents.some((item) => item.key === agent) ||
      (enabled !== 'true' && enabled !== 'false')
    )
      return null;
    return {
      expected,
      reason: reason.trim(),
      changes: { agent: String(agent), enabled: enabled === 'true' },
    };
  }
  if (operation === 'gate') {
    const mode = form.get('mode');
    const paused = form.get('paused');
    const aiGate = form.get('aiGate');
    if (aiGate !== null && aiGate !== 'true' && aiGate !== 'false') return null;
    if (
      !['DISABLED', 'SHADOW', 'SUPERVISED', 'AUTONOMOUS'].includes(String(mode)) ||
      (paused !== 'true' && paused !== 'false')
    )
      return null;
    return {
      expected,
      reason: reason.trim(),
      changes: {
        mode: String(mode),
        paused: paused === 'true',
        ...(aiGate !== null ? { aiGate: aiGate === 'true' } : {}),
      },
    };
  }
  if (operation !== 'budget') return null;
  const keys = ['monthUsd', 'dayUsd', 'agentDayUsd', 'globalSlots', 'jobUsd'] as const;
  const values = keys.map((key) => {
    const raw = form.get(key);
    return typeof raw === 'string' && /^\d+(?:\.\d{1,6})?$/u.test(raw) ? Number(raw) : NaN;
  });
  if (
    values.some((value) => !Number.isFinite(value) || value <= 0) ||
    !Number.isSafeInteger(values[3]) ||
    values[0]! > 10 ||
    values[1]! > 1 ||
    values[2]! > 0.5 ||
    values[3] !== 1 ||
    values[4]! > values[2]! ||
    values[2]! > values[1]! ||
    values[1]! > values[0]!
  )
    return null;
  return {
    expected,
    reason: reason.trim(),
    changes: Object.fromEntries(keys.map((key, i) => [key, values[i]!])),
  };
}
