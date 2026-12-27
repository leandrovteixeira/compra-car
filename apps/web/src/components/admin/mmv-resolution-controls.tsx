'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import type {
  MmvResolutionCommand,
  MmvResolutionContext,
  MmvResolutionIdentity,
  MmvResolutionReceipt,
  MmvResolutionSearch,
} from '@compra-car/contracts';
import { AdminProductCombobox } from './admin-product-combobox';
import { LatestMmvRequest } from '@/application/admin/mmv-resolution-search';

const endpoint = '/api/admin/agents/mmv-resolution';
const label = (i: MmvResolutionIdentity) =>
  [i.brand, i.model, i.version].filter(Boolean).join(' · ');
const statusLabels = {
  EXACT: 'Correspondência exata',
  ALIAS: 'Alias confirmado',
  POSSIBLE_DUPLICATE: 'Possível duplicidade',
  NONE: 'Identidade inexistente',
};

export function MmvResolutionControls({
  findingId,
  identityKey = null,
  onCurrentIdentity,
}: {
  readonly findingId: string;
  readonly identityKey?: string | null;
  readonly onCurrentIdentity?: (identity: MmvResolutionIdentity) => void;
}) {
  const [context, setContext] = useState<MmvResolutionContext | null>(null);
  const [error, setError] = useState('');
  const [revision, setRevision] = useState(0);
  const [chosenIdentity, setChosenIdentity] = useState(identityKey);
  useEffect(() => {
    const abort = new AbortController();
    setContext(null);
    setError('');
    const query = new URLSearchParams({ findingId });
    if (chosenIdentity) query.set('identityKey', chosenIdentity);
    void fetch(`${endpoint}?${query}`, { cache: 'no-store', signal: abort.signal })
      .then(async (r) => {
        const body = await r.json();
        if (!r.ok) throw new Error(body.error || 'Não foi possível abrir a revisão.');
        if (!abort.signal.aborted) {
          setContext(body);
          onCurrentIdentity?.(body.currentIdentity);
        }
      })
      .catch((e) => {
        if (!abort.signal.aborted)
          setError(e instanceof Error ? e.message : 'Não foi possível abrir a revisão.');
      });
    return () => abort.abort();
  }, [findingId, chosenIdentity, revision, onCurrentIdentity]);
  if (error)
    return (
      <div role="alert" className="ui-form-section text-sm">
        {error}
        <button
          type="button"
          className="ui-button ui-button--secondary mt-2"
          onClick={() => setRevision((v) => v + 1)}
        >
          Atualizar revisão
        </button>
      </div>
    );
  if (!context)
    return (
      <p role="status" className="text-sm">
        Carregando revisão…
      </p>
    );
  return (
    <>
      {(context.availableIdentities?.length ?? 0) > 1 ? (
        <label className="block text-xs">
          Identidade observada
          <select
            className="ui-field mt-1"
            value={context.selectedIdentityKey ?? ''}
            onChange={(e) => setChosenIdentity(e.target.value)}
          >
            {context.availableIdentities!.map((i) => (
              <option key={i.key} value={i.key}>
                {i.label}
              </option>
            ))}
          </select>
        </label>
      ) : null}
      <MmvResolutionForm
        key={context.contextToken}
        context={context}
        identityKey={context.selectedIdentityKey ?? chosenIdentity}
        onRefresh={() => setRevision((v) => v + 1)}
      />
    </>
  );
}

export function MmvResolutionForm({
  context,
  identityKey,
  onRefresh,
  initialSearch,
}: {
  readonly context: MmvResolutionContext;
  readonly identityKey: string | null;
  readonly onRefresh: () => void;
  readonly initialSearch?: MmvResolutionSearch;
}) {
  const router = useRouter();
  const [draft, setDraft] = useState({
    ...context.currentIdentity,
    brand: context.currentIdentity.brand ?? '',
    model: context.currentIdentity.model ?? '',
    version: context.currentIdentity.version ?? '',
  });
  const [selected, setSelected] = useState('');
  const [query, setQuery] = useState('');
  const [search, setSearch] = useState<MmvResolutionSearch | null>(initialSearch ?? null);
  const [searching, setSearching] = useState(!initialSearch);
  const [searchError, setSearchError] = useState('');
  const [searchRevision, setSearchRevision] = useState(0);
  const [saving, setSaving] = useState(false);
  const [blocked, setBlocked] = useState(false);
  const [message, setMessage] = useState('');
  const [receipt, setReceipt] = useState<MmvResolutionReceipt | null>(null);
  const key = useRef<string | null>(null);
  const latest = useMemo(() => new LatestMmvRequest(), []);
  const options = (search?.matches ?? [])
    .filter((m) => m.compatible)
    .map((m) => ({
      id: m.id,
      displayName: `${label(m)} · ${statusLabels[m.match]}`,
      isActive: true,
      isPublic: true,
    }));
  const exact = search?.status === 'EXACT' || search?.status === 'ALIAS';
  const valid =
    draft.brand.trim() && draft.model.trim() && (!context.product || draft.version.trim());

  useEffect(() => {
    latest.cancel();
    setSearching(true);
    setSearchError('');
    const timeout = setTimeout(() => {
      if (!draft.brand.trim() || !draft.model.trim()) {
        setSearch(null);
        setSearching(false);
        return;
      }
      const params = new URLSearchParams({
        findingId: context.findingId,
        identity: JSON.stringify(draft),
        q: query,
      });
      if (identityKey) params.set('identityKey', identityKey);
      void latest.run<MmvResolutionSearch>(
        `${endpoint}?${params}`,
        (result) => {
          setSearch(result);
          setSearching(false);
        },
        (error) => {
          setSearch(null);
          setSearchError(error);
          setSearching(false);
        },
      );
    }, 250);
    return () => {
      clearTimeout(timeout);
      latest.cancel();
    };
  }, [draft, query, context.findingId, identityKey, latest, searchRevision]);

  function edit(field: 'brand' | 'model' | 'version', value: string) {
    latest.cancel();
    setSearching(true);
    setSearch(null);
    setSelected('');
    setMessage('');
    setDraft((old) => ({ ...old, [field]: value }));
  }
  async function decide(action: MmvResolutionCommand['action']) {
    if (saving || blocked || (action !== 'REJECT' && (!valid || searching || !search))) return;
    setSaving(true);
    setMessage('');
    key.current ??= crypto.randomUUID();
    const command: MmvResolutionCommand = {
      action,
      identity: draft,
      contextToken: context.contextToken,
      findingFingerprint: context.findingFingerprint,
      idempotencyKey: key.current,
      mmvId: selected || null,
      confirmed: true,
      distinctConfirmed: true,
      sameProductConfirmed: true,
      evidenceIds: [],
      reference: null,
      note: '',
    };
    try {
      const response = await fetch(endpoint, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ findingId: context.findingId, identityKey, command }),
      });
      const body = await response.json();
      if (!response.ok) {
        if (body.code === 'MMV_REVIEW_STALE') {
          setBlocked(true);
          onRefresh();
        }
        if (body.code === 'MMV_REVIEW_NOT_ACTIVE' || body.code === 'MMV_PRODUCT_ALREADY_LINKED') {
          setBlocked(true);
          router.refresh();
        }
        if (body.code === 'MMV_EXACT_EXISTS') {
          setSearchRevision((v) => v + 1);
          setSelected('');
        }
        throw new Error(
          body.error || 'Não foi possível concluir. Atualize a revisão e tente novamente.',
        );
      }
      setReceipt(body);
      router.refresh();
    } catch (e) {
      setMessage(e instanceof Error ? e.message : 'Não foi possível concluir.');
    } finally {
      setSaving(false);
    }
  }
  if (receipt)
    return (
      <p role="status" className="ui-form-section text-sm">
        {receipt.action === 'REJECT'
          ? 'Proposta rejeitada. Cadastro preservado.'
          : receipt.action === 'LINK'
            ? 'Identidade vinculada.'
            : 'Identidade criada e aplicada.'}
      </p>
    );
  return (
    <div className="ui-form-section space-y-3" aria-label="Resolver identidade">
      <p className="text-sm font-semibold">
        {label(context.currentIdentity)}
        {context.product ? ` · MY${context.product.modelYear}` : ''}
      </p>
      <fieldset disabled={saving || blocked} className="grid gap-3 sm:grid-cols-3">
        {(['brand', 'model', 'version'] as const).map((field) => (
          <label className="text-xs" key={field}>
            {
              {
                brand: 'Marca',
                model: 'Modelo',
                version:
                  context.identityLevel === 'MM' && !context.product
                    ? 'Versão comercial (opcional)'
                    : 'Versão comercial',
              }[field]
            }
            <input
              className="ui-field mt-1 w-full"
              value={draft[field]}
              maxLength={field === 'brand' ? 120 : 200}
              onChange={(e) => edit(field, e.target.value)}
            />
          </label>
        ))}
      </fieldset>
      <AdminProductCombobox
        label="Vincular identidade existente"
        options={options}
        value={selected}
        remoteResults
        clearLabel="Limpar seleção"
        disabled={saving || blocked}
        emptyMessage={
          searching
            ? 'Buscando…'
            : searchError
              ? 'Busca indisponível.'
              : 'Nenhuma identidade compatível encontrada.'
        }
        onChange={setSelected}
        onQueryChange={(value) => {
          const next = options.some((o) => o.displayName === value) ? '' : value;
          if (next !== query) {
            latest.cancel();
            setSearching(true);
            setQuery(next);
          }
        }}
      />
      {searchError ? (
        <p role="alert" className="text-sm">
          {searchError}
        </p>
      ) : searching ? (
        <p role="status" className="text-xs">
          Buscando identidades…
        </p>
      ) : search ? (
        <p role="status" className="text-xs">
          {statusLabels[search.status]}
          {exact ? '. Selecione a identidade para vincular.' : ''}
        </p>
      ) : null}
      {search?.matches
        .filter((m) => !m.compatible)
        .map((m) => (
          <p className="text-xs text-text-secondary" key={m.id}>
            {label(m)}
            {m.propulsion ? ` · ${m.propulsion}` : ''}
            {m.powertrain ? ` · ${m.powertrain}` : ''}
            {m.bodyStyle ? ` · ${m.bodyStyle}` : ''} · Compare a versão e a configuração antes de
            criar.
          </p>
        ))}
      {search?.productContexts?.length ? (
        <details className="text-xs">
          <summary className="cursor-pointer">Produtos existentes como contexto</summary>
          {search.productContexts.map((p) => (
            <p key={p.id}>
              {p.brand} · {p.model} · {p.version} · MY{p.modelYear} ·{' '}
              {p.canonical ? 'Produto associado' : 'Produto sem identidade canônica vinculada'}
            </p>
          ))}
        </details>
      ) : null}
      <details className="text-xs">
        <summary className="cursor-pointer">Ver evidências</summary>
        <p className="mt-2">
          Proposta observada: {label(context.agentIdentity)}. Confira as fontes antes de decidir a
          identidade.
        </p>
        {context.evidence.map((e) => (
          <div className="mt-2" key={e.id}>
            {e.url ? (
              <a
                className="underline break-all"
                href={e.url}
                target="_blank"
                rel="noopener noreferrer"
              >
                {e.title || e.url}
              </a>
            ) : (
              <span>Referência registrada</span>
            )}
            <p>{e.excerpt}</p>
          </div>
        ))}
      </details>
      {message ? (
        <p role="alert" className="text-sm">
          {message}
        </p>
      ) : null}
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className="ui-button ui-button--primary"
          disabled={saving || blocked || searching || !selected || !valid}
          onClick={() => void decide('LINK')}
        >
          VINCULAR
        </button>
        <button
          type="button"
          className="ui-button ui-button--secondary"
          disabled={saving || blocked || searching || !search || exact || !valid}
          onClick={() => void decide('CREATE')}
        >
          CRIAR
        </button>
        <button
          type="button"
          className="ui-button ui-button--destructive"
          disabled={saving || blocked}
          onClick={() => void decide('REJECT')}
        >
          REJEITAR
        </button>
      </div>
      <p className="text-xs text-text-muted">Sem decisão, permanece AGUARDANDO.</p>
    </div>
  );
}
