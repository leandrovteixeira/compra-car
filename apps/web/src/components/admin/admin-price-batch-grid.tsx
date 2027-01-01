'use client';
import Image from 'next/image';

import type {
  ManualPriceBatchActionStateDto,
  ManualPriceBatchGridRowDto,
  ManualPriceBatchProductOptionDto,
  ManualPriceBatchRowFieldErrorsDto,
} from '@compra-car/contracts';
import { formatPtBrMoneyInput, ptBrMoneyCaretPosition } from '@compra-car/core';
import { useActionState, useEffect, useRef, useState } from 'react';

import Link from 'next/link';
import { EMPTY_MANUAL_PRICE_BATCH_ROW } from '@/application/admin/manual-price-batch';
import { AdminProductCombobox } from '@/components/admin/admin-product-combobox';
import { adminVehicleOptions } from '@/application/admin/admin-vehicle-options';
import { ComparisonLoadingOverlay } from '@/components/admin/comparison-loading-overlay';
import { fieldClassName } from '@compra-car/ui';

type BatchAction = (
  state: ManualPriceBatchActionStateDto,
  formData: FormData,
) => Promise<ManualPriceBatchActionStateDto>;

interface AdminPriceBatchGridProps {
  readonly action: BatchAction;
  readonly products: readonly ManualPriceBatchProductOptionDto[];
  readonly brands: readonly string[];
}

function isOperationallyEmpty(row: ManualPriceBatchGridRowDto): boolean {
  return !row.productId && !row.amount.trim() && !row.startsOn && !row.endsOn;
}

function newEmptyRow(clientRowId: string): ManualPriceBatchGridRowDto {
  return { ...EMPTY_MANUAL_PRICE_BATCH_ROW, clientRowId };
}

function FieldError({
  id,
  messages,
}: {
  readonly id: string;
  readonly messages?: readonly string[];
}) {
  return messages?.length ? (
    <span className="mt-1 block text-xs leading-5 text-rose-300" id={id}>
      {messages[0]}
    </span>
  ) : null;
}

export function AdminPriceBatchGrid({ action, products, brands }: AdminPriceBatchGridProps) {
  const [brand, setBrand] = useState('');
  const [brandFeedback, setBrandFeedback] = useState('');
  const initialState: ManualPriceBatchActionStateDto = {
    status: 'idle',
    rows: [EMPTY_MANUAL_PRICE_BATCH_ROW],
    rowErrors: {},
  };
  const [state, formAction, pending] = useActionState(action, initialState);
  const [rows, setRows] = useState<readonly ManualPriceBatchGridRowDto[]>(initialState.rows);
  const nextRowId = useRef(2);

  useEffect(() => {
    if (state.status === 'idle') return;
    if (state.status === 'success') {
      setRows([newEmptyRow(`row-${nextRowId.current++}`)]);
      return;
    }
    const submitted = [...state.rows];
    if (submitted.length === 0 || !isOperationallyEmpty(submitted.at(-1)!)) {
      submitted.push(newEmptyRow(`row-${nextRowId.current++}`));
    }
    setRows(submitted);
  }, [state]);

  const filledCount = rows.filter((row) => !isOperationallyEmpty(row)).length;
  const inputClass = `${fieldClassName} disabled:cursor-not-allowed disabled:opacity-60`;

  function updateRow(clientRowId: string, change: Partial<ManualPriceBatchGridRowDto>) {
    setRows((current) => {
      const next = current.map((row) =>
        row.clientRowId === clientRowId ? { ...row, ...change } : row,
      );
      const last = next.at(-1);
      if (
        last &&
        !isOperationallyEmpty(last) &&
        next.filter((row) => !isOperationallyEmpty(row)).length <= 100
      ) {
        next.push(newEmptyRow(`row-${nextRowId.current++}`));
      }
      return next;
    });
  }

  function loadBrand() {
    if (!brand) return;
    const canonical = adminVehicleOptions(products, brand, true);
    if (!canonical.length) {
      setBrandFeedback(`Nenhuma versão ativa de ${brand} disponível para cadastrar preços.`);
      return;
    }
    if (canonical.length > 100) {
      window.alert('Esta marca possui mais de 100 versões. Refine o lote antes de prosseguir.');
      return;
    }
    if (
      filledCount > 0 &&
      !window.confirm('Substituir as linhas preenchidas pelas versões desta marca?')
    )
      return;
    setBrandFeedback(`${canonical.length} versões de ${brand} carregadas.`);
    setRows([
      ...canonical.map((p) => ({ ...newEmptyRow(`row-${nextRowId.current++}`), productId: p.id })),
      newEmptyRow(`row-${nextRowId.current++}`),
    ]);
  }

  function updateMoney(clientRowId: string, element: HTMLInputElement) {
    const raw = element.value;
    const formatted = formatPtBrMoneyInput(raw);
    const caret = ptBrMoneyCaretPosition(raw, formatted, element.selectionStart);
    updateRow(clientRowId, { amount: formatted });
    requestAnimationFrame(() => {
      if (document.activeElement !== element || caret === null) return;
      element.setSelectionRange(caret, caret);
    });
  }

  function removeRow(clientRowId: string) {
    setRows((current) => {
      const next = current.filter((row) => row.clientRowId !== clientRowId);
      return next.length ? next : [newEmptyRow(`row-${nextRowId.current++}`)];
    });
  }

  return (
    <form id="manual-price-batch-form" action={formAction} autoComplete="off" className="space-y-3">
      {pending && <ComparisonLoadingOverlay />}
      <div className="flex min-h-10 flex-wrap items-center gap-3 py-3">
        <Link href="/admin/prices" className="cc-outline-icon-action">
          <Image
            unoptimized
            loading="eager"
            width={16}
            height={16}
            src="/carboot/back.svg"
            alt=""
            aria-hidden="true"
            className="size-4"
          />
          Voltar aos preços
        </Link>
        {state.status !== 'idle' && (
          <p
            aria-live="polite"
            role={state.status === 'success' ? 'status' : 'alert'}
            className={`min-w-0 flex-1 text-sm ${state.status === 'success' ? 'text-[#16854A]' : 'text-[#B4493A]'}`}
          >
            {state.message}
            {state.status === 'success' && state.batchId ? ` Lote #${state.batchId}.` : ''}
          </p>
        )}
      </div>
      <div className="flex flex-wrap items-end gap-2 rounded-md border border-[#D6DEE3] bg-white p-3">
        <label className="min-w-[200px] flex-1 text-xs font-semibold text-[#61747B]">
          Preencher por marca
          <select
            aria-label="Marca para preenchimento em lote"
            disabled={pending}
            className="ui-field mt-1 !h-10 w-full"
            value={brand}
            onChange={(event) => {
              if (
                filledCount > 0 &&
                !window.confirm('Trocar a marca e limpar as linhas não salvas?')
              )
                return;
              setBrand(event.target.value);
              setBrandFeedback('');
              setRows([newEmptyRow(`row-${nextRowId.current++}`)]);
            }}
          >
            <option value="">Selecione uma marca</option>
            {brands.map((name) => (
              <option key={name} value={name}>
                {name}
              </option>
            ))}
          </select>
        </label>
        <button
          type="button"
          disabled={!brand || pending}
          className="cc-btn cc-btn--m cc-btn--secondary !h-10"
          onClick={loadBrand}
        >
          Carregar versões
        </button>
      </div>
      {brandFeedback && (
        <p role="status" className="text-sm text-text-secondary">
          {brandFeedback}
        </p>
      )}
      <input name="rows" type="hidden" value={JSON.stringify(rows)} />

      <div className="ui-table-frame max-h-[calc(100dvh-22rem)] overflow-y-auto overscroll-contain">
        <div className="sticky top-0 z-20 hidden min-h-8 grid-cols-[minmax(18rem,2fr)_minmax(9rem,1fr)_minmax(9rem,1fr)_minmax(9rem,1fr)_3rem] items-center gap-3 border-b border-border bg-[#DCE8ED] px-3 text-[0.6875rem] font-semibold uppercase tracking-wider text-text-muted md:grid">
          <span>Veículo</span>
          <span>Preço público</span>
          <span>Início</span>
          <span>Fim</span>
          <span className="sr-only">Ações</span>
        </div>

        <fieldset disabled={pending}>
          {rows.map((row, index) => {
            const errors: ManualPriceBatchRowFieldErrorsDto =
              state.rowErrors[row.clientRowId] ?? {};
            const isLastEmpty = index === rows.length - 1 && isOperationallyEmpty(row);
            const maxReached = isLastEmpty && filledCount >= 100;
            const prefix = `batch-${row.clientRowId}`;

            return (
              <div
                className="grid gap-3 border-b border-border px-3 py-3 last:border-b-0 md:grid-cols-[minmax(18rem,2fr)_minmax(9rem,1fr)_minmax(9rem,1fr)_minmax(9rem,1fr)_3rem] md:py-2"
                key={row.clientRowId}
              >
                <div>
                  <AdminProductCombobox
                    brand={brand}
                    disabled={maxReached}
                    error={Boolean(errors.productId || errors.row)}
                    errorDescriptionId={
                      errors.productId || errors.row ? `${prefix}-product-error` : undefined
                    }
                    label={`Veículo — linha ${index + 1}`}
                    hideLabel
                    onChange={(productId) => updateRow(row.clientRowId, { productId })}
                    options={products}
                    value={row.productId}
                  />
                  <FieldError
                    id={`${prefix}-product-error`}
                    messages={errors.productId ?? errors.row}
                  />
                </div>

                <label className="block text-xs font-semibold text-text-secondary">
                  <span className="md:sr-only">Preço público</span>
                  <input
                    aria-describedby={errors.amount ? `${prefix}-amount-error` : undefined}
                    aria-invalid={Boolean(errors.amount)}
                    autoComplete="off"
                    className={inputClass}
                    disabled={maxReached}
                    inputMode="decimal"
                    onChange={(event) => updateMoney(row.clientRowId, event.currentTarget)}
                    placeholder="159.990,00"
                    value={row.amount}
                  />
                  <FieldError id={`${prefix}-amount-error`} messages={errors.amount} />
                </label>

                <label className="block text-xs font-semibold text-text-secondary">
                  <span className="md:sr-only">Início da vigência</span>
                  <input
                    aria-describedby={errors.startsOn ? `${prefix}-start-error` : undefined}
                    aria-invalid={Boolean(errors.startsOn)}
                    className={inputClass}
                    disabled={maxReached}
                    onChange={(event) =>
                      updateRow(row.clientRowId, { startsOn: event.target.value })
                    }
                    type="date"
                    value={row.startsOn}
                  />
                  <FieldError id={`${prefix}-start-error`} messages={errors.startsOn} />
                </label>

                <label className="block text-xs font-semibold text-text-secondary">
                  <span className="md:sr-only">Fim da vigência (opcional)</span>
                  <input
                    aria-describedby={errors.endsOn ? `${prefix}-end-error` : undefined}
                    aria-invalid={Boolean(errors.endsOn)}
                    className={inputClass}
                    disabled={maxReached}
                    onChange={(event) => updateRow(row.clientRowId, { endsOn: event.target.value })}
                    type="date"
                    value={row.endsOn}
                  />
                  <FieldError id={`${prefix}-end-error`} messages={errors.endsOn} />
                </label>

                <button
                  aria-label={`Remover linha ${index + 1}`}
                  className="grid size-10 place-items-center rounded-md hover:bg-[#EAF1F4] disabled:cursor-not-allowed disabled:opacity-40"
                  disabled={isLastEmpty}
                  onClick={() => removeRow(row.clientRowId)}
                  type="button"
                >
                  <Image
                    unoptimized
                    loading="eager"
                    width={16}
                    height={16}
                    src="/carboot/close.svg"
                    alt=""
                    aria-hidden="true"
                    className="size-4 object-contain"
                  />
                </button>
              </div>
            );
          })}
        </fieldset>
      </div>

      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <p className="text-sm text-text-muted">
          {filledCount}/100 linhas preenchidas. O salvamento é atômico e publica os preços
          informados.
        </p>

        <button
          type="submit"
          disabled={pending || filledCount === 0}
          className="cc-btn cc-btn--m cc-btn--primary !h-10"
        >
          {pending ? 'Salvando…' : 'Salvar preços'}
        </button>
      </div>
    </form>
  );
}
