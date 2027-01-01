import 'server-only';
import { createFlightControlAdapter } from '@compra-car/adapter-supabase';

import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';

export type AgentFamilyHealth = Readonly<{
  key: 'BRAND' | 'MMV' | 'MODEL_YEAR' | 'WATCHER';
  label: string;
  status: 'HEALTHY' | 'ATTENTION' | 'IDLE';
  pending: number;
  lastActivityAt: string | null;
  detail: string;
}>;

export type AgentControlCenterSummary = Readonly<{
  pendingDecisions: number;
  operationalFailures: number;
  activeJobs: number;
  families: readonly AgentFamilyHealth[];
}>;

async function lastRunForTypes(
  client: ReturnType<typeof createPrivilegedAdminClient>,
  types: readonly string[],
) {
  const { data, error } = await client
    .from('agent_runs')
    .select('created_at,status,agent_type')
    .in('agent_type', types)
    .order('created_at', { ascending: false })
    .limit(1);
  if (error) throw new Error('AGENT_LAST_RUN_UNAVAILABLE');
  return data?.[0] ?? null;
}

export async function loadAgentControlCenterSummary(): Promise<AgentControlCenterSummary> {
  await requireFeatureIdentity23C('agents', 'write');
  const client = createPrivilegedAdminClient();

  const [pending, brandRun, mmvRun, yearRun, jobs] = await Promise.all([
    createFlightControlAdapter(client).readUnreviewedFindingCounts(),
    lastRunForTypes(client, ['BRAND_CONNECTOR']),
    lastRunForTypes(client, ['MMV_DISCOVERY']),
    lastRunForTypes(client, ['MODEL_YEAR', 'PRODUCT_YEAR']),
    client.from('agent_jobs').select('status').in('status', ['QUEUED', 'RUNNING']),
  ]);

  if (jobs.error) throw new Error('AGENT_ACTIVE_JOBS_UNAVAILABLE');
  const brandPending = pending.get('BRAND_CONNECTOR') ?? 0;
  const mmvPending = pending.get('MMV_DISCOVERY') ?? 0;
  const yearPending = (pending.get('MODEL_YEAR') ?? 0) + (pending.get('PRODUCT_YEAR') ?? 0);
  let watcherPending = 0;
  let watcherLastActivityAt: string | null = null;
  let watcherFailures = 0;
  let watcherStatus: AgentFamilyHealth['status'] = 'IDLE';
  let watcherDetail = 'Sem inteligência disponível para revisão.';

  if (process.env.APP_ENV === 'qa') {
    const [candidates, schedule, aiJobs] = await Promise.all([
      client.from('watcher_intelligence_candidates').select('event_key'),
      client
        .from('watcher_schedule_jobs')
        .select('status,completed_at,created_at,error_code')
        .order('created_at', { ascending: false })
        .limit(1),
      client
        .from('watcher_ai_revision_jobs')
        .select('state,finished_at,claimed_at,failure_code')
        .order('claimed_at', { ascending: false })
        .limit(10),
    ]);
    if (candidates.error || schedule.error || aiJobs.error)
      throw new Error('WATCHER_SUMMARY_UNAVAILABLE');
    watcherPending = candidates.data?.length ?? 0;
    const latestSchedule = schedule.data?.[0];
    watcherLastActivityAt = latestSchedule?.completed_at ?? latestSchedule?.created_at ?? null;
    watcherFailures = (aiJobs.data ?? []).filter((job) => job.state === 'FAILED').length;
    watcherStatus =
      latestSchedule?.status === 'COMPLETED' && watcherFailures === 0
        ? 'HEALTHY'
        : latestSchedule
          ? 'ATTENTION'
          : 'IDLE';
    watcherDetail =
      watcherFailures > 0
        ? watcherFailures + ' falha(s) recente(s) na etapa de inteligência.'
        : latestSchedule?.status === 'COMPLETED'
          ? 'Coleta e scheduler operacionais.'
          : 'Sem execução recente.';
  }

  const family = (
    key: AgentFamilyHealth['key'],
    label: string,
    pending: number,
    run: { created_at: string; status: string } | null,
    detail: string,
  ): AgentFamilyHealth => ({
    key,
    label,
    pending,
    lastActivityAt: run?.created_at ?? null,
    status: run ? (run.status === 'FAILED' ? 'ATTENTION' : 'HEALTHY') : 'IDLE',
    detail,
  });

  const families: AgentFamilyHealth[] = [
    family(
      'BRAND',
      'Brand Connector',
      brandPending,
      brandRun,
      'Fontes, domínios e identidade da marca.',
    ),
    family('MMV', 'MMV', mmvPending, mmvRun, 'Modelos, versões e reconciliação de identidade.'),
    family(
      'MODEL_YEAR',
      'Ano-modelo',
      yearPending,
      yearRun,
      'MODEL_YEAR histórico e PRODUCT_YEAR atual apresentados como uma família.',
    ),
    {
      key: 'WATCHER',
      label: 'Watcher',
      pending: watcherPending,
      lastActivityAt: watcherLastActivityAt,
      status: watcherStatus,
      detail: watcherDetail,
    },
  ];

  return {
    pendingDecisions: families.reduce((sum, item) => sum + item.pending, 0),
    operationalFailures: families.filter((item) => item.status === 'ATTENTION').length,
    activeJobs: jobs.data?.length ?? 0,
    families,
  };
}
