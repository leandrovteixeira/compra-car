'use client';
import { MsrpNote } from '@/components/msrp-note';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import { matchesVehicleSearch } from '@/application/catalog/vehicle-search';
import type { FlightCatalog } from '@/application/admin/flight-control';
import { AdminProductCombobox } from './admin-product-combobox';
import { FlightReadDrawer } from './flight-read-drawer';
import { FlightStatus, reviewsPath } from './flight-control-views';
import { AutonomyCoverageTable } from './autonomy-coverage-table';

const labels = {
  done: 'Atendido',
  pending: 'Pendente',
  blocked: 'Bloqueado',
  na: 'Não aplicável',
  unknown: 'Indisponível',
};
type Stage = keyof typeof labels;
type Row = FlightCatalog['items'][number];
const identity = (row: Row) => [row.brand, row.model, row.version].join(' ');
const covered = (row: Row) => row.completion?.coveragePercent ?? null;

function matrixStages(rows: Row[]): Stage[] {
  const fipe = rows.some((row) => row.fipe.some((mapping) => mapping.status === 'CONFIRMED'))
    ? 'done'
    : rows.some((row) => ['FIPE_MAPPING_PENDING', 'FIPE_MY_PENDING'].includes(row.eligibility))
      ? 'blocked'
      : rows.every((row) => row.eligibility === null)
        ? 'unknown'
        : 'pending';
  const my = rows.some((row) => row.year !== null)
    ? 'done'
    : fipe === 'blocked'
      ? 'blocked'
      : 'pending';
  const spec = rows.every((row) => covered(row) === 100)
    ? 'done'
    : rows.some((row) =>
          row.receipts?.some(
            (item) =>
              item.agent === 'SPEC_INTELLIGENCE' &&
              item.state === 'available' &&
              item.reviewBlocked,
          ),
        )
      ? 'blocked'
      : rows.some((row) => row.completion !== null)
        ? 'pending'
        : 'unknown';
  const price = rows.every((row) => row.price !== null && !row.msrp?.isLastKnown)
    ? 'done'
    : rows.some((row) => row.priceVerified)
      ? 'pending'
      : 'unknown';
  return ['done', 'done', fipe, my, spec, price];
}

export function FlightCatalogMatrix({ data, page }: { data: FlightCatalog | null; page: number }) {
  const [query, setQuery] = useState('');
  const [selection, setSelection] = useState('');
  const [sort, setSort] = useState('difficult');
  const groups = useMemo(() => {
    const map = new Map<string, Row[]>();
    for (const row of data?.items ?? []) {
      const items = map.get(row.id) ?? [];
      items.push(row);
      map.set(row.id, items);
    }
    return [...map.values()].map((rows) => {
      const row = rows[0]!;
      const steps = matrixStages(rows);
      const coverage = rows.flatMap((x) => (covered(x) === null ? [] : [covered(x)!]));
      return {
        row,
        rows,
        steps,
        done: steps.filter((x) => x === 'done').length,
        pending: steps.filter((x) => x === 'pending').length,
        blocked: steps.filter((x) => x === 'blocked').length,
        known: steps.filter((x) => x !== 'unknown' && x !== 'na').length,
        coverage: coverage.length === rows.length ? Math.min(...coverage) : null,
      };
    });
  }, [data]);
  if (!data) return <FlightStatus>Leitura do catálogo indisponível.</FlightStatus>;
  const rows = groups.filter(({ row, rows }) =>
    selection
      ? row.id === selection
      : matchesVehicleSearch(identity(row) + ' ' + rows.map((x) => x.year ?? '').join(' '), query),
  );
  rows.sort((a, b) => {
    const order =
      sort === 'difficult'
        ? b.blocked - a.blocked || a.done - b.done
        : sort === 'quick'
          ? Number(a.blocked > 0) - Number(b.blocked > 0) ||
            Number(a.pending === 0) - Number(b.pending === 0) ||
            b.known - a.known ||
            a.pending - b.pending
          : sort === 'coverage'
            ? (a.coverage ?? Infinity) === (b.coverage ?? Infinity)
              ? 0
              : (a.coverage ?? Infinity) - (b.coverage ?? Infinity)
            : b.done - a.done;
    return order || identity(a.row).localeCompare(identity(b.row), 'pt-BR');
  });
  return (
    <section className="space-y-3">
      {data.coverage ? (
        <AutonomyCoverageTable data={data.coverage} />
      ) : (
        <FlightStatus>
          Cobertura dos produtos ativos indisponível. A matriz abaixo inclui somente identidades
          MMV.
        </FlightStatus>
      )}
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-end">
        <div className="min-w-0">
          <AdminProductCombobox
            label="Buscar MMV"
            value={selection}
            onChange={setSelection}
            onQueryChange={setQuery}
            options={groups.map(({ row }) => ({
              id: row.id,
              displayName: identity(row),
              isActive: true,
              isPublic: true,
            }))}
          />
        </div>
        <label className="ui-label">
          Ordenar
          <select
            className="ui-field"
            value={sort}
            onChange={(event) => setSort(event.target.value)}
          >
            <option value="done">Mais etapas atendidas</option>
            <option value="quick">Quick wins</option>
            <option value="difficult">Casos difíceis</option>
            <option value="coverage">Menor cobertura de specs</option>
          </select>
        </label>
      </div>
      <p className="text-xs text-text-secondary">
        Etapas verificáveis no recorte. Cobertura de specs é exibida no detalhe quando houver
        inventário aplicável.{data.hasNext || page > 1 ? ' Busca e ordenação na página atual.' : ''}
      </p>
      {!rows.length ? (
        <FlightStatus>Nenhum MMV encontrado.</FlightStatus>
      ) : (
        <div className="overflow-x-auto rounded-md border border-border bg-surface">
          <table className="w-full min-w-[790px] text-left text-sm">
            <thead className="bg-[#DCE8ED] text-[#526670]">
              <tr>
                {['Brand', 'MMV', 'FIPE', 'MY', 'Spec', 'Price', 'Etapas'].map((label) => (
                  <th key={label} scope="col" className="p-3">
                    {label}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody className="divide-y divide-border">
              {rows.map(({ row, rows, steps, done, known }) => (
                <tr key={row.id}>
                  <td className="p-3">{row.brand}</td>
                  <td className="p-3">
                    <FlightReadDrawer label={row.model + ' · ' + row.version} title={identity(row)}>
                      <p className="break-all">Identidade MMV {row.id}</p>
                      <p>
                        Última alteração canônica {new Date(row.updatedAt).toLocaleString('pt-BR')}
                      </p>
                      {rows.map((item) => (
                        <section key={item.year ?? 'pending'} className="ui-surface space-y-2 p-3">
                          <h3 className="font-semibold">MY {item.year ?? 'pendente'}</h3>
                          <p>
                            FIPE{' '}
                            {item.fipe
                              .map(
                                (x) =>
                                  x.fipe_code +
                                  ' (' +
                                  (x.status === 'CONFIRMED' ? 'confirmado' : 'candidato') +
                                  ')',
                              )
                              .join(', ') || 'sem vínculo confirmado'}
                          </p>
                          <p>
                            Specs válidas {item.completion?.validSpecs ?? 'indisponíveis'} ·
                            Cobertura{' '}
                            {covered(item) === null
                              ? 'sem denominador verificado'
                              : covered(item) + '%'}
                          </p>
                          <p>
                            Fontes verificadas{' '}
                            {item.sourceDocuments?.join(', ') ||
                              (item.sourceDocuments ? 'nenhuma registrada' : 'indisponíveis')}
                          </p>
                          {item.specUpdatedAt && (
                            <p>
                              Última evidência de specs{' '}
                              {new Date(item.specUpdatedAt).toLocaleString('pt-BR')} ·{' '}
                              {item.completion?.source ?? 'Catálogo'}
                            </p>
                          )}
                          <p>
                            Preço público{' '}
                            {item.price ? (
                              <>
                                {item.price.currency_code + ' ' + item.price.amount}
                                <MsrpNote value={item.msrp} />
                              </>
                            ) : item.priceVerified ? (
                              'ausente no recorte QA'
                            ) : (
                              'indisponível'
                            )}
                          </p>
                          <p>Revisões pendentes {item.pendingReviews ?? 'indisponíveis'}</p>
                          <p>
                            {item.receipts
                              ?.filter(
                                (x) => x.state === 'available' && x.eligible && !x.reviewBlocked,
                              )
                              .map((x) => x.agent)
                              .join(', ') || 'Próxima etapa sem elegibilidade confirmada.'}
                          </p>
                        </section>
                      ))}
                      <Link
                        className="underline"
                        href={reviewsPath + '&q=' + encodeURIComponent(row.model)}
                      >
                        Buscar em Revisões
                      </Link>
                    </FlightReadDrawer>
                  </td>
                  {steps.slice(2).map((step, index) => (
                    <td key={index} className="p-3">
                      <span
                        role="img"
                        aria-label={labels[step]}
                        title={`${labels[step]} · ${['FIPE confirmada', 'Ano-modelo canônico', 'Cobertura técnica com denominador verificado', 'Preço canônico vigente'][index]}. Consulte as evidências no drawer do MMV.`}
                        className={
                          step === 'blocked'
                            ? 'font-semibold text-[#8B3816]'
                            : 'text-text-secondary'
                        }
                      >
                        <input
                          type="checkbox"
                          checked={step === 'done'}
                          disabled
                          tabIndex={-1}
                          aria-hidden="true"
                          className="pointer-events-none size-4 accent-[#31867D]"
                        />
                        {step === 'blocked' && <span className="ml-1 text-xs">Bloqueado</span>}
                      </span>
                    </td>
                  ))}
                  <td className="p-3">{known ? done + '/' + known : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {(data.hasNext || page > 1) && (
        <nav className="flex gap-4 text-sm" aria-label="Páginas do catálogo">
          {page > 1 && (
            <Link className="underline" href={'?area=catalog&page=' + (page - 1)}>
              Anterior
            </Link>
          )}
          <span>Página {page}</span>
          {data.hasNext && (
            <Link className="underline" href={'?area=catalog&page=' + (page + 1)}>
              Próxima
            </Link>
          )}
        </nav>
      )}
    </section>
  );
}
