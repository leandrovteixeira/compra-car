import Link from 'next/link';
import { AGENT_TYPES } from '@compra-car/core/agent-platform';
import { loadAgentRuns } from '@/application/admin/agent-platform';
import { loadAgentJobs } from '@/application/admin/agent-runner';
import { loadQaAgentFinance } from '@/application/admin/agent-finance';
import { loadAgentHandoffSummary } from '@/application/admin/agent-handoff-summary';
import {
  readFlightCatalog,
  readFlightGateEvidence,
  readFlightPolicy,
  readFlightPolicyHistory,
} from '@/application/admin/flight-control';
import { readFlightOverview } from '@/application/admin/flight-control-overview';
import { flightAgents, statusLabel } from '@/application/admin/flight-agent-labels';
import {
  flightArea,
  flightCatalogFilters,
  gateFromPolicy,
  plannerProfile,
} from '@/application/admin/flight-control-model';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import {
  canEditAgentControls,
  canEditFlightOperations,
} from '@/application/admin/flight-operational-policy';
import {
  FlightGlobalControl,
  OperationalPolicyFeedback,
} from '@/components/admin/flight-policy-controls';
import { AgentHandoffPanel } from '@/components/admin/agent-handoff-panel';
import { AgentRunHistory } from '@/components/admin/agent-platform-views';
import { AgentJobQueue } from '@/components/admin/agent-job-queue';
import { PageHeader } from '@/components/admin/page-header';
import { FlightCatalogMatrix } from '@/components/admin/flight-catalog-matrix';
import {
  FlightBudgetV2,
  FlightExceptionsV2,
  FlightOverviewV2,
  FlightPoliciesV2,
} from '@/components/admin/flight-control-v2';
import {
  FlightCatalogView,
  FlightNav,
  FlightStatus,
  reviewsPath,
} from '@/components/admin/flight-control-views';

const unavailable = () => null;
type Search = Record<string, string | string[] | undefined>;

export default async function FlightControlPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const { profile } = await requireFeatureIdentity23C('agents', 'write');
  const params = await searchParams;
  const area = flightArea(params.area);
  const agent = flightAgents.find((item) => item.key === params.agent);
  const runType = AGENT_TYPES.find((type) => type === agent?.key);
  const matchAgent = (type: string) =>
    !agent || agent.types.some((candidate) => candidate === type);
  const filters = flightCatalogFilters(params);
  const requestedPage = Number(params.page);
  const page =
    Number.isSafeInteger(requestedPage) && requestedPage > 0 && requestedPage <= 10000
      ? requestedPage
      : 1;
  const policy = await readFlightPolicy().catch(unavailable);
  const editable =
    policy !== null &&
    ['DISABLED', 'SHADOW'].includes(policy.mode) &&
    ['admin', 'master'].includes(String(profile.role).toLowerCase()) &&
    canEditFlightOperations(process.env);
  const [summary, evidence, handoffs, catalog, jobs, runs, budgets, history] = await Promise.all([
    area === 'overview' ? readFlightOverview().catch(unavailable) : null,
    area === 'exceptions' ? readFlightGateEvidence().catch(unavailable) : null,
    area === 'orchestration' || area === 'exceptions'
      ? loadAgentHandoffSummary().catch(unavailable)
      : null,
    area === 'catalog' || area === 'orchestration' || (area === 'budget' && plannerProfile(policy))
      ? readFlightCatalog(page, policy, filters, area === 'catalog' ? 50 : 10).catch(unavailable)
      : null,
    process.env.APP_ENV === 'qa' && (area === 'orchestration' || area === 'exceptions')
      ? loadAgentJobs(20, area === 'orchestration' && agent ? agent.types : undefined).catch(
          unavailable,
        )
      : null,
    area === 'orchestration'
      ? loadAgentRuns({ limit: 20, offset: 0, agentType: runType }).catch(unavailable)
      : null,
    area === 'budget' || area === 'exceptions' ? loadQaAgentFinance().catch(unavailable) : null,
    area === 'policies' ? readFlightPolicyHistory().catch(unavailable) : null,
  ]);
  const eligiblePaidStages =
    new Set(
      (catalog?.items ?? []).flatMap((row) =>
        (row.receipts ?? []).flatMap((receipt) =>
          receipt.state === 'available' &&
          receipt.paid &&
          receipt.eligible &&
          !receipt.reviewBlocked
            ? [receipt.agent]
            : [],
        ),
      ),
    ).size || null;
  const filteredHandoffs =
    agent && handoffs
      ? handoffs.items.filter(
          (item) => matchAgent(item.sourceAgent) || matchAgent(item.targetAgent),
        )
      : handoffs?.items;
  const orchestrationCatalog =
    agent && catalog
      ? {
          ...catalog,
          items: catalog.items.map((row) => ({
            ...row,
            receipts: row.receipts?.filter((receipt) => matchAgent(receipt.agent)) ?? null,
          })),
        }
      : catalog;
  return (
    <>
      <PageHeader
        title="Flight Control"
        description="Operação, catálogo e configuração dos agentes."
        compact
      />
      <div className="mt-4 space-y-4" data-agent-workspace>
        <FlightNav area={area} />
        <FlightGlobalControl
          key={policy?.version ?? 'unavailable'}
          policy={policy}
          editable={editable}
        />
        <OperationalPolicyFeedback result={params.policyResult} />
        {area === 'overview' && (
          <>
            <FlightOverviewV2 data={summary} policy={policy} />
          </>
        )}
        {area === 'catalog' && <FlightCatalogMatrix data={catalog} page={page} />}
        {area === 'orchestration' && (
          <>
            <form method="get" className="flex flex-wrap items-end gap-2">
              <input type="hidden" name="area" value="orchestration" />
              <label className="ui-label">
                Agente
                <select className="ui-field" name="agent" defaultValue={agent?.key ?? ''}>
                  <option value="">Todos</option>
                  {flightAgents.map((item) => (
                    <option key={item.key} value={item.key}>
                      {item.label}
                    </option>
                  ))}
                </select>
              </label>
              <button className="ui-button ui-button--secondary ui-button--action">Filtrar</button>
            </form>
            <FlightCatalogView
              data={orchestrationCatalog}
              page={page}
              area="orchestration"
              gate={gateFromPolicy(policy)}
              filters={filters}
              jobs={jobs ?? []}
              agent={agent?.key}
            />
            {jobs ? (
              <AgentJobQueue items={jobs} />
            ) : (
              <FlightStatus>Fila de jobs indisponível.</FlightStatus>
            )}
            {runs ? (
              <AgentRunHistory
                items={runs.items.filter((item) => matchAgent(item.run.agentType))}
              />
            ) : (
              <FlightStatus>Histórico de execuções indisponível.</FlightStatus>
            )}
            {handoffs && filteredHandoffs ? (
              <AgentHandoffPanel
                summary={
                  agent
                    ? {
                        total: filteredHandoffs.length,
                        queued: filteredHandoffs.filter((item) => item.status === 'QUEUED').length,
                        blocked: filteredHandoffs.filter((item) =>
                          ['BLOCKED', 'EXHAUSTED'].includes(item.status),
                        ).length,
                        completed: filteredHandoffs.filter((item) => item.status === 'COMPLETED')
                          .length,
                        items: filteredHandoffs,
                      }
                    : handoffs
                }
              />
            ) : (
              <FlightStatus>Delegações indisponíveis.</FlightStatus>
            )}
          </>
        )}
        {area === 'budget' && (
          <FlightBudgetV2
            key={policy?.version ?? 'unavailable'}
            policy={policy}
            budgets={budgets}
            editable={editable}
            eligiblePaidStages={eligiblePaidStages}
          />
        )}
        {area === 'policies' && (
          <FlightPoliciesV2
            policy={policy}
            history={history}
            agentControlsEditable={editable && canEditAgentControls(process.env)}
          />
        )}
        {area === 'exceptions' && (
          <>
            <Link href={reviewsPath} className="text-sm underline">
              Abrir Revisões pendentes
            </Link>
            <FlightExceptionsV2 jobs={jobs} handoffs={handoffs} budgets={budgets} />
            <details className="ui-surface p-4 text-sm">
              <summary className="cursor-pointer font-medium">
                Decisões recentes do Global AI Gate
              </summary>
              {evidence ? (
                evidence.length ? (
                  <ul className="mt-2 space-y-1">
                    {evidence.map((decision, index) => (
                      <li key={index}>
                        {decision.agent} · {statusLabel(decision.result)} ({decision.result}) ·
                        revisão {decision.policy_version ?? '—'} · {decision.created_at}
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p>Nenhuma decisão registrada.</p>
                )
              ) : (
                <p>Registro do gate indisponível.</p>
              )}
            </details>
          </>
        )}
      </div>
    </>
  );
}
