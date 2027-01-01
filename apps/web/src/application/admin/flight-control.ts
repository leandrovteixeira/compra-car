import 'server-only';

import { catalogCompletion } from '@compra-car/agents/catalog-completion';

import {
  createBrandPlannerSupabaseAdapter,
  createFlightControlAdapter,
  readAutonomyCoverage,
  type FlightPolicy,
} from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import {
  flightAgentEnabled,
  plannerProfile,
  qaFlightProject,
  type flightCatalogFilters,
} from './flight-control-model';

type Receipt = {
  eligibility: boolean | string;
  reviewBlocked?: boolean;
  reason?: string;
  evidenceVersion: string;
};

export async function readFlightPolicy() {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  return createFlightControlAdapter(createPrivilegedAdminClient()).readPolicy();
}

export async function readFlightBrands() {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  return createFlightControlAdapter(createPrivilegedAdminClient()).readBrands();
}

export async function readFlightReplanIncidents() {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  return createFlightControlAdapter(createPrivilegedAdminClient()).readReplanIncidents();
}

export async function readFlightExecutions(filters: Record<string, string>, page: number) {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  const date = (v: string | undefined) =>
    v && /^\d{4}-\d{2}-\d{2}$/u.test(v) && Number.isFinite(Date.parse(v)) ? v : undefined;
  const end = date(filters.until);
  return createFlightControlAdapter(createPrivilegedAdminClient()).readExecutions({
    agent: filters.agent || undefined,
    brand: filters.brand || undefined,
    status: ['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED', 'CANCELLED'].includes(filters.status ?? '')
      ? filters.status
      : undefined,
    since: date(filters.since),
    until: end ? new Date(Date.parse(end) + 86400000).toISOString() : undefined,
    ascending: filters.order === 'asc',
    page,
  });
}

export async function readFlightGateEvidence() {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  return createFlightControlAdapter(createPrivilegedAdminClient()).readGateEvidence();
}

export async function readFlightPolicyHistory() {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  return createFlightControlAdapter(createPrivilegedAdminClient()).readPolicyHistory();
}

export async function readFlightCatalog(
  page: number,
  policy: FlightPolicy | null,
  filters: ReturnType<typeof flightCatalogFilters>,
  size = 10,
) {
  await requireFeatureIdentity23C('agents', 'write');
  if (!qaFlightProject(process.env)) return null;
  const client = createPrivilegedAdminClient();
  const adapter = createFlightControlAdapter(client);
  const planner = createBrandPlannerSupabaseAdapter(client);
  const [catalog, coverage] = await Promise.all([
    adapter.readCatalog(page, filters, size),
    readAutonomyCoverage(client).catch(() => null),
  ]);
  const settings = plannerProfile(policy);
  const items = await Promise.all(
    catalog.items.map(async (row) => {
      const target = {
        mmvId: row.id,
        model: row.model,
        version: row.version,
        modelYear: row.year,
        productId: row.productId,
      };
      const stages =
        row.year === null
          ? ['FIPE_DISCOVERY', 'PRODUCT_YEAR']
          : row.productId !== null
            ? ['PRICE_INTELLIGENCE', 'SPEC_INTELLIGENCE']
            : [];
      const receipts = settings
        ? await Promise.all(
            stages
              .filter((agent) => settings.enabledStages.includes(agent))
              .map(async (agent) => {
                try {
                  const receipt = (
                    agent === 'FIPE_DISCOVERY'
                      ? await planner.readFipeProposal(row.id)
                      : await planner.readStageProposal({ agent, brand: row.brand, target })
                  ) as Receipt | null;
                  if (!receipt?.evidenceVersion) return { agent, state: 'missing' } as const;
                  return {
                    agent,
                    state: 'available',
                    evidenceVersion: receipt.evidenceVersion,
                    paid: agent !== 'FIPE_DISCOVERY',
                    eligible:
                      flightAgentEnabled(policy, agent) &&
                      (receipt.eligibility === true ||
                        (agent === 'FIPE_DISCOVERY' &&
                          receipt.eligibility === 'ELIGIBLE' &&
                          receipt.reviewBlocked === false)),
                    reviewBlocked: receipt.reviewBlocked === true,
                    reason: flightAgentEnabled(policy, agent)
                      ? (receipt.reason ?? String(receipt.eligibility))
                      : 'AGENT_ADMISSION_DISABLED',
                    priority: settings.priorityByStage[agent] ?? null,
                  } as const;
                } catch {
                  return { agent, state: 'unavailable' } as const;
                }
              }),
          )
        : null;
      const completion =
        row.validSpecIds === null
          ? null
          : catalogCompletion({
              mmvId: row.id,
              productId: row.productId ?? undefined,
              modelYear: row.year,
              validSpecIds: row.validSpecIds,
              applicability: null,
              pendingReviews:
                receipts?.filter(
                  (receipt) => receipt.state === 'available' && receipt.reviewBlocked,
                ).length ?? 0,
              source: 'Catálogo de especificações do produto',
              updatedAt: row.specUpdatedAt,
            });
      return { ...row, receipts, completion };
    }),
  );
  return { ...catalog, items, ...(coverage ? { coverage } : {}) };
}

export type FlightCatalog = NonNullable<Awaited<ReturnType<typeof readFlightCatalog>>>;
