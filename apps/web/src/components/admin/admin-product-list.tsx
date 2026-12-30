'use client';

import type { AdminProductListItem } from '@/server/admin-product-service';
import { Fragment, useEffect, useRef, useState, useTransition, type FormEvent } from 'react';
import { useRouter } from 'next/navigation';
import Link from 'next/link';
import {
  duplicateAdminProductInlineAction,
  updateAdminProductInlineAction,
} from '@/app/admin/products/actions';
import { createAdminProductAction } from '@/app/admin/products/new/actions';
import { ComparisonLoadingOverlay } from './comparison-loading-overlay';
import { AdminProductStatusToggle } from './admin-product-status-toggle';
import { AdminCanonicalIdentity } from './admin-canonical-identity';
import { FipeManualLookup } from './fipe-manual-lookup';

interface AdminProductListProps {
  readonly products: readonly AdminProductListItem[];
  readonly brands: readonly string[];
  readonly initialNew?: boolean;
  readonly initialIdentity?: { brand: string; model: string; version: string };
}

type Mode = 'edit' | 'duplicate';
type Draft = {
  brand: string;
  model: string;
  version: string;
  modelYear: string;
  isActive: boolean;
  isPublic: boolean;
};

function draftFrom(product: AdminProductListItem, mode: Mode): Draft {
  return {
    brand: product.brand,
    model: product.model,
    version: product.version,
    modelYear: mode === 'duplicate' ? String(Number(product.modelYear) + 1) : product.modelYear,
    isActive: mode === 'edit' ? product.isActive : false,
    isPublic: mode === 'edit' ? product.isPublic : false,
  };
}

const cellInput =
  'h-8 w-full min-w-0 rounded-md border border-[#D6DEE3] bg-white px-2 text-sm text-[#1A1D21] focus:border-[#9ABCC8] focus:outline-none focus:ring-2 focus:ring-[#9ABCC8]/25';

export function AdminProductList({
  products,
  brands,
  initialNew = false,
  initialIdentity,
}: AdminProductListProps) {
  const canonicalQa = process.env.NEXT_PUBLIC_APP_ENV === 'qa';
  const [canonicalNewReady, setCanonicalNewReady] = useState(!canonicalQa);
  const [canonicalEditReady, setCanonicalEditReady] = useState(!canonicalQa);
  const router = useRouter();
  const [opened, setOpened] = useState<{ id: string; mode: Mode } | null>(null);
  const [creating, setCreating] = useState(initialNew);
  useEffect(() => {
    if (initialNew) setCreating(true);
  }, [initialNew]);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [newDraft, setNewDraft] = useState({
    brand: initialIdentity?.brand ?? '',
    model: initialIdentity?.model ?? '',
    version: initialIdentity?.version ?? '',
    modelYear: '',
  });
  const incrementalCommand = useRef<string | null>(null);
  useEffect(() => {
    incrementalCommand.current = null;
  }, [newDraft.brand, newDraft.model, newDraft.version]);
  const [message, setMessage] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();

  const start = (product: AdminProductListItem, mode: Mode) => {
    setOpened({ id: product.id, mode });
    setDraft(draftFrom(product, mode));
    setMessage(null);
  };

  const cancel = () => {
    setCreating(false);
    setOpened(null);
    setDraft(null);
    setMessage(null);
  };

  const submit = (event: FormEvent<HTMLFormElement>, product: AdminProductListItem, mode: Mode) => {
    event.preventDefault();
    if (!draft || pending) return;
    const data = new FormData(event.currentTarget);
    data.set('brand', draft.brand);
    data.set('model', draft.model);
    data.set('version', draft.version);
    data.set('modelYear', draft.modelYear);
    data.set('isActive', String(draft.isActive));
    data.set('isPublic', String(draft.isPublic));
    setMessage(null);
    startTransition(async () => {
      try {
        const result =
          mode === 'edit'
            ? await updateAdminProductInlineAction(product.id, data)
            : await duplicateAdminProductInlineAction(product.id, data);
        if (result.status === 'success') {
          cancel();
          router.refresh();
        } else {
          const firstError = Object.values(result.fieldErrors).flat()[0];
          setMessage(
            ('message' in result && typeof result.message === 'string' ? result.message : '') ||
              firstError ||
              'Revise os campos informados.',
          );
        }
      } catch {
        setMessage('Não foi possível salvar. Nenhuma alteração foi confirmada.');
      }
    });
  };

  const editor = (product: AdminProductListItem, mode: Mode) => {
    if (!draft) return null;
    return (
      <tr className="border-l-4 border-l-[#EF7732] bg-[#F4F9FB]" key={product.id + '-' + mode}>
        <td colSpan={5} className="px-3 py-3">
          <form onSubmit={(event) => submit(event, product, mode)}>
            {mode === 'duplicate' && (
              <div className="mb-2 text-xs font-semibold text-[#61747B]">
                NOVO MODELO — CÓPIA DE {product.brand} {product.model} {product.version}{' '}
                {product.modelYear}
              </div>
            )}
            <div className="flex flex-wrap items-center gap-2">
              <label className="min-w-[7.5rem] flex-[1_1_8rem]">
                <span className="sr-only">Marca</span>
                <select
                  aria-label="Marca"
                  className={cellInput}
                  value={draft.brand}
                  onChange={(e) => setDraft({ ...draft, brand: e.target.value })}
                >
                  {[...new Set([...brands, draft.brand])]
                    .sort((a, b) => a.localeCompare(b, 'pt-BR', { sensitivity: 'base' }))
                    .map((brand) => (
                      <option key={brand} value={brand}>
                        {brand}
                      </option>
                    ))}
                </select>
              </label>
              <label className="min-w-[8rem] flex-[1_1_11rem]">
                <span className="sr-only">Modelo</span>
                <input
                  aria-label="Modelo"
                  className={cellInput}
                  required
                  value={draft.model}
                  onChange={(e) => setDraft({ ...draft, model: e.target.value })}
                />
              </label>
              <label className="min-w-[12rem] flex-[2_1_21rem]">
                <span className="sr-only">Versão</span>
                <input
                  aria-label="Versão"
                  className={cellInput}
                  required
                  value={draft.version}
                  onChange={(e) => setDraft({ ...draft, version: e.target.value })}
                />
              </label>
              <label className="w-24">
                <span className="sr-only">Ano-modelo</span>
                <input
                  aria-label="Ano-modelo"
                  className={cellInput}
                  inputMode="numeric"
                  required
                  value={draft.modelYear}
                  onChange={(e) => setDraft({ ...draft, modelYear: e.target.value })}
                />
              </label>
              {mode === 'duplicate' && (
                <>
                  <label className="flex items-center gap-1 text-xs">
                    <input
                      type="checkbox"
                      checked={draft.isActive}
                      onChange={(e) =>
                        setDraft({
                          ...draft,
                          isActive: e.target.checked,
                          isPublic: e.target.checked ? draft.isPublic : false,
                        })
                      }
                    />{' '}
                    Ativo
                  </label>
                  <label className="flex items-center gap-1 text-xs">
                    <input
                      type="checkbox"
                      checked={draft.isPublic}
                      disabled={!draft.isActive}
                      onChange={(e) => setDraft({ ...draft, isPublic: e.target.checked })}
                    />{' '}
                    Público
                  </label>
                </>
              )}
              <button
                type="submit"
                disabled={pending || !canonicalEditReady}
                className="cc-btn cc-btn--p cc-btn--primary"
              >
                {pending ? 'Salvando…' : 'Salvar'}
              </button>
              <button
                type="button"
                disabled={pending}
                onClick={cancel}
                className="cc-btn cc-btn--p cc-btn--secondary admin-catalog-action"
              >
                Cancelar
              </button>
            </div>
            {canonicalQa ? (
              <AdminCanonicalIdentity
                key={product.id + mode}
                identity={draft}
                initialIdentity={draftFrom(product, mode)}
                productId={mode === 'edit' ? product.id : undefined}
                onReady={setCanonicalEditReady}
                onPick={(identity) => setDraft((v) => (v ? { ...v, ...identity } : v))}
              />
            ) : null}
            {message && (
              <p role="alert" className="mt-2 text-sm text-red-700">
                {message}
              </p>
            )}
          </form>
          {canonicalQa && mode === 'edit' ? <FipeManualLookup productId={product.id} /> : null}
        </td>
      </tr>
    );
  };

  const create = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (pending) return;
    if (!brands.includes(newDraft.brand)) {
      setMessage('Selecione uma marca cadastrada.');
      return;
    }
    const data = new FormData(event.currentTarget);
    for (const [key, value] of Object.entries(newDraft)) data.set(key, value.trim());
    data.set('isActive', 'false');
    data.set('isPublic', 'false');
    setMessage(null);
    startTransition(async () => {
      try {
        if (canonicalQa && !newDraft.modelYear.trim()) {
          incrementalCommand.current ??= crypto.randomUUID();
          const response = await fetch('/api/admin/identities', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ identity: newDraft, commandId: incrementalCommand.current }),
          });
          const result = await response.json();
          if (!response.ok) throw new Error('INCREMENTAL_IDENTITY_SAVE_FAILED');
          setMessage(
            result.receipt.identityLevel === 'MM'
              ? 'Modelo salvo. Adicione versão e ano-modelo quando disponíveis.'
              : 'Versão salva sem ano-modelo. Nenhum produto foi publicado.',
          );
          router.refresh();
          return;
        }
        const result = await createAdminProductAction(
          {
            status: 'idle',
            values: {
              brand: '',
              model: '',
              version: '',
              modelYear: '',
              isActive: false,
              isPublic: false,
            },
            fieldErrors: {},
          },
          data,
        );
        if (result.status === 'success') {
          setNewDraft({ brand: '', model: '', version: '', modelYear: '' });
          setCreating(false);
          router.replace('/admin/products', { scroll: false });
          router.refresh();
        } else {
          setMessage(
            ('message' in result && typeof result.message === 'string' ? result.message : '') ||
              Object.values(result.fieldErrors).flat()[0] ||
              'Revise os campos.',
          );
        }
      } catch {
        setMessage('Não foi possível cadastrar o veículo.');
      }
    });
  };

  return (
    <div className="admin-catalog-table-frame min-w-0 overflow-hidden rounded-lg border border-[#D6DEE3] bg-white">
      {pending && <ComparisonLoadingOverlay />}
      <div className="admin-catalog-table-scroll min-w-0 w-full overflow-auto [scrollbar-gutter:stable]">
        <table
          data-editing={opened ? 'true' : 'false'}
          className="ui-table w-full min-w-[56rem] table-fixed"
        >
          <caption className="sr-only">Veículos cadastrados</caption>
          <colgroup>
            <col />
            <col style={{ width: '11%' }} />
            <col style={{ width: '11%' }} />
            <col style={{ width: '11%' }} />
            <col style={{ width: '11%' }} />
          </colgroup>
          <thead className="admin-catalog-table-header bg-[#DCE8ED]">
            <tr>
              <th scope="col">Veículo</th>
              <th className="text-center" scope="col">
                Atividade
              </th>
              <th className="text-center" scope="col">
                Publicação
              </th>
              <th className="text-center" scope="col">
                Editar
              </th>
              <th className="text-center" scope="col">
                Duplicar
              </th>
            </tr>
          </thead>
          <tbody>
            {creating && (
              <tr className="bg-[#F4F9FB] shadow-[inset_4px_0_0_#EF7732]">
                <td>
                  <form id="catalog-new-vehicle" onSubmit={create}>
                    <p className="mb-2 text-xs font-semibold text-[#61747B]">
                      NOVO VEÍCULO — CADASTRO MANUAL
                    </p>
                    {canonicalQa ? (
                      <p className="mb-2 text-xs text-text-secondary">
                        Salve somente marca e modelo, adicione uma versão sem ano-modelo ou informe
                        o ano-modelo para criar o produto privado.
                      </p>
                    ) : null}
                    <div className="grid min-w-0 grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)_minmax(0,2fr)_minmax(5rem,.8fr)] gap-2">
                      <label className="min-w-0">
                        <span className="sr-only">Marca</span>
                        <select
                          aria-label="Marca"
                          required
                          className={cellInput}
                          value={newDraft.brand}
                          onChange={(event) =>
                            setNewDraft((d) => ({ ...d, brand: event.target.value }))
                          }
                        >
                          <option value="">Marca...</option>
                          {brands.map((brand) => (
                            <option key={brand} value={brand}>
                              {brand}
                            </option>
                          ))}
                        </select>
                      </label>
                      {(['model', 'version', 'modelYear'] as const).map((field) => (
                        <label key={field} className="min-w-0">
                          <span className="sr-only">
                            {{ model: 'Modelo', version: 'Versão', modelYear: 'Ano-modelo' }[field]}
                          </span>
                          <input
                            className={cellInput}
                            required={
                              field === 'model' ||
                              !canonicalQa ||
                              (field === 'version' && !!newDraft.modelYear)
                            }
                            value={newDraft[field]}
                            placeholder={
                              { model: 'Modelo', version: 'Versão', modelYear: 'Ano-modelo' }[field]
                            }
                            inputMode={field === 'modelYear' ? 'numeric' : undefined}
                            onChange={(event) =>
                              setNewDraft((d) => ({ ...d, [field]: event.target.value }))
                            }
                          />
                        </label>
                      ))}
                    </div>
                    {canonicalQa && newDraft.version && newDraft.modelYear ? (
                      <AdminCanonicalIdentity
                        identity={newDraft}
                        initialIdentity={newDraft}
                        onReady={setCanonicalNewReady}
                        onPick={(identity) => setNewDraft((v) => ({ ...v, ...identity }))}
                      />
                    ) : null}
                    {message && (
                      <p role="alert" className="mt-2 text-xs text-red-700">
                        {message}
                      </p>
                    )}
                  </form>
                </td>
                <td aria-label="Inativo" className="text-center" />
                <td aria-label="Privado" className="text-center" />
                <td className="text-center align-middle">
                  <div className="h-6" aria-hidden="true" />
                  <button
                    type="submit"
                    form="catalog-new-vehicle"
                    disabled={
                      pending || (canonicalQa && !!newDraft.modelYear && !canonicalNewReady)
                    }
                    className="cc-btn cc-btn--p cc-btn--primary"
                  >
                    {pending ? 'Salvando…' : 'Salvar'}
                  </button>
                </td>
                <td className="text-center align-middle">
                  <div className="h-6" aria-hidden="true" />
                  <button
                    type="button"
                    disabled={pending}
                    onClick={() => {
                      cancel();
                      router.replace('/admin/products', { scroll: false });
                    }}
                    className="cc-btn cc-btn--p cc-btn--secondary admin-catalog-action"
                  >
                    Cancelar
                  </button>
                </td>
              </tr>
            )}
            {products.map((product) => {
              const identity = [
                product.brand,
                product.model,
                product.version,
                product.modelYear,
              ].join(' ');
              return (
                <Fragment key={product.id}>
                  {opened?.id === product.id &&
                    opened.mode === 'duplicate' &&
                    editor(product, 'duplicate')}
                  <tr
                    className={`group cursor-pointer align-middle transition-colors ${opened?.id === product.id ? 'bg-[#EAF1F4]' : opened ? 'odd:bg-white even:bg-[#F8FAFB]' : 'odd:bg-white even:bg-[#F8FAFB] hover:bg-[#EAF1F4]'}`}
                    onClick={(event) => {
                      const target = event.target;
                      if (
                        opened ||
                        (target instanceof Element &&
                          target.closest('a, button, input, select, textarea, label'))
                      )
                        return;
                      router.push(`/admin/products/${product.id}/specs`);
                    }}
                  >
                    <td>
                      {opened?.id === product.id && opened.mode === 'edit' && draft ? (
                        <form
                          id={`catalog-edit-${product.id}`}
                          onSubmit={(event) => submit(event, product, 'edit')}
                          className="grid grid-cols-[1fr_1fr_2fr_5rem] items-center gap-2"
                        >
                          <select
                            aria-label="Marca"
                            className={cellInput}
                            value={draft.brand}
                            onChange={(e) => setDraft({ ...draft, brand: e.target.value })}
                          >
                            {[...new Set([...brands, draft.brand])]
                              .sort((a, b) => a.localeCompare(b, 'pt-BR', { sensitivity: 'base' }))
                              .map((brand) => (
                                <option key={brand} value={brand}>
                                  {brand}
                                </option>
                              ))}
                          </select>
                          <input
                            aria-label="Modelo"
                            className={cellInput}
                            required
                            value={draft.model}
                            onChange={(e) => setDraft({ ...draft, model: e.target.value })}
                          />
                          <input
                            aria-label="Versão"
                            className={cellInput}
                            required
                            value={draft.version}
                            onChange={(e) => setDraft({ ...draft, version: e.target.value })}
                          />
                          <input
                            aria-label="Ano-modelo"
                            className={cellInput}
                            required
                            inputMode="numeric"
                            value={draft.modelYear}
                            onChange={(e) => setDraft({ ...draft, modelYear: e.target.value })}
                          />
                          {canonicalQa ? (
                            <div className="col-span-4">
                              <AdminCanonicalIdentity
                                key={product.id + '-edit'}
                                identity={draft}
                                initialIdentity={draftFrom(product, 'edit')}
                                productId={product.id}
                                onReady={setCanonicalEditReady}
                                onPick={(value) => setDraft((v) => (v ? { ...v, ...value } : v))}
                              />
                            </div>
                          ) : null}
                        </form>
                      ) : (
                        <Link
                          className="block cc-type-data !font-semibold text-[#1A1D21] hover:underline"
                          href={`/admin/products/${product.id}/specs`}
                          title="Abrir ficha técnica"
                        >
                          {identity}
                        </Link>
                      )}

                      {opened?.id === product.id && opened.mode === 'edit' && message && (
                        <p role="alert" className="mt-1 text-xs text-red-700">
                          {message}
                        </p>
                      )}
                    </td>
                    <td className="text-center">
                      <AdminProductStatusToggle
                        productId={product.id}
                        productName={identity}
                        field="isActive"
                        isActive={product.isActive}
                        value={product.isActive}
                      />
                    </td>
                    <td className="text-center">
                      <AdminProductStatusToggle
                        productId={product.id}
                        productName={identity}
                        field="isPublic"
                        isActive={product.isActive}
                        value={product.isPublic}
                      />
                    </td>
                    <td className="text-center">
                      {opened?.id === product.id && opened.mode === 'edit' ? (
                        <button
                          type="submit"
                          form={`catalog-edit-${product.id}`}
                          disabled={pending || !canonicalEditReady}
                          className="cc-btn cc-btn--p cc-btn--primary"
                        >
                          {pending ? 'Salvando…' : 'Salvar'}
                        </button>
                      ) : (
                        <button
                          type="button"
                          disabled={pending || Boolean(opened)}
                          onClick={(event) => {
                            event.stopPropagation();
                            window.setTimeout(() => start(product, 'edit'), 0);
                          }}
                          className="cc-btn cc-btn--p cc-btn--secondary admin-catalog-action"
                        >
                          Editar
                        </button>
                      )}
                    </td>
                    <td className="text-center">
                      {opened?.id === product.id && opened.mode === 'edit' ? (
                        <button
                          type="button"
                          disabled={pending}
                          onClick={cancel}
                          className="cc-btn cc-btn--p border border-[#D6DEE3] !bg-white !text-[#1A1D21] hover:!bg-[#F8FAFB]"
                        >
                          Cancelar
                        </button>
                      ) : (
                        <button
                          type="button"
                          disabled={pending || Boolean(opened)}
                          onClick={() => start(product, 'duplicate')}
                          className="cc-btn cc-btn--p cc-btn--secondary admin-catalog-action"
                        >
                          Duplicar
                        </button>
                      )}
                    </td>
                  </tr>
                </Fragment>
              );
            })}
          </tbody>
        </table>
      </div>
      <p className="border-t border-[#D6DEE3] px-3 py-2 text-xs text-[#61747B]">
        {products.length} {products.length === 1 ? 'veículo encontrado' : 'veículos encontrados'}
      </p>
    </div>
  );
}
