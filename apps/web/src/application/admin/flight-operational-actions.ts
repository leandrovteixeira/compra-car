'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { createFlightControlAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import {
  canEditAgentControls,
  canEditFlightOperations,
  parseOperationalPolicy,
} from './flight-operational-policy';

const path = '/admin/agents/flight-control';

export async function changeOperationalPolicy(form: FormData) {
  const area =
    form.get('operation') === 'budget'
      ? 'budget'
      : form.get('operation') === 'gate'
        ? 'overview'
        : 'policies';
  const target = path + '?area=' + area + '&policyResult=';
  const { user, profile } = await requireFeatureIdentity23C('agents', 'write');
  if (!['admin', 'master'].includes(String(profile.role).toLowerCase()))
    redirect(target + 'denied');
  if (!canEditFlightOperations(process.env)) redirect(target + 'disabled');
  if (
    ['agent', 'brand'].includes(String(form.get('operation'))) &&
    !canEditAgentControls(process.env)
  )
    redirect(target + 'disabled');
  const input = parseOperationalPolicy(form);
  if (!input) redirect(target + 'invalid');

  let result = 'unavailable';
  let savedRevision: number | undefined;
  try {
    const revision = await createFlightControlAdapter(createPrivilegedAdminClient()).editPolicy({
      ...input,
      actorId: user.id,
    });
    if (typeof revision === 'number' && revision > input.expected) {
      result = 'saved';
      savedRevision = revision;
    }
    if (['agent', 'brand'].includes(String(form.get('operation'))) && revision === input.expected)
      result = 'unchanged';
  } catch (error) {
    const message = (error as { message?: string } | null)?.message;
    if (message?.includes('COST_POLICY_STALE')) result = 'stale';
    else if (message?.includes('ACTOR_DENIED')) result = 'denied';
    else if (message?.includes('EDIT_LOCKED') || message?.includes('MODE_DENIED'))
      result = 'disabled';
    else if (message?.includes('EDIT_INVALID')) result = 'invalid';
  }
  revalidatePath(path);
  redirect(target + result + (savedRevision ? '&revision=' + savedRevision : ''));
}
