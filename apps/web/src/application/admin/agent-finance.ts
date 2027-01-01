import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { createFlightControlAdapter } from '@compra-car/adapter-supabase';

type Reservation = {
  id: string;
  status: string;
  reservedUsd: number;
  settledUsd: number | null;
  settlementSource: string | null;
  estimatedUsd: number | null;
  calls: number | null;
  searches: number | null;
  jobId: string | null;
  runId: string | null;
};

export type Budget = {
  budgetKey: string;
  capUsd: number;
  availableUsd: number;
  committedUsd: number;
  reservations: Reservation[];
};

export async function loadQaAgentFinance(): Promise<Budget[] | null> {
  if (process.env.APP_ENV !== 'qa') return null;
  await requireFeatureIdentity23C('agents', 'read');
  const client = createPrivilegedAdminClient();
  const keys = await client
    .from('agent_spend_budgets')
    .select('budget_key')
    .like('budget_key', 'qa:%')
    .order('budget_key');
  if (keys.error) throw new Error('COST_SNAPSHOT_UNAVAILABLE');
  const budgets = await Promise.all(
    (keys.data ?? []).map(({ budget_key }) =>
      client.rpc('qa_agent_spend_snapshot', { p_budget_key: budget_key }),
    ),
  );
  if (budgets.some((result) => result.error || !result.data))
    throw new Error('COST_SNAPSHOT_UNAVAILABLE');
  return budgets.map((result) => result.data as Budget);
}

export async function loadFlightLedgerJobs(budgets: readonly Budget[]) {
  await requireFeatureIdentity23C('agents', 'read');
  if (process.env.APP_ENV !== 'qa') return [];
  const ids = [
    ...new Set(
      budgets.flatMap((budget) =>
        budget.reservations.flatMap((row) => (row.jobId ? [row.jobId] : [])),
      ),
    ),
  ];
  return createFlightControlAdapter(createPrivilegedAdminClient()).readLedgerJobs(ids);
}

export async function loadFlightLedgerRuns(budgets: readonly Budget[]) {
  await requireFeatureIdentity23C('agents', 'read');
  if (process.env.APP_ENV !== 'qa') return new Map<string, string>();
  const ids = [
    ...new Set(
      budgets.flatMap((budget) =>
        budget.reservations.flatMap((row) => (row.runId ? [row.runId] : [])),
      ),
    ),
  ];
  return createFlightControlAdapter(createPrivilegedAdminClient()).readLedgerRuns(ids);
}
