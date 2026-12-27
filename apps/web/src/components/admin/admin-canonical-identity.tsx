'use client';
import { useEffect, useMemo, useRef, useState } from 'react';
import type { MmvResolutionIdentity, MmvResolutionSearch } from '@compra-car/contracts';
import { LatestMmvRequest } from '@/application/admin/mmv-resolution-search';
import { AdminProductCombobox } from './admin-product-combobox';

export function AdminCanonicalIdentity({
  identity,
  productId,
  initialIdentity,
  onReady,
  onPick,
}: {
  readonly identity: { brand: string; model: string; version: string };
  readonly productId?: string;
  readonly initialIdentity: { brand: string; model: string; version: string; modelYear: string };
  readonly onReady: (ready: boolean) => void;
  readonly onPick: (identity: { brand: string; model: string; version: string }) => void;
}) {
  const [search, setSearch] = useState<MmvResolutionSearch | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [selected, setSelected] = useState('');
  const [query, setQuery] = useState('');
  const [confirmed, setConfirmed] = useState(false);
  const [commandId, setCommandId] = useState('');
  const [token, setToken] = useState('');
  const [contextReady, setContextReady] = useState(!productId);
  const latest = useMemo(() => new LatestMmvRequest(), []);
  const initial = useRef(initialIdentity);
  useEffect(() => {
    setCommandId(crypto.randomUUID());
  }, []);
  useEffect(() => {
    if (!productId) return;
    const abort = new AbortController();
    void fetch(`/api/admin/identities?productId=${encodeURIComponent(productId)}`, {
      cache: 'no-store',
      signal: abort.signal,
    })
      .then(async (r) => {
        const body = await r.json();
        if (!r.ok) throw new Error(body.error || 'Não foi possível abrir o cadastro.');
        const current = body.product.product;
        const before = initial.current;
        if (
          current.brand !== before.brand ||
          current.model !== before.model ||
          current.version !== before.version ||
          String(current.modelYear) !== before.modelYear
        )
          throw new Error('O cadastro foi alterado. Recarregue a página antes de salvar.');
        if (!abort.signal.aborted) {
          setToken(body.product.contextToken);
          setContextReady(true);
        }
      })
      .catch((e) => {
        if (!abort.signal.aborted)
          setError(e instanceof Error ? e.message : 'Não foi possível abrir o cadastro.');
      });
    return () => abort.abort();
  }, [productId]);
  useEffect(() => {
    latest.cancel();
    setLoading(true);
    setSelected('');
    setConfirmed(false);
    if (contextReady) setError('');
    const timeout = setTimeout(() => {
      if (!identity.brand.trim() || !identity.model.trim() || !identity.version.trim()) {
        setSearch(null);
        setLoading(false);
        return;
      }
      const idn: MmvResolutionIdentity = {
        brand: identity.brand,
        model: identity.model,
        version: identity.version,
        powertrain: null,
        propulsion: null,
        bodyStyle: null,
      };
      const args = new URLSearchParams({ identity: JSON.stringify(idn), q: query });
      void latest.run<{ search: MmvResolutionSearch }>(
        `/api/admin/identities?${args}`,
        (data) => {
          setSearch(data.search);
          setLoading(false);
        },
        (e) => {
          setError(e);
          setLoading(false);
          setSearch(null);
        },
      );
    }, 250);
    return () => {
      clearTimeout(timeout);
      latest.cancel();
    };
  }, [identity.brand, identity.model, identity.version, query, latest, contextReady]);
  const exact = search?.status === 'EXACT' || search?.status === 'ALIAS';
  const ready =
    !!commandId && contextReady && !loading && !error && !!search && (exact || confirmed);
  useEffect(() => onReady(ready), [ready, onReady]);
  const compatible = search?.matches.filter((m) => m.compatible) ?? [];
  const options = compatible.map((m) => ({
    id: m.id,
    displayName: [m.brand, m.model, m.version].join(' · '),
    isActive: true,
    isPublic: true,
  }));
  return (
    <div className="ui-surface mt-4 space-y-2 p-3">
      <input type="hidden" name="canonicalCommandId" value={commandId} />
      <input type="hidden" name="canonicalContextToken" value={token} />
      <input type="hidden" name="canonicalConfirmed" value={String(confirmed)} />
      <input type="hidden" name="canonicalTargetId" value={selected} />
      <AdminProductCombobox
        label="Identidade do cadastro"
        options={options}
        value={selected}
        remoteResults
        clearLabel="Limpar identidade"
        emptyMessage={
          loading
            ? 'Buscando…'
            : error
              ? 'Busca indisponível.'
              : 'Nenhuma identidade compatível encontrada.'
        }
        onQueryChange={(value) => {
          const next = options.some((o) => o.displayName === value) ? '' : value;
          if (next !== query) {
            latest.cancel();
            setLoading(true);
            setQuery(next);
          }
        }}
        onChange={(id) => {
          setSelected(id);
          const match = compatible.find((m) => m.id === id);
          if (match) onPick(match);
        }}
      />
      {error ? (
        <p role="alert" className="text-sm">
          {error}
        </p>
      ) : loading ? (
        <p role="status" className="text-xs">
          Buscando identidades…
        </p>
      ) : exact ? (
        <p className="text-xs">A identidade existente será reutilizada ao salvar.</p>
      ) : search ? (
        <>
          <p className="text-xs">
            {search.status === 'POSSIBLE_DUPLICATE'
              ? 'Há outras versões do modelo. Confira os nomes antes de criar.'
              : 'Esta identidade ainda não está cadastrada.'}
          </p>
          <button
            type="button"
            className="ui-button ui-button--secondary"
            onClick={() => setConfirmed(true)}
            disabled={confirmed}
          >
            {confirmed ? 'Identidade selecionada para criação' : 'CRIAR IDENTIDADE'}
          </button>
          <p className="text-xs">
            A criação e a associação serão aplicadas juntas ao salvar o produto.
          </p>
        </>
      ) : null}
    </div>
  );
}
