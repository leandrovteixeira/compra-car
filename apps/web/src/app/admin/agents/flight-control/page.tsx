import Link from 'next/link';
import { canonicalVehicleBrand } from '@compra-car/core/agents';
import { loadAgentRuns } from '@/application/admin/agent-platform';
import { loadAgentJobs } from '@/application/admin/agent-runner';
import { loadBrandTargets } from '@/application/admin/brand-connectors';
import { loadAgentControlCenterSummary } from '@/application/admin/agent-control-center';
import { loadAgentHandoffSummary } from '@/application/admin/agent-handoff-summary';
import {
  readFlightCatalog,
  readFlightGateEvidence,
  readFlightPolicy,
} from '@/application/admin/flight-control';
import {
  flightArea,
  flightCatalogFilters,
  flightLaunchEnabled,
  gateFromPolicy,
  qaFlightProject,
} from '@/application/admin/flight-control-model';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { AgentHandoffPanel } from '@/components/admin/agent-handoff-panel';
import { AgentRunHistory } from '@/components/admin/agent-platform-views';
import { AgentControlCenterOverview } from '@/components/admin/agent-control-center-overview';
import { AgentRunLauncher } from '@/components/admin/agent-run-launcher';
import { AgentJobQueue } from '@/components/admin/agent-job-queue';
import { PageHeader } from '@/components/admin/page-header';
import { AgentFinancePanel } from '@/components/admin/agent-finance-panel';
import {
  FlightCatalogView,
  FlightNav,
  FlightPolicies,
  FlightStatus,
  GateSummary,
  reviewsPath,
} from '@/components/admin/flight-control-views';

const queryFailure = () => null;
type Search = Record<string, string | string[] | undefined>;

export default async function FlightControlPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const { profile } = await requireFeatureIdentity23C('agents', 'write');
  const params = await searchParams;
  const area = flightArea(params.area);
  const filters = flightCatalogFilters(params);
  const requestedPage = Number(params.page);
  const page =
    Number.isSafeInteger(requestedPage) && requestedPage > 0 && requestedPage <= 10000
      ? requestedPage
      : 1;
  const qa = process.env.APP_ENV === 'qa';
  const canLaunch = flightLaunchEnabled(process.env);
  const policy = await readFlightPolicy().catch(queryFailure);
  const canWrite =
    qaFlightProject(process.env) &&
    process.env.QA_FLIGHT_POLICY_WRITES === 'true' &&
    ['admin', 'master'].includes(String(profile.role).toLowerCase());
  const [summary, evidence, handoffs, catalog, jobs, runs, brandTargets] = await Promise.all([
    area === 'overview' ? loadAgentControlCenterSummary().catch(queryFailure) : null,
    area === 'overview' || area === 'exceptions'
      ? readFlightGateEvidence().catch(queryFailure)
      : null,
    area === 'overview' || area === 'exceptions'
      ? loadAgentHandoffSummary().catch(queryFailure)
      : null,
    area === 'catalog' || area === 'orchestration'
      ? readFlightCatalog(page, policy, filters).catch(queryFailure)
      : null,
    qa && (area === 'orchestration' || area === 'exceptions')
      ? loadAgentJobs(20).catch(queryFailure)
      : null,
    area === 'orchestration' ? loadAgentRuns({ limit: 20, offset: 0 }).catch(queryFailure) : null,
    canLaunch && area === 'policies' ? loadBrandTargets().catch(queryFailure) : null,
  ]);
  const launcherBrands = [
    ...new Set(
      brandTargets
        ?.filter(({ target }) => target.enabled)
        .map(({ target }) => canonicalVehicleBrand(target.brand)),
    ),
  ].sort((a, b) => a.localeCompare(b, 'pt-BR'));

  return (
    <>
      <PageHeader
        title="Flight Control"
        description="Operação, catálogo e configuração dos agentes."
        compact
      />
      <div className="mt-4 space-y-4" data-agent-workspace>
        <FlightNav area={area} />
        {area === 'overview' && (
          <>
            <GateSummary policy={policy} />
            {summary ? (
              <AgentControlCenterOverview summary={summary} />
            ) : (
              <FlightStatus>Indicadores operacionais indisponíveis.</FlightStatus>
            )}
            {handoffs ? (
              <AgentHandoffPanel summary={handoffs} />
            ) : (
              <FlightStatus>Handoffs indisponíveis.</FlightStatus>
            )}
          </>
        )}
        {(area === 'overview' || area === 'exceptions') && qa && (
          <section className="ui-form-section space-y-2">
            <h2 className="font-semibold">Decisões recentes do Global AI Gate</h2>
            {evidence === null ? (
              <FlightStatus>Registro do gate indisponível.</FlightStatus>
            ) : evidence.length ? (
              <ul className="space-y-1 text-sm">
                {evidence.map((decision, index) => (
                  <li key={index}>
                    {decision.agent} · {decision.result} · revisão {decision.policy_version ?? '—'}{' '}
                    · {decision.created_at}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-sm">Nenhuma decisão registrada.</p>
            )}
          </section>
        )}
        {(area === 'catalog' || area === 'orchestration') && (
          <FlightCatalogView
            data={catalog}
            page={page}
            area={area}
            gate={gateFromPolicy(policy)}
            filters={filters}
            jobs={jobs ?? []}
          />
        )}
        {area === 'orchestration' && (
          <section className="space-y-3">
            {qa &&
              (jobs ? (
                <AgentJobQueue items={jobs} />
              ) : (
                <FlightStatus>Fila de jobs indisponível.</FlightStatus>
              ))}
            {runs ? (
              <AgentRunHistory items={runs.items} />
            ) : (
              <FlightStatus>Histórico de execuções indisponível.</FlightStatus>
            )}
            <Link href="?area=orchestration" className="text-sm underline">
              Atualizar execuções
            </Link>
          </section>
        )}
        {area === 'budget' && (
          <>
            {policy && (
              <p className="ui-surface p-4 text-sm">
                Política r{policy.version} · US$ {policy.month_usd}/mês · US$ {policy.day_usd}/dia ·
                US$ {policy.agent_day_usd}/dia por agente
              </p>
            )}
            {qa ? (
              <AgentFinancePanel />
            ) : (
              <FlightStatus>Orçamento QA indisponível neste ambiente.</FlightStatus>
            )}
          </>
        )}
        {area === 'policies' && (
          <>
            <FlightPolicies policy={policy} canWrite={canWrite} result={params.result} />
            <section className="space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h2 className="font-semibold">Controles e fontes</h2>
                <Link
                  href="/admin/agents/brands"
                  className="ui-button ui-button--secondary ui-button--action"
                >
                  Administrar marcas
                </Link>
              </div>
              {canLaunch && brandTargets ? (
                <AgentRunLauncher brands={launcherBrands} />
              ) : (
                <FlightStatus>
                  {canLaunch
                    ? 'Lançador de execuções indisponível.'
                    : 'Lançamento de jobs desabilitado nesta visualização somente leitura.'}
                </FlightStatus>
              )}
            </section>
          </>
        )}
        {area === 'exceptions' && (
          <>
            <Link href={reviewsPath} className="text-sm underline">
              Abrir Revisões pendentes
            </Link>
            {qa &&
              (jobs ? (
                <AgentJobQueue
                  items={jobs.filter(
                    (job) => job.status === 'FAILED' || job.status === 'CANCELLED',
                  )}
                />
              ) : (
                <FlightStatus>Falhas recentes indisponíveis.</FlightStatus>
              ))}
            {handoffs ? (
              <AgentHandoffPanel summary={handoffs} />
            ) : (
              <FlightStatus>Handoffs indisponíveis.</FlightStatus>
            )}
            {qa && (
              <Link href="?area=budget" className="block text-sm underline">
                Consultar reservas e conciliações
              </Link>
            )}
          </>
        )}
      </div>
    </>
  );
}
