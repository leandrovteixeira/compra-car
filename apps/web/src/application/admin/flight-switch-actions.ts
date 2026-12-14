'use server';

import { flightFrequencies } from './flight-frequencies';
import { revalidatePath } from 'next/cache';
import { createFlightControlAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { canEditAgentControls } from './flight-operational-policy';
import { flightAgents } from './flight-agent-labels';

export type FlightSwitchResult =
  | { ok: true; revision: number }
  | { ok: false; code: 'denied' | 'disabled' | 'invalid' | 'stale' | 'unavailable' };
export async function setFlightSwitch(input: {
  expected: number;
  kind: 'agent' | 'brand';
  key: string;
  enabled: boolean;
}): Promise<FlightSwitchResult> {
  const { user, profile } = await requireFeatureIdentity23C('agents', 'write');
  if (!['admin', 'master'].includes(String(profile.role).toLowerCase()))
    return { ok: false, code: 'denied' };
  if (!canEditAgentControls(process.env)) return { ok: false, code: 'disabled' };
  if (
    !input ||
    !Number.isSafeInteger(input.expected) ||
    input.expected < 1 ||
    typeof input.enabled !== 'boolean' ||
    !['agent', 'brand'].includes(input.kind) ||
    typeof input.key !== 'string' ||
    !input.key.trim() ||
    input.key.length > 100 ||
    (input.kind === 'agent' && !flightAgents.some((a) => a.key === input.key))
  )
    return { ok: false, code: 'invalid' };
  try {
    const revision = await createFlightControlAdapter(createPrivilegedAdminClient()).setSwitch({
      ...input,
      key: input.key.trim().toUpperCase(),
      actorId: user.id,
    });
    if (typeof revision !== 'number' || revision < input.expected)
      return { ok: false, code: 'unavailable' };
    revalidatePath('/admin/agents/flight-control');
    return { ok: true, revision };
  } catch (error) {
    const message = (error as { message?: string })?.message ?? '';
    return {
      ok: false,
      code: message.includes('COST_POLICY_STALE')
        ? 'stale'
        : message.includes('ACTOR_DENIED')
          ? 'denied'
          : message.includes('EDIT_INVALID')
            ? 'invalid'
            : 'unavailable',
    };
  }
}

export async function setFlightSchedule(input: {
  expected: number;
  key: string;
  frequency: number;
  hour: number;
  autoRun: boolean;
}): Promise<FlightSwitchResult> {
  const { user, profile } = await requireFeatureIdentity23C('agents', 'write');
  if (!['admin', 'master'].includes(String(profile.role).toLowerCase()))
    return { ok: false, code: 'denied' };
  if (!canEditAgentControls(process.env)) return { ok: false, code: 'disabled' };
  if (
    !input ||
    !Number.isSafeInteger(input.expected) ||
    !flightAgents.some((a) => a.key === input.key) ||
    !flightFrequencies.some((n) => n === input.frequency) ||
    !Number.isInteger(input.hour) ||
    input.hour < 0 ||
    input.hour > 23 ||
    typeof input.autoRun !== 'boolean'
  )
    return { ok: false, code: 'invalid' };
  try {
    const revision = await createFlightControlAdapter(createPrivilegedAdminClient()).setSchedule({
      ...input,
      actorId: user.id,
    });
    if (typeof revision !== 'number' || revision < input.expected)
      return { ok: false, code: 'unavailable' };
    revalidatePath('/admin/agents/flight-control');
    return { ok: true, revision };
  } catch {
    return { ok: false, code: 'unavailable' };
  }
}
