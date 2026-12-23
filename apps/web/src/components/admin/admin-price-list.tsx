'use client';
import { MsrpNote } from '@/components/msrp-note';

import type { ProductPublicPriceListPageDto, PricingWorkflowStatus } from '@compra-car/contracts';
import { isProductPublicPriceEditable } from '@compra-car/core';
import { useMemo, useState, useTransition } from 'react';
import { PriceMobileList, PriceSortButton } from './price-mobile-list';
import {
  defaultAdminPriceSort,
  nextPriceSort,
  readPriceSort,
  sortPriceRows,
  type PriceSort,
  type PriceSortField,
} from './price-list-sorting';
import { useRouter } from 'next/navigation';
import {
  correctPublishedProductPublicPriceAction,
  updateProductPublicPriceAction,
} from '@/app/admin/prices/actions';
import { amountToPtBrInput } from '@/application/admin/product-public-price-form';
import { ComparisonLoadingOverlay } from '@/components/admin/comparison-loading-overlay';
import { useSearchParams } from 'next/navigation';
import { buttonClassName, tableClassName, tableFrameClassName } from '@compra-car/ui';

import {
  adminPriceVisualStatusLabel,
  formatAdminDate,
  formatAdminPrice,
  isAdminPriceExpired,
  operationalDateInSaoPaulo,
} from './admin-price-presentation';

interface AdminPriceListProps {
  readonly page: ProductPublicPriceListPageDto;
  readonly onEdit: (id: string, opener: HTMLButtonElement) => void;
  readonly onCorrect: (id: string, opener: HTMLButtonElement) => void;
  readonly publishAction: (
    formData: FormData,
  ) => Promise<{ readonly ok: boolean; readonly message: string }>;
  readonly onPublished: (message: string) => void;
}

function statusClass(status: PricingWorkflowStatus, expired: boolean): string {
  if (expired) return 'border-[#D6DEE3] bg-[#F1F3F5] text-[#697786]';
  return status === 'published'
    ? 'border-[#AFE3C3] bg-[#F1FAF5] text-[#16854A]'
    : status === 'needs_review'
      ? 'border-[#EDD19A] bg-[#FFF8E8] text-[#9B6A19]'
      : 'border-[#D6DEE3] bg-[#F1F3F5] text-[#697786]';
}

function hrefWithParams(
  currentParams: URLSearchParams,
  changes: Readonly<Record<string, string | null>>,
): string {
  const params = new URLSearchParams(currentParams.toString());
  for (const [name, value] of Object.entries(changes)) {
    if (value === null || value === '') params.delete(name);
    else params.set(name, value);
  }
  const query = params.toString();
  return query ? `/admin/prices?${query}` : '/admin/prices';
}

function SortHeader({
  sort,
  onSort,
  field,
  children,
}: {
  readonly sort: PriceSort | null;
  readonly onSort: (field: PriceSortField) => void;
  readonly field: PriceSortField;
  readonly children: React.ReactNode;
}) {
  const active = sort?.field === field;
  return (
    <th
      className={`font-semibold bg-[#DCE8ED] ${field === 'vehicle' ? 'text-left' : 'text-center'}`}
      scope="col"
      aria-sort={active ? (sort.direction === 'asc' ? 'ascending' : 'descending') : 'none'}
    >
      <PriceSortButton sort={sort} onSort={onSort} field={field} label={children} />
    </th>
  );
}

export function AdminPriceList({ page, publishAction, onPublished }: AdminPriceListProps) {
  const router = useRouter();
  const [editingId, setEditingId] = useState<string | null>(null);
  const [draft, setDraft] = useState({ amount: '', startsOn: '', endsOn: '' });
  const [feedback, setFeedback] = useState('');
  const [pending, startTransition] = useTransition();
  const operationalDate = operationalDateInSaoPaulo();
  function openEditor(price: ProductPublicPriceListPageDto['items'][number]) {
    setEditingId(price.id);
    setFeedback('');
    setDraft({
      amount: amountToPtBrInput(price.money.amount),
      startsOn: price.startsOn,
      endsOn: price.endsOn ?? '',
    });
  }
  function save(price: ProductPublicPriceListPageDto['items'][number]) {
    if (pending) return;
    const parsedAmount = Number(draft.amount.trim().replace(/\./g, '').replace(',', '.'));
    if (!Number.isFinite(parsedAmount) || parsedAmount <= 0) {
      setFeedback('Informe um preço válido maior que zero.');
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(draft.startsOn)) {
      setFeedback('Informe a data inicial da vigência.');
      return;
    }
    if (draft.endsOn && draft.endsOn < draft.startsOn) {
      setFeedback('A vigência final não pode anteceder a inicial.');
      return;
    }
    const data = new FormData();
    data.set('id', price.id);
    data.set('lockVersion', String(price.lockVersion));
    data.set('productId', String(price.product.id));
    data.set('amount', draft.amount);
    data.set('startsOn', draft.startsOn);
    data.set('endsOn', draft.endsOn);
    startTransition(async () => {
      try {
        const state = {
          status: 'idle' as const,
          values: {
            id: '',
            productId: String(price.product.id),
            amount: '',
            startsOn: '',
            endsOn: '',
            lockVersion: '',
          },
          fieldErrors: {},
        };
        const result = isProductPublicPriceEditable(price.status)
          ? await updateProductPublicPriceAction(state, data)
          : await correctPublishedProductPublicPriceAction(state, data);
        if (result.status === 'success') {
          setEditingId(null);
          const editable = isProductPublicPriceEditable(price.status);
          setFeedback(
            editable
              ? 'Preço atualizado.'
              : 'Preço corrigido, com histórico preservado na auditoria.',
          );
          router.refresh();
        } else {
          const errors =
            'fieldErrors' in result && result.fieldErrors
              ? Object.values(result.fieldErrors).flat().filter(Boolean).join(' ')
              : '';
          setFeedback(
            errors ||
              ('message' in result ? result.message : '') ||
              'Revise os campos de preço e vigência.',
          );
        }
      } catch {
        setFeedback('Não foi possível salvar. Nenhuma alteração foi confirmada.');
      }
    });
  }
  const currentParams = useSearchParams();
  const sorting = useMemo(() => readPriceSort(currentParams), [currentParams]);
  const rows = useMemo(
    () => sortPriceRows(page.items, sorting ?? defaultAdminPriceSort, operationalDate),
    [page.items, sorting, operationalDate],
  );
  function onSort(field: PriceSortField) {
    const next = nextPriceSort(sorting, field);
    // Next's native History integration updates search params without refetching the server list.
    window.history.replaceState(
      null,
      '',
      hrefWithParams(currentParams, {
        page: null,
        sort: next?.field ?? null,
        direction: next?.direction ?? null,
      }),
    );
  }
  function renderActions(price: ProductPublicPriceListPageDto['items'][number]) {
    return (
      <div className="flex items-center justify-center gap-2 flex-wrap">
        {editingId === price.id ? (
          <>
            <button
              type="button"
              disabled={pending}
              onClick={() => save(price)}
              className="cc-btn cc-btn--p cc-btn--primary"
            >
              Salvar
            </button>
            <button
              type="button"
              disabled={pending}
              onClick={() => {
                setEditingId(null);
                setFeedback('');
              }}
              className="cc-btn cc-btn--p cc-btn--secondary"
            >
              Cancelar
            </button>
          </>
        ) : (
          <button
            type="button"
            disabled={pending || editingId !== null}
            onClick={() => openEditor(price)}
            className="cc-btn cc-btn--p cc-btn--secondary admin-catalog-action group-hover:!bg-[#1A1D21] group-hover:!text-white"
          >
            {isProductPublicPriceEditable(price.status) ? 'Editar' : 'Corrigir'}
          </button>
        )}
        {editingId !== price.id && (price.status === 'draft' || price.status === 'needs_review') ? (
          <form
            action={async (data) => {
              if (
                !window.confirm(
                  'Publicar preço? Este preço passará a ser utilizado pelas regras comerciais aplicáveis.',
                )
              )
                return;
              const result = await publishAction(data);
              onPublished(result.message);
            }}
          >
            <input type="hidden" name="id" value={price.id} />
            <input type="hidden" name="lockVersion" value={price.lockVersion} />
            <button
              className={buttonClassName({ size: 'commit', variant: 'interactive' })}
              type="submit"
            >
              Publicar
            </button>
          </form>
        ) : null}
      </div>
    );
  }
  function renderMobileEditor(price: ProductPublicPriceListPageDto['items'][number]) {
    if (editingId !== price.id) return null;
    return (
      <div className="cc-mobile-price-editor mt-4 grid gap-3 text-xs">
        <label>
          Preço público
          <input
            aria-label="Preço público"
            inputMode="decimal"
            className="ui-field mt-1 w-full"
            value={draft.amount}
            onChange={(e) => setDraft((d) => ({ ...d, amount: e.target.value }))}
          />
        </label>
        <label>
          Vigência De
          <input
            type="date"
            aria-label="Vigência De"
            className="ui-field mt-1 w-full"
            value={draft.startsOn}
            onChange={(e) => setDraft((d) => ({ ...d, startsOn: e.target.value }))}
          />
        </label>
        <label>
          Vigência Até
          <input
            type="date"
            aria-label="Vigência Até"
            className="ui-field mt-1 w-full"
            value={draft.endsOn}
            onChange={(e) => setDraft((d) => ({ ...d, endsOn: e.target.value }))}
          />
        </label>
      </div>
    );
  }
  return (
    <div className={`${tableFrameClassName} admin-pricing-table-frame cc-price-frame`}>
      {pending && <ComparisonLoadingOverlay />}
      {feedback && (
        <p role="status" className="px-3 py-1 text-xs text-[#526670]">
          {feedback}
        </p>
      )}
      <PriceMobileList
        items={rows}
        today={operationalDate}
        sort={sorting}
        onSort={onSort}
        renderActions={renderActions}
        renderEditor={renderMobileEditor}
      />
      <div className="admin-pricing-table-scroll hidden overflow-auto lg:block">
        <table className={`${tableClassName} min-w-[56rem]`}>
          <caption className="sr-only">Preços públicos cadastrados</caption>
          <thead className="admin-pricing-table-header bg-[#DCE8ED]">
            <tr>
              <SortHeader sort={sorting} onSort={onSort} field="vehicle">
                Veículo
              </SortHeader>
              <SortHeader sort={sorting} onSort={onSort} field="amount">
                Preço público
              </SortHeader>
              <SortHeader sort={sorting} onSort={onSort} field="startsOn">
                Vigência De
              </SortHeader>
              <SortHeader sort={sorting} onSort={onSort} field="endsOn">
                Vigência Até
              </SortHeader>
              <SortHeader sort={sorting} onSort={onSort} field="status">
                Status
              </SortHeader>
              <SortHeader sort={sorting} onSort={onSort} field="updatedAt">
                Atualizado em
              </SortHeader>
              <th className="bg-[#DCE8ED] text-center font-semibold" scope="col">
                Editar
              </th>
            </tr>
          </thead>
          <tbody>
            {rows.map((price) => (
              <tr
                className="group align-middle transition-colors hover:!bg-[#EAF1F4]"
                key={price.id}
              >
                <td className="whitespace-nowrap">
                  <span className="cc-type-data !font-semibold text-[#1A1D21]">
                    {price.product.brand} {price.product.model} {price.product.version}{' '}
                    {price.product.modelYear}
                  </span>
                </td>
                <td className="whitespace-nowrap text-center font-semibold text-text-primary">
                  {editingId === price.id ? (
                    <input
                      aria-label="Preço público"
                      className="ui-field !h-8 w-32 text-center text-xs"
                      value={draft.amount}
                      onChange={(event) => setDraft((d) => ({ ...d, amount: event.target.value }))}
                    />
                  ) : (
                    <p>{formatAdminPrice(price.money.amount, price.money.currencyCode)}<MsrpNote value={price.msrp}/></p>
                  )}
                </td>
                <td className="whitespace-nowrap text-center text-text-secondary">
                  {editingId === price.id ? (
                    <input
                      type="date"
                      aria-label="Vigência De"
                      className="ui-field !h-8 w-36 text-xs"
                      value={draft.startsOn}
                      onChange={(event) =>
                        setDraft((d) => ({ ...d, startsOn: event.target.value }))
                      }
                    />
                  ) : (
                    <p>{formatAdminDate(price.startsOn)}</p>
                  )}
                </td>
                <td className="whitespace-nowrap text-center text-text-secondary">
                  {editingId === price.id ? (
                    <input
                      type="date"
                      aria-label="Vigência Até"
                      className="ui-field !h-8 w-36 text-xs"
                      value={draft.endsOn}
                      onChange={(event) => setDraft((d) => ({ ...d, endsOn: event.target.value }))}
                    />
                  ) : price.endsOn ? (
                    formatAdminDate(price.endsOn)
                  ) : (
                    '—'
                  )}
                </td>
                <td className="text-center">
                  <span
                    className={`inline-flex items-center justify-center rounded-full border px-2.5 py-1 text-xs font-medium ${statusClass(price.status, isAdminPriceExpired(price.status, price.endsOn, operationalDate))}`}
                  >
                    {adminPriceVisualStatusLabel(
                      price.status,
                      price.startsOn,
                      price.endsOn,
                      operationalDate,
                    )}
                  </span>
                </td>
                <td className="whitespace-nowrap text-center text-text-secondary">
                  <p>{formatAdminDate(price.updatedAt)}</p>
                </td>
                <td className="text-center">{renderActions(price)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="flex flex-col gap-3 border-t border-border px-3 py-2 text-sm text-text-muted sm:flex-row sm:items-center sm:justify-between">
        <p>
          {page.total} {page.total === 1 ? 'preço encontrado' : 'preços encontrados'}
        </p>
      </div>
    </div>
  );
}
