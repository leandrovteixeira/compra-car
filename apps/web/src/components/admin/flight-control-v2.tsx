import Link from 'next/link';
import { flightAdmissionReason } from './flight-admission-reason';
import { AgentExecutionDiagnostic } from './agent-execution-diagnostic';
import type { ReactNode } from 'react';
import type { FlightPolicy } from '@compra-car/adapter-supabase';
import {
  loadFlightLedgerJobs,
  loadFlightLedgerRuns,
  type Budget,
} from '@/application/admin/agent-finance';
import type { AgentHandoffSummary } from '@/application/admin/agent-handoff-summary';
import type { AgentJobListItem } from '@/application/admin/agent-runner';
import type { readFlightPolicyHistory } from '@/application/admin/flight-control';
import type { FlightOverview } from '@/application/admin/flight-control-overview';
import {
  agentLabel,
  exceptionKind,
  flightAgents,
  statusLabel,
} from '@/application/admin/flight-agent-labels';
import {
  flightAgentEnabled,
  gateFromPolicy,
  plannerProfile,
} from '@/application/admin/flight-control-model';
import { FlightStatus } from './flight-control-views';
import { FlightReadDrawer } from './flight-read-drawer';
import { FlightBudgetScale } from './flight-budget-scale';
import { FlightAgentControl } from './flight-policy-controls';
import { changeOperationalPolicy } from '@/application/admin/flight-operational-actions';

const money = (value: number | null | undefined) =>
  value == null
    ? 'Indisponível'
    : new Intl.NumberFormat('pt-BR', {
        style: 'currency',
        currency: 'USD',
        maximumFractionDigits: 6,
      }).format(value);
const timestamp = (date: string) =>
  new Date(date).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' });
const value = (input: unknown): string =>
  typeof input === 'string' || typeof input === 'number' ? String(input) : 'Indisponível';

function Table({ headings, children }: { headings: string[]; children: ReactNode }) {
  return (
    <div className="overflow-x-auto rounded-md border border-border bg-surface">
      <table className="w-full min-w-[720px] text-left text-sm [&_td]:p-3">
        <thead className="bg-[#DCE8ED] text-[#526670]">
          <tr>
            {headings.map((label) => (
              <th key={label} scope="col" className="p-3">
                {label}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-border">{children}</tbody>
      </table>
    </div>
  );
}

export function FlightOverviewV2({
  data,
  policy,
}: {
  data: FlightOverview | null;
  policy: FlightPolicy | null;
}) {
  if (!data) return <FlightStatus>Telemetria de agentes indisponível.</FlightStatus>;
  const critical = data.reduce((sum, item) => sum + item.blocked, 0);
  const gate = gateFromPolicy(policy);
  return (
    <section className="space-y-3">
      {critical > 0 && (
        <Link href="?area=exceptions" className="text-sm underline">
          {critical} bloqueios críticos com tentativas esgotadas
        </Link>
      )}
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        {data.map((agent) => (
          <article
            className={`ui-surface flex flex-col gap-3 border-t-4 p-4 text-sm ${agent.health === 'Atenção' ? 'border-t-[#B57638]' : agent.health === 'Saudável' ? 'border-t-[#31867D]' : 'border-t-border'}`}
            key={agent.key}
          >
            <h2 className="font-semibold">
              <Link
                className="underline underline-offset-2"
                href={'?area=orchestration&agent=' + agent.key}
              >
                {agent.label}
              </Link>
            </h2>
            {agent.chain ? (
              <p className="text-xs text-text-secondary">
                {!agent.chain.agentEnabled ? 'Desabilitado no Flight Control. ' : ''}
                {agent.chain.articles} notícias · {agent.chain.analyses} análises ·{' '}
                {agent.chain.candidates} propostas · {agent.chain.canonicalHandoffs} vínculos
                encaminhados ao Planner. Última coleta:{' '}
                {agent.chain.lastFeedAt
                  ? new Date(agent.chain.lastFeedAt).toLocaleString('pt-BR')
                  : 'sem registro'}
                .
                {agent.chain.schedule ? (
                  <>
                    {' '}
                    Agenda: {agent.chain.schedule.frequency}x/dia, São Paulo.
                    {!agent.chain.schedule.autoRun ? ' Somente nas janelas programadas.' : ''}
                    {agent.chain.schedule.nextAt ? (
                      <>
                        {' '}
                        Próxima janela:{' '}
                        {new Date(agent.chain.schedule.nextAt).toLocaleString('pt-BR', {
                          timeZone: 'America/Sao_Paulo',
                        })}
                        .
                      </>
                    ) : null}
                  </>
                ) : null}
                {agent.chain.analysisAdmission === 'BLOCKED_LEGACY_FINANCIAL_CONTRACT'
                  ? ' Análise de notícias aguardando integração ao controle financeiro global.'
                  : ''}
              </p>
            ) : null}
            <dl className="grid grid-cols-2 gap-2">
              <div>
                <dt className="text-xs text-text-muted">Saúde</dt>
                <dd>{agent.health}</dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Operação</dt>
                <dd>
                  {!flightAgentEnabled(policy, agent.key)
                    ? 'Desabilitado'
                    : agent.running
                      ? 'Em execução'
                      : policy?.paused
                        ? 'Pausado'
                        : policy?.mode === 'DISABLED'
                          ? 'Modo global desabilitado'
                          : agent.paid && gate === 'OFF'
                            ? 'Somente caminhos determinísticos'
                            : 'Sem execução ativa'}
                </dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Jobs ativos</dt>
                <dd className="text-xl font-semibold tabular-nums">{agent.active}</dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Na fila</dt>
                <dd className="text-xl font-semibold tabular-nums">{agent.queue}</dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Bloqueios críticos</dt>
                <dd>{agent.blocked}</dd>
              </div>
            </dl>
            <p className="mt-auto border-t border-border pt-3 text-xs text-text-secondary">
              Última execução{' '}
              {agent.last
                ? timestamp(agent.last.date) + ' · ' + statusLabel(agent.last.status)
                : 'indisponível'}
            </p>
          </article>
        ))}
      </div>
    </section>
  );
}

export function FlightPolicyHistory({
  history,
}: {
  history: Awaited<ReturnType<typeof readFlightPolicyHistory>>;
}) {
  return (
    <details id="policy-history" className="ui-surface p-4 text-sm">
      <summary className="cursor-pointer font-semibold">Histórico de alterações</summary>
      {history ? (
        <Table headings={['Revisão', 'Modo', 'Operador', 'Alteração', 'Data']}>
          {history.map((row) => (
            <tr key={row.version}>
              <td>{row.version}</td>
              <td>{row.mode}</td>
              <td className="break-all">{row.actor_id ?? 'Não registrado'}</td>
              <td>{row.reason}</td>
              <td>{row.created_at ? timestamp(row.created_at) : 'Não registrada'}</td>
            </tr>
          ))}
        </Table>
      ) : (
        <p>Histórico indisponível.</p>
      )}
    </details>
  );
}

export async function FlightBudgetV2({
  policy,
  budgets,
  editable = false,
  eligiblePaidStages = null,
}: {
  policy: FlightPolicy | null;
  budgets: Budget[] | null;
  editable?: boolean;
  eligiblePaidStages?: number | null;
}) {
  const [jobs, runs] = budgets
    ? await Promise.all([
        loadFlightLedgerJobs(budgets).catch(() => []),
        loadFlightLedgerRuns(budgets).catch(() => null),
      ])
    : [[], null];
  const byId = new Map(jobs.map((job) => [job.id, job]));
  const ledger = [
    ...new Map(
      (budgets ?? []).flatMap((budget) =>
        budget.reservations.map((row) => [row.id, { budget, row }] as const),
      ),
    ).values(),
  ];
  const attributed = ledger.filter(({ row }) => row.settledUsd !== null && row.settlementSource);
  const unknown = ledger.filter(({ row }) => row.status === 'UNKNOWN');
  const finance = policy?.finance;
  const controls = (
    <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
      <FlightBudgetScale
        label="Teto mensal global"
        value={policy?.month_usd ?? null}
        initialScale={1000}
        unit="US$"
        name="monthUsd"
        editable={editable}
      />
      <FlightBudgetScale
        label="Teto diário global"
        value={policy?.day_usd ?? null}
        initialScale={30}
        unit="US$"
        name="dayUsd"
        editable={editable}
      />
      <FlightBudgetScale
        label="Teto diário por tipo de agente"
        value={policy?.agent_day_usd ?? null}
        initialScale={10}
        unit="US$"
        name="agentDayUsd"
        editable={editable}
      />
      <FlightBudgetScale
        label="Máximo por job pago"
        value={policy ? Number(policy.profiles.jobUsd ?? 0) : null}
        initialScale={0.5}
        unit="US$"
        name="jobUsd"
        editable={editable}
      />
      <FlightBudgetScale
        label="Concorrência global"
        value={policy?.global_slots ?? null}
        initialScale={eligiblePaidStages ?? 1}
        unit="jobs"
        name="globalSlots"
        editable={editable}
      />
    </div>
  );
  return (
    <section className="space-y-4">
      {editable && policy ? (
        <form
          key={policy.version}
          action={changeOperationalPolicy}
          aria-label="Editar limites financeiros"
          className="space-y-3"
        >
          <input type="hidden" name="operation" value="budget" />
          <input type="hidden" name="revision" value={policy.version} />
          {controls}
          <input type="hidden" name="confirmed" value="yes" />
          <button type="submit" className="ui-button ui-button--primary ui-button--action">
            Salvar limites financeiros
          </button>
        </form>
      ) : (
        controls
      )}
      <p className="text-sm">
        QA opera com um job por vez. O teto por job deve caber no limite do agente, o do agente no
        diário e o diário no mensal. Brand, MMV, MY, Spec e Price usam o teto por job e o mesmo
        limite diário por agente. O adaptador calcula os tokens e reserva o custo antes de cada
        envio.
      </p>
      {finance ? (
        <div className="ui-surface space-y-2 p-4 text-sm">
          <h2 className="font-semibold">Admissão OpenAI · revisão {finance.version}</h2>
          <p>
            Exposição em US$ (UTC) · mês {finance.month} · dia {finance.day} · MMV hoje{' '}
            {finance.agent}. Reservas em aberto desde o marco financeiro · {finance.pending}{' '}
            pendentes e {finance.unknown} UNKNOWN.
          </p>
          <p>
            MMV · {finance.candidate ?? 'Nenhuma nova ambiguidade elegível'} · {finance.state}{' '}
            {finance.exposure != null && <>· reserva prevista US$ {finance.exposure}</>}
          </p>
          {finance.stages?.map((stage) => (
            <div key={stage.agent} className="border-t pt-2">
              <strong>
                {(
                  {
                    BRAND_CONNECTOR: 'Brand',
                    PRODUCT_YEAR: 'MY',
                    SPEC_INTELLIGENCE: 'Spec',
                    PRICE_INTELLIGENCE: 'Price',
                  } as Record<string, string>
                )[stage.agent] ?? stage.agent}
              </strong>{' '}
              · teto por job US$ {stage.cap} · exposição hoje US$ {stage.used}
              {stage.brands.length === 0 && <p>Nenhuma marca ativa</p>}
              {stage.brands.map(({ brand, reason, exposure }) => (
                <p key={brand} className="break-words">
                  {brand} · {flightAdmissionReason(reason)}
                  {exposure != null && <> · reserva prevista US$ {exposure}</>}
                </p>
              ))}
            </div>
          ))}
          {finance.lastJob && (
            <p className="break-all">
              Último job {finance.lastAgent} · {finance.lastJob} · {finance.lastStatus} · reserva{' '}
              {finance.reservationState ?? '—'}
              <br />
              Tokens de entrada {finance.inputTokens ?? '—'} · saída {finance.outputTokens ?? '—'} ·
              total {finance.tokens ?? '—'} · custo estimado US$ {finance.cost ?? '—'}
              {finance.technicalCode && (
                <>
                  <br />
                  {finance.technicalCode} {finance.http && <> · HTTP {finance.http}</>}{' '}
                  {finance.providerCode}
                </>
              )}
              {finance.lastStatus === 'FAILED' && !finance.technicalCode && (
                <>
                  <br />
                  Diagnóstico técnico indisponível para esta tentativa.
                </>
              )}
              {finance.requestId && (
                <>
                  <br />
                  Requisição {finance.requestId}
                </>
              )}
              {finance.responseId && (
                <>
                  <br />
                  Resposta {finance.responseId}
                </>
              )}
            </p>
          )}
          {finance.assessment && <p>Recomendação para revisão humana · {finance.assessment}</p>}
        </div>
      ) : (
        <FlightStatus>Admissão financeira indisponível.</FlightStatus>
      )}
      <h2 className="font-semibold">Ledger de reservas</h2>
      {!budgets ? (
        <FlightStatus>Orçamento QA indisponível.</FlightStatus>
      ) : (
        <>
          <p className="text-sm">
            Consumo atribuído{' '}
            {attributed.length
              ? money(attributed.reduce((sum, entry) => sum + entry.row.settledUsd!, 0))
              : 'sem valores atribuídos'}{' '}
            · Exposição UNKNOWN{' '}
            {money(unknown.reduce((sum, entry) => sum + entry.row.reservedUsd, 0))} (
            {unknown.length} reservas)
          </p>
          <p className="text-xs text-text-secondary">
            Totais por reserva única. O snapshot traz saldo atual por orçamento. Os saldos
            históricos por reserva permanecem indisponíveis no contrato.
          </p>
          {!ledger.length ? (
            <FlightStatus>Nenhuma reserva no ledger.</FlightStatus>
          ) : (
            <Table
              headings={[
                'Agente',
                'Marca / MMV',
                'Reserva',
                'Saldo inicial',
                'Estimativa',
                'Consumo efetivo',
                'Saldo final',
                'Run',
              ]}
            >
              {ledger.map(({ budget, row }) => {
                const job = row.jobId ? byId.get(row.jobId) : undefined;
                const scope = budget.budgetKey.split(':');
                return (
                  <tr key={row.id}>
                    <td>{agentLabel(job?.agent ?? scope[3] ?? 'Indisponível')}</td>
                    <td>
                      {job?.brand ?? scope[2] ?? 'Indisponível'}
                      {job?.mmvId ? <p className="break-all text-xs">{job.mmvId}</p> : null}
                    </td>
                    <td>
                      {money(row.reservedUsd)}
                      <p className="text-xs">{statusLabel(row.status)}</p>
                    </td>
                    <td>Indisponível</td>
                    <td>{money(row.estimatedUsd)}</td>
                    <td>
                      {money(row.settlementSource ? row.settledUsd : null)}
                      {row.settlementSource && <p className="text-xs">{row.settlementSource}</p>}
                    </td>
                    <td>Indisponível</td>
                    <td>
                      {statusLabel(row.runId ? (runs?.get(row.runId) ?? null) : null)}
                      {row.runId && (
                        <p>
                          <Link className="underline" href={'/admin/agents/runs/' + row.runId}>
                            Abrir run
                          </Link>
                        </p>
                      )}
                    </td>
                  </tr>
                );
              })}
            </Table>
          )}
          <details className="ui-surface p-4 text-sm">
            <summary className="cursor-pointer font-semibold">
              Custos e saldos por orçamento
            </summary>
            <ul className="mt-3 space-y-2">
              {budgets.map((budget) => (
                <li key={budget.budgetKey}>
                  {budget.budgetKey.replace(/^qa:/, '')} · Teto {money(budget.capUsd)} ·
                  Comprometido {money(budget.committedUsd)} · Saldo atual{' '}
                  {money(budget.availableUsd)}
                </li>
              ))}
            </ul>
          </details>
        </>
      )}
    </section>
  );
}

const parameters = [
  ['model', 'Modelo OpenAI'],
  ['maxInputTokens', 'Tokens de entrada'],
  ['maxOutputTokens', 'Tokens de saída'],
  ['maxCalls', 'Chamadas'],
  ['maxSearches', 'Buscas'],
  ['maxAttempts', 'Tentativas'],
  ['timeoutMs', 'Timeout (ms)'],
  ['retryDelayMs', 'Backoff (ms)'],
  ['maximumExposureUsd', 'Limite por job (US$)'],
];
const dependencies: Record<string, string> = {
  WATCHER: 'Fonte verificada',
  BRAND_CONNECTOR: 'Handoff do Watcher quando aplicável',
  MMV_DISCOVERY: 'Evidência de marca e identidade',
  GENERATION_CLASSIFIER: 'MMV e evidência de geração',
  FIPE_DISCOVERY: 'Identidade MMV',
  PRODUCT_YEAR: 'MMV e resultado FIPE',
  SPEC_INTELLIGENCE: 'Identidade resolvida e fonte aplicável',
  PRICE_INTELLIGENCE: 'Identidade resolvida',
};
export function FlightPoliciesV2({
  policy,
  history,
  agentControlsEditable = false,
  overview,
  children,
}: {
  policy: FlightPolicy | null;
  history: Awaited<ReturnType<typeof readFlightPolicyHistory>>;
  agentControlsEditable?: boolean;
  overview?: FlightOverview | null;
  children?: ReactNode;
}) {
  const settings = plannerProfile(policy);
  const stageLimits = settings?.limitsByStage as
    Record<string, Record<string, unknown>> | undefined;
  const price = policy?.profiles.priceCompact as Record<string, unknown> | undefined;
  return (
    <div className="space-y-4">
      <details className="ui-surface p-4">
        <summary className="cursor-pointer font-semibold">Semântica dos modos</summary>
        <dl className="ui-surface grid gap-3 p-4 text-sm sm:grid-cols-2">
          <div>
            <dt>DISABLED</dt>
            <dd>Envios desabilitados.</dd>
          </div>
          <div>
            <dt>SHADOW</dt>
            <dd>Simulação sem consumo pago.</dd>
          </div>
          <div>
            <dt>SUPERVISED</dt>
            <dd>Exige autorização e limites verificados.</dd>
          </div>
          <div>
            <dt>AUTONOMOUS</dt>
            <dd>
              Executa etapas elegíveis no escopo habilitado, mantendo dependências, admissão
              financeira e revisões obrigatórias.
            </dd>
          </div>
        </dl>
      </details>
      <details className="ui-surface space-y-2 p-4 text-sm">
        <summary className="cursor-pointer font-semibold">Parâmetros de planejamento</summary>
        <p>
          Estratégia por marca e MMV/MY · Concorrência {policy?.global_slots ?? 'indisponível'}{' '}
          global e {policy?.brand_slots ?? 'indisponível'} por marca.
        </p>
        <p>
          Envelhecimento {value(settings?.agePromotionMs)} ms · Lote {value(settings?.maxBatchSize)}
        </p>
        {settings ? (
          <ul>
            {flightAgents.map((agent) => (
              <li key={agent.key}>
                {agent.label} · Prioridade {value(settings.priorityByStage[agent.key])}
              </li>
            ))}
          </ul>
        ) : (
          <p>Prioridades P0–P3 indisponíveis na revisão vigente.</p>
        )}
      </details>
      <section className="space-y-2">
        <h2 className="font-semibold">Configuração individual dos agentes</h2>
        <p className="text-sm text-text-secondary">
          Desligar bloqueia novas admissões e mantém os jobs na fila. Jobs determinísticos já
          iniciados podem concluir. Os envios pagos seguem sujeitos ao gate e ao orçamento.
        </p>
        <Table
          headings={[
            'Agente',
            'Controle individual',
            'Modo efetivo',
            'Marcas habilitadas',
            'Última execução',
            'Restrições',
          ]}
        >
          {flightAgents.map((agent) => {
            const limits = stageLimits?.[agent.key];
            const config =
              agent.key === 'PRICE_INTELLIGENCE' && price
                ? {
                    ...limits,
                    ...price,
                    maxInputTokens: price.inputTokens,
                    maxOutputTokens: price.outputTokens,
                    maximumExposureUsd: price.maximumUsd,
                  }
                : limits;
            const fields =
              agent.paid === false
                ? parameters.filter(([key]) =>
                    ['maxAttempts', 'timeoutMs', 'retryDelayMs'].includes(key!),
                  )
                : parameters;
            return (
              <tr key={agent.key}>
                <td className="font-medium">{agent.label}</td>
                <td>
                  <FlightAgentControl
                    key={policy?.version}
                    agent={agent.key}
                    label={agent.label}
                    revision={policy?.version}
                    enabled={flightAgentEnabled(policy, agent.key)}
                    editable={agentControlsEditable}
                  />
                </td>
                <td>
                  {!flightAgentEnabled(policy, agent.key)
                    ? 'Desabilitado'
                    : policy?.paused
                      ? 'Pausado'
                      : (policy?.mode ?? 'Indisponível')}
                </td>
                <td>
                  {
                    Object.values(
                      (policy?.profiles.brandControls ?? {}) as Record<
                        string,
                        { enabled?: boolean }
                      >,
                    ).filter((b) => b.enabled && flightAgentEnabled(policy, agent.key)).length
                  }
                </td>
                <td>
                  {overview?.find((a) => a.key === agent.key)?.last
                    ? timestamp(overview.find((a) => a.key === agent.key)!.last!.date)
                    : 'Não registrada'}
                </td>
                <td>
                  {[
                    'WATCHER',
                    'BRAND_CONNECTOR',
                    'PRODUCT_YEAR',
                    'MMV_DISCOVERY',
                    'GENERATION_CLASSIFIER',
                    'SPEC_INTELLIGENCE',
                    'PRICE_INTELLIGENCE',
                  ].includes(agent.key) && (
                    <p>
                      Execução condicionada ao transporte e contrato financeiro do agente. O switch
                      não concede autorização paga.
                    </p>
                  )}
                  <details>
                    <summary className="cursor-pointer font-medium">Limites e dependências</summary>
                    <dl className="mt-3 grid gap-3 sm:grid-cols-3">
                      {fields.map(([key, label]) => (
                        <div key={key}>
                          <dt>{label}</dt>
                          <dd className="text-text-secondary">
                            {value(key ? config?.[key] : undefined)}
                          </dd>
                        </div>
                      ))}
                    </dl>
                    <p className="mt-2">Dependências · {dependencies[agent.key]}</p>
                  </details>
                </td>
              </tr>
            );
          })}
        </Table>
      </section>
      {children}
      <details id="policy-governance" className="ui-surface space-y-2 p-4 text-sm">
        <summary className="cursor-pointer font-semibold">Governança e histórico</summary>
        <p>
          Acesso Admin/Master · Revisões auditadas · Rollback depende de operação autorizada no
          backend.
        </p>
        {history === null ? (
          <FlightStatus>Histórico de políticas indisponível.</FlightStatus>
        ) : history.length ? (
          <Table headings={['Revisão', 'Modo', 'Autor', 'Justificativa', 'Data']}>
            {history.map((row, index) => {
              const profiles = row.profiles as Record<string, unknown> | null;
              const change = profiles?.agentControlChange as
                | { previousRevision?: number; agent?: string; before?: boolean; after?: boolean }
                | undefined;
              const audited =
                change?.previousRevision === history[index + 1]?.version && change?.agent;
              return (
                <tr key={row.version}>
                  <td>{row.version}</td>
                  <td>
                    {statusLabel(row.mode)} ({row.mode})
                  </td>
                  <td className="break-all">{row.actor_id ?? 'Indisponível'}</td>
                  <td>
                    {row.reason ?? 'Indisponível'}
                    {audited && (
                      <p>
                        {agentLabel(audited)} · {change?.before ? 'ligado' : 'desligado'} →{' '}
                        {change?.after ? 'ligado' : 'desligado'} · revisão{' '}
                        {change?.previousRevision}
                      </p>
                    )}
                  </td>
                  <td>{row.created_at ? timestamp(row.created_at) : 'Indisponível'}</td>
                </tr>
              );
            })}
          </Table>
        ) : (
          <p>Nenhuma revisão registrada.</p>
        )}
      </details>
    </div>
  );
}

export function FlightExceptionsV2({
  jobs,
  handoffs,
  budgets,
}: {
  jobs: readonly AgentJobListItem[] | null;
  handoffs: AgentHandoffSummary | null;
  budgets: Budget[] | null;
}) {
  const rows = [
    ...(jobs ?? [])
      .filter(
        (job) =>
          job.status === 'FAILED' &&
          (job.error?.unrecoverable === true ||
            /DEAD_LETTER|ORPHAN|INCONSISTENT|EXHAUSTED/u.test(String(job.error?.code ?? ''))),
      )
      .map((job) => {
        const code = typeof job.error?.code === 'string' ? job.error.code : 'UNKNOWN_ERROR';
        const kind = exceptionKind(code);
        const problem =
          kind === 'Financeira'
            ? 'Admissão financeira bloqueada'
            : kind === 'Integração'
              ? 'Falha de integração'
              : kind === 'Bloqueio operacional'
                ? 'Pré-condição operacional'
                : 'Falha na execução';
        return {
          key: job.id,
          kind,
          level: kind === 'Financeira' ? 'Acompanhar' : 'Atenção',
          agent: agentLabel(job.jobType),
          target: job.brand,
          problem,
          status: statusLabel(job.status),
          code,
          date: job.completedAt ?? job.createdAt,
          reference: job.runId,
          diagnostic: job.error?.diagnostic ?? job.input.executionDiagnostic,
        };
      }),
    ...(handoffs?.items ?? [])
      .filter((item) => item.status === 'EXHAUSTED')
      .map((item) => ({
        key: item.id,
        kind: 'Bloqueio operacional',
        level: item.status === 'EXHAUSTED' ? 'Crítica' : 'Atenção',
        agent: agentLabel(item.targetAgent),
        target: [item.brand, item.model, item.versionLabel].join(' '),
        problem: 'Delegação requer atenção',
        status: statusLabel(item.status),
        code: item.taskType + ' / ' + item.status,
        date: item.updatedAt,
        reference: null,
        diagnostic: null,
      })),
    ...[
      ...new Map(
        (budgets ?? []).flatMap((budget) =>
          budget.reservations
            .filter((row) => row.status === 'UNKNOWN')
            .map((row) => [row.id, { budget, row }] as const),
        ),
      ).values(),
    ].map(({ budget, row }) => ({
      key: row.id,
      kind: 'Financeira',
      level: 'Acompanhar',
      agent: agentLabel(budget.budgetKey.split(':')[3] ?? 'Indisponível'),
      target: budget.budgetKey.split(':')[2] ?? 'Indisponível',
      problem: 'Consumo sem atribuição confirmada',
      status: statusLabel(row.status),
      code: 'UNKNOWN · Reserva ' + money(row.reservedUsd),
      date: null,
      reference: row.runId,
      diagnostic: null,
    })),
  ];
  if (!jobs || !handoffs || !budgets) {
    if (!rows.length) return <FlightStatus>Leitura de exceções incompleta.</FlightStatus>;
  }
  return (
    <div className="space-y-4">
      {(!jobs || !handoffs || !budgets) && (
        <FlightStatus>Algumas fontes de exceções estão indisponíveis.</FlightStatus>
      )}
      {!rows.length && <FlightStatus>Nenhuma exceção no recorte consultado.</FlightStatus>}
      {['Financeira', 'Execução', 'Integração', 'Bloqueio operacional'].map((kind) => {
        const group = rows.filter((row) => row.kind === kind);
        return (
          <section key={kind} className="space-y-2">
            <h2 className="font-semibold">{kind}</h2>
            {group.length ? (
              <Table headings={['Severidade', 'Agente', 'Alvo', 'Problema', 'Estado', 'Ação']}>
                {group.map((row) => (
                  <tr key={row.key}>
                    <td>{row.level}</td>
                    <td>{row.agent}</td>
                    <td>{row.target}</td>
                    <td>{row.problem}</td>
                    <td>{row.status}</td>
                    <td>
                      <FlightReadDrawer label="Detalhes" title={row.problem}>
                        <p>Referência {row.key}</p>
                        <p>Código técnico {row.code}</p>
                        <AgentExecutionDiagnostic value={row.diagnostic} />
                        <p>Registrado {row.date ? timestamp(row.date) : 'data indisponível'}</p>
                        {row.reference && (
                          <Link className="underline" href={'/admin/agents/runs/' + row.reference}>
                            Execução associada
                          </Link>
                        )}
                      </FlightReadDrawer>
                    </td>
                  </tr>
                ))}
              </Table>
            ) : (
              <p className="text-sm text-text-secondary">
                Nenhum registro desta categoria no recorte.
              </p>
            )}
          </section>
        );
      })}
    </div>
  );
}
