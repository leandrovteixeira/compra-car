'use server';

import { redirect } from 'next/navigation';
import {
  createBrandPlannerSupabaseAdapter,
  createFlightControlAdapter,
} from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { parsePolicyChange, plannerProfile, qaFlightProject } from './flight-control-model';

const path = '/admin/agents/flight-control?area=policies&result=';

export async function changeFlightPolicy(form: FormData) {
  const { user, profile } = await requireFeatureIdentity23C('agents', 'write');
  if (!['admin', 'master'].includes(String(profile.role).toLowerCase())) redirect(path + 'denied');
  if (!qaFlightProject(process.env) || process.env.QA_FLIGHT_POLICY_WRITES !== 'true')
    redirect(path + 'disabled');
  const change = parsePolicyChange(form);
  if (!change) redirect(path + 'invalid');
  let result = 'saved';
  try {
    const client = createPrivilegedAdminClient();
    const adapter = createFlightControlAdapter(client);
    const current = await adapter.readPolicy();
    if (current?.version !== change.expected) result = current ? 'stale' : 'unavailable';
    else if (change.operation === 'pause') {
      await adapter.pause(change.expected, user.id, change.reason);
    } else {
      const settings = plannerProfile(current);
      if (!settings || !current.paused || !['DISABLED', 'SHADOW'].includes(current.mode)) {
        result = 'disabled';
      } else {
        const priorityByStage = { ...settings.priorityByStage };
        for (const stage of Object.keys(priorityByStage)) {
          priorityByStage[stage] = change.priorityByStage[stage] ?? priorityByStage[stage]!;
        }
        await createBrandPlannerSupabaseAdapter(client).recordSettings({
          expectedRevision: change.expected,
          actorId: user.id,
          reason: change.reason,
          settings: {
            ...settings,
            priorityByStage,
            maxBatchSize: change.maxBatchSize,
            agePromotionMs: change.agePromotionMs,
          },
        });
      }
    }
  } catch (error) {
    const message = (error as { message?: string } | null)?.message;
    result = message?.includes('COST_POLICY_STALE')
      ? 'stale'
      : message?.includes('ACTOR_DENIED')
        ? 'denied'
        : 'unavailable';
  }
  redirect(path + result);
}
