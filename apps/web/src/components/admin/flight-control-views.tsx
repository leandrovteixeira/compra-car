import { MsrpNote } from '@/components/msrp-note';
import Link from 'next/link';
import { agentLabel, plannerReasonLabel } from '@/application/admin/flight-agent-labels';
import type { FlightPolicy } from '@compra-car/adapter-supabase';
import type { AgentJobListItem } from '@/application/admin/agent-runner';
import type { FlightCatalog } from '@/application/admin/flight-control';
import { changeFlightPolicy } from '@/application/admin/flight-control-actions';
import {
  flightAreas,
  type flightCatalogFilters,
  gateFromPolicy,
  plannerProfile,
  proposalState,
  type FlightArea,
} from '@/application/admin/flight-control-model';

export const flightPath = '/admin/agents/flight-control';
export const reviewsPath = '/admin/agents?status=WAITING';

export function FlightNav({ area }: { area: FlightArea }) {
  return (
    <nav
      aria-label="Áreas do Flight Control"
      className="flex flex-wrap gap-2 border-b border-border pb-3"
    >
      {Object.entries(flightAreas).map(([key, label]) => (
        <Link
          key={key}
          href={flightPath + '?area=' + key}
          aria-current={key === area ? 'page' : undefined}
          className={
            key === area
              ? 'ui-button ui-button--primary ui-button--action'
              : 'ui-button ui-button--secondary ui-button--action'
          }
        >
          {label}
        </Link>
      ))}
    </nav>
  );
}

export function FlightStatus({ children }: { children: string }) {
  return (
    <p role="status" className="ui-surface p-4 text-sm text-text-secondary">
      {children}
    </p>
  );
}

export function GateSummary({ policy }: { policy: FlightPolicy | null }) {
  return (
    <dl className="ui-surface grid grid-cols-2 gap-4 p-4 text-sm sm:grid-cols-4">
      <div>
        <dt>Global AI Gate</dt>
        <dd className="font-semibold">{gateFromPolicy(policy)}</dd>
      </div>
      <div>
        <dt>Modo</dt>
        <dd className="font-semibold">{policy?.mode ?? 'Indisponível'}</dd>
      </div>
      <div>
        <dt>Pausa geral</dt>
        <dd className="font-semibold">
          {policy ? (policy.paused ? 'Sim' : 'Não') : 'Indisponível'}
        </dd>
      </div>
      <div>
        <dt>Revisão da política</dt>
        <dd className="font-semibold">{policy?.version ?? 'Indisponível'}</dd>
      </div>
    </dl>
  );
}

const resultLabels: Record<string, string> = {
  saved: 'Revisão registrada.',
  stale: 'A política mudou. Confira a revisão atual antes de reenviar.',
  unavailable: 'O backend não confirmou a alteração. Confira a revisão antes de tentar novamente.',
  disabled: 'Edição de política indisponível neste ambiente ou modo.',
  denied: 'Perfil sem permissão para alterar a política.',
  invalid: 'Confira os valores e informe a justificativa.',
};

export function FlightPolicies({
  policy,
  canWrite,
  result,
}: {
  policy: FlightPolicy | null;
  canWrite: boolean;
  result: unknown;
}) {
  const settings = plannerProfile(policy);
  const price = policy?.profiles?.priceCompact as Record<string, unknown> | undefined;
  return (
    <section className="space-y-3">
      <GateSummary policy={policy} />
      {typeof result === 'string' && Object.hasOwn(resultLabels, result) ? (
        <FlightStatus>{resultLabels[result]!}</FlightStatus>
      ) : null}
      {policy && (
        <div className="ui-form-section space-y-2 text-sm">
          <h2 className="text-base font-semibold">Capacidade e limites da revisão</h2>
          <p>
            Global mensal: US$ {policy.month_usd} · Global diário: US$ {policy.day_usd} · Diário por
            agente: US$ {policy.agent_day_usd}
          </p>
          <p>
            Slots globais: {policy.global_slots} · Por marca: {policy.brand_slots}
          </p>
          {price && typeof price.model === 'string' && (
            <p>
              Price compacto · {price.model} · {Number(price.inputTokens)} tokens de entrada ·{' '}
              {Number(price.outputTokens)} de saída · Reserva máxima US$ {Number(price.maximumUsd)}
            </p>
          )}
          {settings && (
            <details>
              <summary>Planejador por marca</summary>
              <p className="mt-2">
                Envelhecimento {settings.agePromotionMs} ms · Lote {settings.maxBatchSize}
              </p>
              <ul>
                {Object.entries(settings.priorityByStage).map(([stage, priority]) => (
                  <li key={stage}>
                    {stage} · {priority}
                  </li>
                ))}
              </ul>
            </details>
          )}
          <p className="text-text-secondary">
            Limites financeiros, autorização de inferência e parâmetros sem edição pelo contrato
            atual são somente leitura.
          </p>
        </div>
      )}
      {canWrite && policy && !policy.paused && policy.mode !== 'DISABLED' ? (
        <form action={changeFlightPolicy} className="ui-form-section space-y-3">
          <h2 className="font-semibold">Pausar novas admissões</h2>
          <input type="hidden" name="operation" value="pause" />
          <input type="hidden" name="revision" value={policy.version} />
          <label className="block text-sm">
            Justificativa
            <input className="ui-field block w-full" name="reason" required maxLength={500} />
          </label>
          <button className="ui-button ui-button--secondary ui-button--action">
            Pausar admissões
          </button>
        </form>
      ) : null}
      {canWrite && settings && policy?.paused && ['DISABLED', 'SHADOW'].includes(policy.mode) ? (
        <form action={changeFlightPolicy} className="ui-form-section space-y-3">
          <h2 className="font-semibold">Planejador por marca</h2>
          <p className="text-sm text-text-secondary">
            Salvar cria uma revisão em SHADOW com admissões pausadas.
          </p>
          <input type="hidden" name="operation" value="planner" />
          <input type="hidden" name="revision" value={policy.version} />
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-sm">
              Envelhecimento (ms)
              <input
                className="ui-field block w-full"
                name="agePromotionMs"
                type="number"
                required
                min={1}
                max={999999999999}
                defaultValue={settings.agePromotionMs}
              />
            </label>
            <label className="text-sm">
              Tamanho máximo do lote
              <input
                className="ui-field block w-full"
                name="maxBatchSize"
                type="number"
                required
                min={1}
                max={20}
                defaultValue={settings.maxBatchSize}
              />
            </label>
            {Object.entries(settings.priorityByStage).map(([stage, priority]) => (
              <label className="text-sm" key={stage}>
                {stage}
                <select
                  className="ui-field block w-full"
                  name={'priority:' + stage}
                  defaultValue={priority}
                >
                  {['P0', 'P1', 'P2', 'P3'].map((code) => (
                    <option key={code}>{code}</option>
                  ))}
                </select>
              </label>
            ))}
          </div>
          <label className="block text-sm">
            Justificativa
            <input className="ui-field block w-full" name="reason" required maxLength={500} />
          </label>
          <button className="ui-button ui-button--primary ui-button--action">
            Salvar nova revisão
          </button>
        </form>
      ) : (
        <FlightStatus>
          {!policy
            ? 'Leitura da política indisponível.'
            : settings
              ? 'Edição do planejador indisponível neste ambiente ou modo.'
              : 'Perfil brandPlanner não configurado na revisão consultada.'}
        </FlightStatus>
      )}
    </section>
  );
}

const catalogStatus = (row: FlightCatalog['items'][number]) => {
  if (
    row.ambiguousProduct ||
    row.eligibility === 'FIPE_MY_PENDING' ||
    row.eligibility === 'FIPE_MAPPING_PENDING'
  )
    return 'Bloqueio de identidade ou revisão';
  if (row.eligibility === 'ELIGIBLE' && row.year === null) return 'Processamento FIPE pendente';
  if (row.msrp?.isLastKnown) return 'Último MSRP conhecido · atualização pendente';
  if (row.priceVerified && !row.price) return 'Gap real de preço público';
  return 'Consulte as evidências de cada etapa';
};

type CatalogFilters = ReturnType<typeof flightCatalogFilters>;
const dateDisplay = new Intl.DateTimeFormat('pt-BR', {
  dateStyle: 'short',
  timeStyle: 'short',
  timeZone: 'America/Sao_Paulo',
});

function evidenceDate(date: string | null) {
  return date && Number.isFinite(Date.parse(date))
    ? dateDisplay.format(new Date(date))
    : 'Data indisponível';
}

function CatalogFilterForm({
  filters,
  area,
}: {
  filters: CatalogFilters;
  area: 'catalog' | 'orchestration';
}) {
  return (
    <form
      action={flightPath}
      method="get"
      className="ui-form-section space-y-3"
      aria-label="Filtrar MMVs"
    >
      <input type="hidden" name="area" value={area} />
      <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
        {(
          [
            ['brand', 'Marca'],
            ['model', 'Modelo'],
            ['version', 'Versão'],
            ['my', 'Ano-modelo'],
          ] as const
        ).map(([name, label]) => (
          <label key={name} className="ui-label min-w-0">
            {label}
            <input
              className="ui-field"
              name={name}
              defaultValue={filters[name]}
              inputMode={name === 'my' ? 'numeric' : undefined}
              pattern={name === 'my' ? '[0-9]{4}' : undefined}
              maxLength={name === 'my' ? 4 : 80}
            />
          </label>
        ))}
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" className="ui-button ui-button--secondary ui-button--action">
          Filtrar
        </button>
        {Object.values(filters).some(Boolean) && (
          <Link
            href={flightPath + '?area=' + area}
            className="ui-button ui-button--secondary ui-button--action"
          >
            Limpar filtros
          </Link>
        )}
      </div>
    </form>
  );
}

export function FlightCatalogView({
  data,
  page,
  area,
  gate,
  filters = { brand: '', model: '', version: '', my: '' },
  agent,
  jobs = [],
}: {
  data: FlightCatalog | null;
  page: number;
  area: 'catalog' | 'orchestration';
  gate: string;
  filters?: CatalogFilters;
  agent?: string;
  jobs?: readonly AgentJobListItem[];
}) {
  if (!data) return <FlightStatus>Leitura do catálogo e das propostas indisponível.</FlightStatus>;
  const showCatalog = area === 'catalog';
  const plannerUnavailable =
    data.items.length > 0 && !data.items.some((row) => row.receipts !== null);
  const displayedRows = !showCatalog && plannerUnavailable ? [] : data.items;
  const pageHref = (value: number) =>
    flightPath +
    '?' +
    new URLSearchParams({
      area,
      ...(agent ? { agent } : {}),
      ...Object.fromEntries(Object.entries(filters).filter(([, filter]) => filter !== '')),
      page: String(value),
    });
  return (
    <section className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="font-semibold">
          {showCatalog ? 'Cobertura por marca e MMV' : 'Propostas por MMV e ano-modelo'}
        </h2>
        <Link href={reviewsPath} className="text-sm underline">
          Abrir Revisões
        </Link>
      </div>
      {showCatalog && <CatalogFilterForm filters={filters} area={area} />}
      {!data.items.length && <FlightStatus>Nenhum MMV nesta página.</FlightStatus>}
      {plannerUnavailable && (
        <FlightStatus>
          Propostas SHADOW indisponíveis. O perfil ou o contrato de elegibilidade do planejador 28B
          não está disponível.
        </FlightStatus>
      )}
      {[...new Set(displayedRows.map((row) => row.brand))].map((brand) => (
        <details key={brand} open className="ui-surface p-4">
          <summary className="cursor-pointer font-semibold">{brand}</summary>
          <ul className="mt-3 divide-y divide-border">
            {displayedRows
              .filter((row) => row.brand === brand)
              .map((row) => (
                <li key={row.id + ':' + row.year} className="space-y-2 py-3 text-sm">
                  <div className="flex flex-wrap justify-between gap-2">
                    <h3 className="font-semibold">
                      {row.model} · {row.version}
                    </h3>
                    <span>MY {row.year ?? 'pendente'}</span>
                  </div>
                  {showCatalog && (
                    <>
                      <p className="break-all text-xs text-text-muted">MMV {row.id}</p>
                      <dl className="grid gap-2 sm:grid-cols-3">
                        <div>
                          <dt>FIPE</dt>
                          <dd>
                            {row.fipe
                              .map(
                                (entry) =>
                                  entry.fipe_code +
                                  (entry.status === 'CONFIRMED' ? ' (confirmado)' : ' (candidato)'),
                              )
                              .join(', ') || 'Sem vínculo registrado'}
                          </dd>
                        </div>
                        <div>
                          <dt>Preço público</dt>
                          <dd>
                            {row.price
                              ? <>{row.price.currency_code + ' ' + row.price.amount}<MsrpNote value={row.msrp} /></>
                              : row.priceVerified
                                ? 'Ausente'
                                : 'Indisponível'}
                          </dd>
                        </div>
                        <div>
                          <dt>Specs válidas</dt>
                          <dd>{row.completion?.validSpecs ?? 'Sem contagem verificada'}</dd>
                        </div>
                        <div>
                          <dt>Specs aplicáveis / cobertura</dt>
                          <dd>Inventário não verificado</dd>
                        </div>
                        <div>
                          <dt>Fontes verificadas para o MY</dt>
                          <dd>{row.sourceDocuments?.length ?? 'Indisponível'}</dd>
                        </div>
                        <div>
                          <dt>Estágio de enriquecimento</dt>
                          <dd>{row.specStage ?? catalogStatus(row)}</dd>
                        </div>
                        <div>
                          <dt>Revisões aguardando decisão no escopo</dt>
                          <dd>{row.pendingReviews ?? 'Indisponível'}</dd>
                        </div>
                        <div>
                          <dt>Cadastro canônico</dt>
                          <dd>{evidenceDate(row.updatedAt)}</dd>
                        </div>
                        {row.specUpdatedAt && (
                          <div>
                            <dt>Última evidência de specs</dt>
                            <dd>
                              {evidenceDate(row.specUpdatedAt)} ·{' '}
                              {row.completion?.source ?? 'Projeção de cobertura'}
                            </dd>
                          </div>
                        )}
                      </dl>
                      {row.pendingSpecs !== null && (
                        <p>{row.pendingSpecs} especificações pendentes na projeção de cobertura.</p>
                      )}
                    </>
                  )}
                  {row.receipts?.length ? (
                    <ul className="space-y-1">
                      {row.receipts.map((receipt) => {
                        const job =
                          receipt.state === 'available' &&
                          jobs.find((item) => {
                            const meta = item.input.s28Planner as
                              | {
                                  origin?: string;
                                  evidenceVersion?: string;
                                  target?: {
                                    mmvId?: string;
                                    modelYear?: number | null;
                                    productId?: number | null;
                                  };
                                }
                              | undefined;
                            return (
                              meta?.origin === 'S28B_BRAND_PLANNER' &&
                              item.jobType === receipt.agent &&
                              meta.evidenceVersion === receipt.evidenceVersion &&
                              meta.target?.mmvId === row.id &&
                              meta.target.modelYear === row.year &&
                              meta.target.productId === row.productId
                            );
                          });
                        return (
                          <li key={receipt.agent}>
                            <strong>{agentLabel(receipt.agent)}</strong>
                            {' · '}
                            {job
                              ? job.status === 'QUEUED'
                                ? 'Job materializado · Na fila'
                                : job.status === 'RUNNING'
                                  ? 'Job em execução'
                                  : job.status === 'COMPLETED'
                                    ? 'Job concluído'
                                    : job.status
                              : receipt.state === 'available'
                                ? [
                                    receipt.priority,
                                    proposalState(
                                      receipt.reason,
                                      receipt.reviewBlocked,
                                      receipt.eligible,
                                      receipt.paid,
                                      gate,
                                    ),
                                    plannerReasonLabel(receipt.reason),
                                  ]
                                    .filter(Boolean)
                                    .join(' · ')
                                : receipt.state === 'missing'
                                  ? 'Sem evidência de elegibilidade'
                                  : 'Falha ao consultar elegibilidade'}
                            {receipt.state === 'available' && (
                              <details className="text-xs">
                                <summary>Código técnico</summary>
                                <code>{receipt.reason}</code>
                              </details>
                            )}
                            {job && job.runId && (
                              <Link
                                className="ml-2 underline"
                                href={'/admin/agents/runs/' + job.runId}
                              >
                                Execução
                              </Link>
                            )}
                          </li>
                        );
                      })}
                    </ul>
                  ) : row.receipts !== null ? (
                    <p className="text-text-secondary">
                      Próximo agente sem elegibilidade verificada.
                    </p>
                  ) : null}
                </li>
              ))}
          </ul>
        </details>
      ))}
      {(displayedRows.length > 0 || page > 1) && (
        <nav
          aria-label="Páginas de MMVs"
          className="flex flex-wrap items-center justify-end gap-4 text-sm"
        >
          {page > 1 && (
            <Link className="underline" href={pageHref(page - 1)}>
              Anterior
            </Link>
          )}
          <span>Página {page}</span>
          {data.hasNext && (
            <Link className="underline" href={pageHref(page + 1)}>
              Próxima
            </Link>
          )}
        </nav>
      )}
    </section>
  );
}
