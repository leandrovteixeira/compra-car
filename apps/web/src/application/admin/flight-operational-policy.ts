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
  const reason = form.get('reason');
  if (
    typeof expectedText !== 'string' ||
    !/^[1-9][0-9]*$/u.test(expectedText) ||
    !Number.isSafeInteger(expected) ||
    typeof reason !== 'string' ||
    reason.trim().length < 8 ||
    reason.trim().length > 500 ||
    form.get('confirmed') !== 'yes'
  )
    return null;
  const operation = form.get('operation');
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
    if ((mode !== 'DISABLED' && mode !== 'SHADOW') || (paused !== 'true' && paused !== 'false'))
      return null;
    return { expected, reason: reason.trim(), changes: { mode, paused: paused === 'true' } };
  }
  if (operation !== 'budget') return null;
  const keys = ['monthUsd', 'dayUsd', 'agentDayUsd', 'globalSlots'] as const;
  const values = keys.map((key) => {
    const raw = form.get(key);
    return typeof raw === 'string' && /^\d+(?:\.\d{1,6})?$/u.test(raw) ? Number(raw) : NaN;
  });
  if (
    values.some((value) => !Number.isFinite(value) || value <= 0) ||
    !Number.isSafeInteger(values[3])
  )
    return null;
  return {
    expected,
    reason: reason.trim(),
    changes: Object.fromEntries(keys.map((key, i) => [key, values[i]!])),
  };
}
