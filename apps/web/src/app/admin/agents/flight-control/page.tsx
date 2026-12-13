import Link from 'next/link';
import { loadAgentJobs } from '@/application/admin/agent-runner';
import { loadQaAgentFinance } from '@/application/admin/agent-finance';
import { loadAgentHandoffSummary } from '@/application/admin/agent-handoff-summary';
import {
  readFlightCatalog,
  readFlightBrands,
  readFlightReplanIncidents,
  readFlightExecutions,
  readFlightGateEvidence,
  readFlightPolicy,
  readFlightPolicyHistory,
} from '@/application/admin/flight-control';
import { readFlightOverview } from '@/application/admin/flight-control-overview';
import { flightAgents, statusLabel } from '@/application/admin/flight-agent-labels';
import {
  flightArea,
  flightCatalogFilters,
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
import { FlightExecutionList } from '@/components/admin/flight-executions';
import { FlightBrandControls } from '@/components/admin/flight-brand-controls';
import { PageHeader } from '@/components/admin/page-header';
import { FlightCatalogMatrix } from '@/components/admin/flight-catalog-matrix';
import {
  FlightBudgetV2,
  FlightExceptionsV2,
  FlightOverviewV2,
  FlightPoliciesV2,
} from '@/components/admin/flight-control-v2';
import { FlightNav, reviewsPath } from '@/components/admin/flight-control-views';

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
  const filters = flightCatalogFilters(params);
  const requestedPage = Number(params.page);
  const page =
    Number.isSafeInteger(requestedPage) && requestedPage > 0 && requestedPage <= 10000
      ? requestedPage
      : 1;
  const executionFilters = Object.fromEntries(
    ['agent', 'brand', 'status', 'since', 'until', 'order'].map((key) => [
      key,
      typeof params[key] === 'string' ? (params[key] as string) : '',
    ]),
  );
  const policy = await readFlightPolicy().catch(unavailable);
  const editable =
    policy !== null &&
    ['admin', 'master'].includes(String(profile.role).toLowerCase()) &&
    canEditFlightOperations(process.env);
  const [summary, evidence, handoffs, catalog, jobs, runs, budgets, history] = await Promise.all([
    area === 'overview' || area === 'policies' ? readFlightOverview().catch(unavailable) : null,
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
      ? readFlightExecutions(executionFilters, page).catch(unavailable)
      : null,
    area === 'budget' || area === 'exceptions' ? loadQaAgentFinance().catch(unavailable) : null,
    area === 'policies' ? readFlightPolicyHistory().catch(unavailable) : null,
  ]);
  const brands =
    area === 'policies' || area === 'orchestration'
      ? await readFlightBrands().catch(unavailable)
      : null;
  const replanIncidents =
    area === 'orchestration' || area === 'exceptions'
      ? await readFlightReplanIncidents().catch(unavailable)
      : null;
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
          <FlightGlobalControl
            key={policy?.version ?? 'unavailable'}
            policy={policy}
            editable={editable}
          />
        )}
        <OperationalPolicyFeedback result={params.policyResult} />
        {area === 'overview' && (
          <>
            <FlightOverviewV2 data={summary} policy={policy} />
          </>
        )}
        {area === 'catalog' && <FlightCatalogMatrix data={catalog} page={page} />}
        {area === 'orchestration' && (
          <>
            <FlightExecutionList data={runs} filters={executionFilters} page={page} />
            <section className="ui-surface space-y-2 p-4 text-sm">
              <h2 className="font-semibold">Dependências e pipeline por marca</h2>
              <p>
                Watcher → Brand → MMV. FIPE → MY; Spec e Price usam identidade e evidências
                próprias. Generation Classifier participa quando há mudança de geração.
              </p>
              <p>
                Revisão humana, fonte ausente e orçamento são esperas legítimas. Falhas e tentativas
                est?o nos detalhes de cada execu??o.
              </p>
              <Link className="underline" href={reviewsPath}>
                Abrir fila de Revisões
              </Link>
              {brands && (
                <div className="overflow-x-auto">
                  <table className="w-full text-left [&_td]:p-2 [&_th]:p-2">
                    <thead>
                      <tr>
                        <th scope="col">Marca</th>
                        <th scope="col">Último ciclo registrado</th>
                        <th scope="col">Concluídos</th>
                        <th scope="col">Na fila / ativos</th>
                        <th scope="col">Revisões</th>
                        <th scope="col">Pipeline</th>
                      </tr>
                    </thead>
                    <tbody>
                      {brands
                        .filter(
                          (b) =>
                            !filters.brand ||
                            b.name.toLowerCase().includes(filters.brand.toLowerCase()),
                        )
                        .map((b) => (
                          <tr key={b.key}>
                            <td>{b.name}</td>
                            <td>
                              {b.lastExecution
                                ? new Date(b.lastExecution).toLocaleString('pt-BR', {
                                    timeZone: 'America/Sao_Paulo',
                                  })
                                : 'Não registrado'}
                            </td>
                            <td>{b.completed}</td>
                            <td>{b.pending}</td>
                            <td>
                              <Link
                                className="underline"
                                href={reviewsPath + '&q=' + encodeURIComponent(b.name)}
                              >
                                {b.reviews}
                              </Link>
                            </td>
                            <td>
                              {b.pending
                                ? 'Trabalho em andamento'
                                : b.reviews
                                  ? 'Dependências locais em revisão'
                                  : 'Sem jobs ativos'}
                            </td>
                          </tr>
                        ))}
                    </tbody>
                  </table>
                </div>
              )}
            </section>
            <section
              className="ui-surface space-y-2 p-4 text-sm"
              aria-label="Problemas de orquestração"
            >
              <h2 className="font-semibold">Problemas de orquestração</h2>
              {replanIncidents?.map((i) => (
                <p key={i.id}>
                  {i.brand} · {i.agent} · {i.stage} · {i.code}. Replanejamento interrompido;
                  conferir a dependência e o recibo do job {i.id}.
                </p>
              ))}
              {(jobs ?? [])
                .filter(
                  (j) =>
                    j.status === 'FAILED' &&
                    !/COST_|BUDGET_|REVIEW|SOURCE_NOT_APPLICABLE/u.test(
                      String(j.error?.code ?? ''),
                    ),
                )
                .map((j) => (
                  <p key={j.id}>
                    {j.brand} · {j.jobType} · {String(j.error?.code ?? 'Falha sem código')} ·
                    Consultar transporte e tentativas nos detalhes da execução.
                  </p>
                ))}
              <p>
                {handoffs?.items.filter((h) => h.status === 'EXHAUSTED').length ?? 0} delegações com
                tentativas esgotadas. Esperas por revisão, evidência ou orçamento permanecem
                separadas.
              </p>
            </section>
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
            overview={summary}
            agentControlsEditable={editable && canEditAgentControls(process.env)}
          >
            <FlightBrandControls
              brands={brands}
              policy={policy}
              editable={editable && canEditAgentControls(process.env)}
            />
          </FlightPoliciesV2>
        )}
        {area === 'exceptions' && (
          <>
            <Link href={reviewsPath} className="text-sm underline">
              Abrir Revisões pendentes
            </Link>
            <FlightExceptionsV2 jobs={jobs} handoffs={handoffs} budgets={budgets} />
            {!!replanIncidents?.length && (
              <section className="ui-surface p-4 text-sm">
                <h2 className="font-semibold">Incidentes ativos de replanejamento</h2>
                {replanIncidents.map((i) => (
                  <p key={i.id}>
                    {i.brand} · {i.agent} · {i.code} · {i.id}
                  </p>
                ))}
              </section>
            )}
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
