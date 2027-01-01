'use server';

import {
  launchSourceMonitor,
  launchForceMmv,
  type AgentLaunchState,
} from '@/application/admin/agent-runner';
import { flightLaunchEnabled } from '@/application/admin/flight-control-model';

const readOnly: AgentLaunchState = {
  status: 'error',
  message: 'Flight Control em somente leitura. Novos jobs estão bloqueados.',
  jobId: null,
};

export async function launchSourceMonitorAction(
  _state: AgentLaunchState,
  data: FormData,
): Promise<AgentLaunchState> {
  if (!flightLaunchEnabled(process.env)) return readOnly;
  return launchSourceMonitor(data);
}

export async function launchForceMmvAction(
  _state: AgentLaunchState,
  data: FormData,
): Promise<AgentLaunchState> {
  if (!flightLaunchEnabled(process.env)) return readOnly;
  return launchForceMmv(data);
}
