import Link from 'next/link';
import type { createFlightControlAdapter } from '@compra-car/adapter-supabase';
import { flightAgents, agentLabel, statusLabel } from '@/application/admin/flight-agent-labels';
import { AgentExecutionDiagnostic } from './agent-execution-diagnostic';
import { FlightReadDrawer } from './flight-read-drawer';

export type FlightExecutions = Awaited<
  ReturnType<ReturnType<typeof createFlightControlAdapter>['readExecutions']>
>;
const date = (v: string | null) =>
  v ? new Date(v).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) : '—';
export function FlightExecutionList({
  data,
  filters,
  page,
}: {
  data: FlightExecutions | null;
  filters: Record<string, string>;
  page: number;
}) {
  const href = (next: number) =>
    '?' + new URLSearchParams({ ...filters, area: 'orchestration', page: String(next) });
  return (
    <section className="space-y-3" aria-label="Execuções recentes">
      <h2 className="font-semibold">Execuções recentes</h2>
      <form method="get" className="ui-surface flex flex-wrap items-end gap-2 p-3">
        <input type="hidden" name="area" value="orchestration" />
        <label className="ui-label">
          Agente
          <select name="agent" className="ui-field" defaultValue={filters.agent}>
            <option value="">Todos</option>
            {flightAgents.map((a) => (
              <option key={a.key} value={a.key}>
                {a.label}
              </option>
            ))}
          </select>
        </label>
        <label className="ui-label">
          Marca
          <input name="brand" className="ui-field" defaultValue={filters.brand} maxLength={100} />
        </label>
        <label className="ui-label">
          Estado
          <select name="status" className="ui-field" defaultValue={filters.status}>
            <option value="">Todos</option>
            {['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED', 'CANCELLED'].map((s) => (
              <option key={s}>{s}</option>
            ))}
          </select>
        </label>
        <label className="ui-label">
          Desde
          <input type="date" name="since" className="ui-field" defaultValue={filters.since} />
        </label>
        <label className="ui-label">
          Até
          <input type="date" name="until" className="ui-field" defaultValue={filters.until} />
        </label>
        <label className="ui-label">
          Ordem
          <select name="order" className="ui-field" defaultValue={filters.order}>
            <option value="desc">Mais recentes</option>
            <option value="asc">Mais antigas</option>
          </select>
        </label>
        <button className="ui-button ui-button--secondary">Filtrar</button>
      </form>
      {!data ? (
        <p role="status">Execuções indisponíveis.</p>
      ) : (
        <>
          <div className="overflow-x-auto rounded-lg border border-border">
            <table className="w-full min-w-[980px] text-left text-sm [&_td]:p-3 [&_th]:p-3">
              <thead className="sticky top-0 bg-[#DCE8ED]">
                <tr>
                  {[
                    'Início / término',
                    'Agente / marca',
                    'MMV / MY',
                    'Trigger',
                    'Estado',
                    'Próxima etapa',
                    'Duração',
                    'Custo medido',
                    'Detalhes',
                  ].map((h) => (
                    <th key={h} scope="col">
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-border">
                {data.items.map((j) => (
                  <tr key={j.id}>
                    <td>
                      {date(j.startedAt)}
                      <br />
                      <span className="text-xs text-text-secondary">{date(j.completedAt)}</span>
                    </td>
                    <td>
                      {agentLabel(j.agent)}
                      <br />
                      <span className="text-text-secondary">{j.brand}</span>
                    </td>
                    <td>{j.identity || 'Escopo da marca'}</td>
                    <td>{j.trigger}</td>
                    <td>
                      {statusLabel(j.status)}
                      {j.blockReason && (
                        <p className="mt-1 text-xs text-[#8B5E29]">
                          Bloqueado:{' '}
                          {(
                            {
                              GLOBAL_PAUSED: 'pausa global',
                              GLOBAL_DISABLED: 'modo global OFF',
                              SHADOW_PLAN_ONLY: 'modo de simulação',
                              SCHEDULE_WAIT: 'aguarda janela ou Auto run',
                              AGENT_DISABLED: 'agente OFF',
                              BRAND_DISABLED: 'marca OFF',
                              BRAND_AGENT_DISABLED: 'escopo da marca',
                              AI_GATE_OFF: 'Global AI Gate OFF',
                              DEPENDENCY_OR_ADMISSION_REQUIRED: 'dependência ou admissão pendente',
                            } as Record<string, string>
                          )[j.blockReason] ?? 'dependência pendente'}
                        </p>
                      )}
                    </td>
                    <td>{j.nextStep}</td>
                    <td>
                      {j.startedAt && j.completedAt
                        ? `${Math.max(0, Math.round((Date.parse(j.completedAt) - Date.parse(j.startedAt)) / 1000))} s`
                        : '—'}
                    </td>
                    <td>
                      {j.actualCostUsd === null
                        ? 'Não atribuído'
                        : `US$ ${j.actualCostUsd.toFixed(6)}`}
                    </td>
                    <td>
                      <FlightReadDrawer
                        label="Detalhes"
                        title={`${agentLabel(j.agent)} · ${j.brand}`}
                      >
                        <dl className="space-y-2 break-all">
                          <dt>Job ID</dt>
                          <dd>{j.id}</dd>
                          <dt>Run ID</dt>
                          <dd>{j.runId ?? 'Não registrado'}</dd>
                          <dt>Criado</dt>
                          <dd>{date(j.createdAt)}</dd>
                          <dt>Tentativas registradas</dt>
                          <dd>{j.attempts ?? 'Não registrado'}</dd>
                          <dt>Fingerprint da evidência</dt>
                          <dd>{j.evidenceVersion ?? 'Não registrado'}</dd>
                          <dt>Resultado</dt>
                          <dd>{j.code ?? statusLabel(j.status)}</dd>
                        </dl>
                        <AgentExecutionDiagnostic value={j.diagnostic} />
                        {j.runId && (
                          <Link className="underline" href={'/admin/agents/runs/' + j.runId}>
                            Recibos e histórico da execução
                          </Link>
                        )}
                      </FlightReadDrawer>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {!data.items.length && <p>Nenhum job para os filtros selecionados.</p>}
          <nav aria-label="Paginação das execuções" className="flex gap-4 text-sm">
            {page > 1 && <Link href={href(page - 1)}>Anterior</Link>}
            <span>
              Página {page} · {data.total} jobs
            </span>
            {page * 25 < data.total && <Link href={href(page + 1)}>Próxima</Link>}
          </nav>
        </>
      )}
    </section>
  );
}
