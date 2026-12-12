import Link from 'next/link';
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
import { FlightStatus, GateSummary } from './flight-control-views';
import { FlightReadDrawer } from './flight-read-drawer';
import { FlightBudgetScale } from './flight-budget-scale';
import { FlightAgentControl, PolicyConfirmation } from './flight-policy-controls';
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
          <article className="ui-surface space-y-2 p-4 text-sm" key={agent.key}>
            <h2 className="font-semibold">
              <Link
                className="underline underline-offset-2"
                href={'?area=orchestration&agent=' + agent.key}
              >
                {agent.label}
              </Link>
            </h2>
            <dl className="grid grid-cols-2 gap-2">
              <div>
                <dt className="text-xs text-text-muted">Saúde</dt>
                <dd>{agent.health}</dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Operação</dt>
                <dd>
                  {agent.running
                    ? 'Em execução'
                    : agent.paid && gate === 'OFF'
                      ? 'Inferência desabilitada'
                      : 'Sem execução ativa'}
                </dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Na fila</dt>
                <dd>{agent.queue}</dd>
              </div>
              <div>
                <dt className="text-xs text-text-muted">Bloqueios críticos</dt>
                <dd>{agent.blocked}</dd>
              </div>
            </dl>
            <p className="text-xs text-text-secondary">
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
  const controls = (
    <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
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
        label="Concorrência global"
        value={policy?.global_slots ?? null}
        initialScale={eligiblePaidStages}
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
          action={changeOperationalPolicy}
          aria-label="Editar limites financeiros"
          className="space-y-3"
        >
          <input type="hidden" name="operation" value="budget" />
          <input type="hidden" name="revision" value={policy.version} />
          {controls}
          <PolicyConfirmation label="Salvar limites financeiros" />
        </form>
      ) : (
        controls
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
}: {
  policy: FlightPolicy | null;
  history: Awaited<ReturnType<typeof readFlightPolicyHistory>>;
  agentControlsEditable?: boolean;
}) {
  const settings = plannerProfile(policy);
  const stageLimits = settings?.limitsByStage as
    Record<string, Record<string, unknown>> | undefined;
  const price = policy?.profiles.priceCompact as Record<string, unknown> | undefined;
  return (
    <div className="space-y-4">
      <section className="space-y-3">
        <h2 className="font-semibold">Execução global</h2>
        <GateSummary policy={policy} />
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
            <dd>Ativação fora do escopo desta entrega.</dd>
          </div>
        </dl>
      </section>
      <section className="ui-surface space-y-2 p-4 text-sm">
        <h2 className="font-semibold">Planejamento</h2>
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
      </section>
      <section className="space-y-2">
        <h2 className="font-semibold">Configuração individual dos agentes</h2>
        <p className="text-sm text-text-secondary">
          Desligar bloqueia novas admissões e mantém os jobs na fila. Jobs determinísticos já
          iniciados podem concluir. Os envios pagos seguem sujeitos ao gate e ao orçamento.
        </p>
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
            <section className="ui-surface space-y-3 p-4 text-sm" key={agent.key}>
              <h3 className="font-medium">{agent.label}</h3>
              <FlightAgentControl
                key={policy?.version}
                agent={agent.key}
                label={agent.label}
                revision={policy?.version}
                enabled={flightAgentEnabled(policy, agent.key)}
                editable={agentControlsEditable}
              />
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
            </section>
          );
        })}
      </section>
      <section id="policy-governance" className="ui-surface space-y-2 p-4 text-sm">
        <h2 className="font-semibold">Governança</h2>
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
      </section>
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
      .filter((job) => job.status === 'FAILED')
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
      .filter((item) => ['BLOCKED', 'EXHAUSTED'].includes(item.status))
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
