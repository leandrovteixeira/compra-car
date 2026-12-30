import 'server-only';
import { createFlightControlAdapter, readWatcherChainHealth } from '@compra-car/adapter-supabase';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { flightAgents } from './flight-agent-labels';
import { qaFlightProject } from './flight-control-model';

export async function readFlightOverview() {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  const entries = await createFlightControlAdapter(
    createPrivilegedAdminClient(),
  ).readOperationalEvidence();
  const watcher = entries.schedule;
  const chain = await readWatcherChainHealth(createPrivilegedAdminClient()).catch(() => null);
  const watcherRuns = [
    ...(watcher
      ? [
          {
            status: String(watcher.status),
            date: String(watcher.completed_at ?? watcher.created_at),
          },
        ]
      : []),
    ...entries.watcherJobs.flatMap((job) => {
      const date = job.finished_at ?? job.claimed_at;
      return date ? [{ status: String(job.state), date: String(date) }] : [];
    }),
  ].sort((a, b) => Date.parse(b.date) - Date.parse(a.date));
  return flightAgents.map((agent) => {
    const matches = (code: string) => agent.types.some((type) => type === code);
    const execution = entries.runs
      .filter((run) => matches(run.agent_type))
      .sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at))[0];
    const queue =
      entries.jobs.filter((job) => job.status === 'QUEUED' && matches(job.job_type)).length +
      entries.handoffs.filter((item) => item.status === 'QUEUED' && matches(item.target_agent))
        .length +
      (agent.key === 'WATCHER'
        ? entries.watcherJobs.filter((job) => ['QUEUED', 'PENDING'].includes(job.state)).length
        : 0);
    const blocked = entries.handoffs.filter(
      (item) => item.status === 'EXHAUSTED' && matches(item.target_agent),
    ).length;
    const lastRun =
      agent.key === 'WATCHER'
        ? (watcherRuns[0] ?? null)
        : execution
          ? { status: String(execution.status), date: String(execution.created_at) }
          : null;
    const latestJob = entries.jobs
      .filter((j) => matches(j.job_type) && j.completed_at)
      .sort((a, b) => Date.parse(String(b.completed_at)) - Date.parse(String(a.completed_at)))[0];
    const last =
      latestJob &&
      (!lastRun || Date.parse(String(latestJob.completed_at)) > Date.parse(lastRun.date))
        ? { status: String(latestJob.status), date: String(latestJob.completed_at) }
        : lastRun;
    return {
      ...agent,
      queue,
      active:
        entries.jobs.filter((job) => job.status === 'RUNNING' && matches(job.job_type)).length +
        (agent.key === 'WATCHER'
          ? entries.watcherJobs.filter((job) => ['CLAIMED', 'RUNNING'].includes(job.state)).length
          : 0),
      blocked,
      last,
      health:
        agent.key === 'WATCHER'
          ? chain?.status === 'CURRENT'
            ? 'Saudável'
            : 'Atenção'
          : last?.status === 'FAILED'
            ? 'Atenção'
            : last?.status === 'COMPLETED' || last?.status === 'SUCCEEDED'
              ? 'Saudável'
              : 'Sem resultado conclusivo',
      running:
        entries.jobs.some((job) => job.status === 'RUNNING' && matches(job.job_type)) ||
        (agent.key === 'WATCHER' &&
          entries.watcherJobs.some((job) => ['CLAIMED', 'RUNNING'].includes(job.state))),
      chain: agent.key === 'WATCHER' ? chain : null,
    };
  });
}
export type FlightOverview = NonNullable<Awaited<ReturnType<typeof readFlightOverview>>>;
