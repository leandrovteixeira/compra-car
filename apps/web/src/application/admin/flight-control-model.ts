import type { FlightPolicy } from '@compra-car/adapter-supabase';

export const flightAreas = {
  overview: 'Visão geral',
  orchestration: 'Orquestração',
  catalog: 'Catálogo',
  budget: 'Orçamento',
  policies: 'Políticas',
  exceptions: 'Exceções',
} as const;

export function flightAgentEnabled(policy: FlightPolicy | null, agent: string) {
  const controls = policy?.profiles?.agentControls;
  if (!policy) return false;
  if (typeof controls !== 'object' || controls === null || !Object.hasOwn(controls, agent))
    return true;
  return (controls as Record<string, unknown>)[agent] === true;
}

export type FlightArea = keyof typeof flightAreas;
export function flightArea(value: unknown): FlightArea {
  return typeof value === 'string' && Object.hasOwn(flightAreas, value)
    ? (value as FlightArea)
    : 'overview';
}

export function qaFlightProject(env: Record<string, string | undefined>) {
  try {
    const endpoint = new URL(env.SUPABASE_URL ?? '');
    return env.APP_ENV === 'qa' && endpoint.origin === 'https://shfsjyjxmgwnlexmdkcs.supabase.co';
  } catch {
    return false;
  }
}

export function flightLaunchEnabled(env: Record<string, string | undefined>) {
  return qaFlightProject(env) && env.QA_FLIGHT_RUN_LAUNCHER === 'true';
}

export function flightCatalogFilters(params: Record<string, unknown>) {
  const filter = (value: unknown) =>
    typeof value === 'string'
      ? value
          .trim()
          .slice(0, 80)
          .replace(/[%*_\\]/gu, '')
      : '';
  const year = filter(params.my);
  return {
    brand: filter(params.brand),
    model: filter(params.model),
    version: filter(params.version),
    my: /^\d{4}$/u.test(year) ? year : '',
  };
}

export function gateFromPolicy(policy: FlightPolicy | null) {
  if (!policy) return 'Indisponível';
  if (policy.admission_enabled === false) return 'OFF';
  if (policy.paused || policy.mode === 'DISABLED') return 'OFF';
  if (policy.mode === 'SHADOW') return 'SHADOW';
  if (policy.mode === 'SUPERVISED') return 'Sujeito a autorização por envio';
  return 'ON';
}

export type PlannerProfile = Record<string, unknown> & {
  agePromotionMs: number;
  maxBatchSize: number;
  priorityByStage: Record<string, string>;
  enabledStages: string[];
};

export function plannerProfile(policy: FlightPolicy | null): PlannerProfile | null {
  const value = policy?.profiles?.brandPlanner as Partial<PlannerProfile> | undefined;
  if (
    !value ||
    !Number.isSafeInteger(value.agePromotionMs) ||
    !Number.isSafeInteger(value.maxBatchSize) ||
    !Array.isArray(value.enabledStages) ||
    !value.priorityByStage ||
    typeof value.priorityByStage !== 'object'
  )
    return null;
  return value as PlannerProfile;
}

export function parsePolicyChange(form: FormData) {
  const readNumber = (field: string) => {
    const value = form.get(field);
    return typeof value === 'string' && /^[1-9][0-9]{0,11}$/u.test(value) ? Number(value) : NaN;
  };
  const expected = readNumber('revision');
  const reason = String(form.get('reason') ?? '').trim();
  const operation = form.get('operation');
  if (!Number.isSafeInteger(expected) || !reason || reason.length > 500) return null;
  if (operation === 'pause') return { operation, expected, reason } as const;
  const agePromotionMs = readNumber('agePromotionMs');
  const maxBatchSize = readNumber('maxBatchSize');
  if (
    operation !== 'planner' ||
    !Number.isSafeInteger(agePromotionMs) ||
    !Number.isSafeInteger(maxBatchSize) ||
    maxBatchSize > 20
  )
    return null;
  const priorityByStage: Record<string, string> = {};
  for (const [key, value] of form) {
    if (!key.startsWith('priority:')) continue;
    if (typeof value !== 'string' || !['P0', 'P1', 'P2', 'P3'].includes(value)) return null;
    priorityByStage[key.slice('priority:'.length)] = value;
  }
  return { operation, expected, reason, agePromotionMs, maxBatchSize, priorityByStage } as const;
}

export function proposalState(
  reason: string,
  reviewBlocked: boolean,
  eligible: boolean,
  paid: boolean,
  gate: string,
) {
  if (reviewBlocked || reason.includes('REVIEW')) return 'Aguardando revisão';
  if (['BUDGET_EXHAUSTED', 'UNRECONCILED_RESERVATIONS'].includes(reason)) {
    return 'Bloqueio financeiro';
  }
  if (eligible && paid && gate === 'OFF') return 'Bloqueado por política';
  if (eligible) return 'Proposta elegível em SHADOW';
  if (reason === 'CURRENT_PUBLIC_PRICE_EXISTS' || reason === 'CANONICAL_MY_EXISTS')
    return 'Evidência vigente';
  return 'Bloqueado';
}
