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
const identityText = (i: MmvResolutionIdentity) =>
  [i.brand, i.model, i.version].filter(Boolean).join(' · ');
const kinds = {
  EXACT: 'Correspondência exata',
  ALIAS: 'Alias comercial confirmado',
  POSSIBLE_DUPLICATE: 'Possível duplicidade',
  NONE: 'Nenhuma correspondência',
};
const emptyIdentity = (i: MmvResolutionIdentity): MmvResolutionIdentity => ({
  ...i,
  brand: i.brand ?? '',
  model: i.model ?? '',
  version: i.version ?? '',
});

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
  const [refreshed, setRefreshed] = useState(false);
  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ findingId });
    if (identityKey) query.set('identityKey', identityKey);
    setContext(null);
    setError('');
    void fetch(`${endpoint}?${query}`, { cache: 'no-store', signal: controller.signal })
      .then(async (response) => {
        const body = await response.json();
        if (!response.ok) throw new Error(body.error || 'Erro ao carregar a identidade atual.');
        if (controller.signal.aborted) return;
        setContext(body);
        onCurrentIdentity?.(body.currentIdentity);
      })
      .catch((error) => {
        if (!controller.signal.aborted)
          setError(error instanceof Error ? error.message : 'Erro ao carregar revisão.');
      });
    return () => controller.abort();
  }, [findingId, identityKey, revision, onCurrentIdentity]);

  if (error)
    return (
      <div role="alert" className="ui-form-section text-sm">
        {error}
        <button
          type="button"
          className="ui-button ui-button--secondary mt-2"
          onClick={() => setRevision((n) => n + 1)}
        >
          Tentar novamente
        </button>
      </div>
    );
  if (!context)
    return (
      <p role="status" className="text-sm">
        Carregando identidade atual do produto…
      </p>
    );
  return (
    <>
      {refreshed ? (
        <p role="status" className="text-sm">
          Contexto atualizado. Confira os valores e confirme novamente com base nas fontes.
        </p>
      ) : null}
      <MmvResolutionForm
        key={context.contextToken}
        context={context}
        identityKey={identityKey}
        onRefresh={() => {
          setRefreshed(true);
          setRevision((n) => n + 1);
        }}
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
  const [draft, setDraft] = useState(() => emptyIdentity(context.currentIdentity));
  const [createOpen, setCreateOpen] = useState(false);
  const [selected, setSelected] = useState('');
  const [query, setQuery] = useState('');
  const [search, setSearch] = useState<MmvResolutionSearch | null>(initialSearch ?? null);
  const [searchError, setSearchError] = useState('');
  const [searching, setSearching] = useState(!initialSearch);
  const [searchRevision, setSearchRevision] = useState(0);
  const [evidenceIds, setEvidenceIds] = useState<string[]>([]);
  const [referenceUrl, setReferenceUrl] = useState('');
  const [referenceExcerpt, setReferenceExcerpt] = useState('');
  const [note, setNote] = useState('');
  const [confirmed, setConfirmed] = useState(false);
  const [distinctConfirmed, setDistinctConfirmed] = useState(false);
  const [sameProductConfirmed, setSameProductConfirmed] = useState(false);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState('');
  const [stale, setStale] = useState(false);
  const [receipt, setReceipt] = useState<MmvResolutionReceipt | null>(null);
  const key = useRef<string | null>(null);
  const latest = useMemo(() => new LatestMmvRequest(), []);
  const compatible = search?.matches.filter((m) => m.compatible) ?? [];
  const options = compatible.map((m) => ({
    id: m.id,
    displayName: `${identityText(m)} · ${kinds[m.match]}`,
    isActive: true,
    isPublic: true,
  }));
  const exact = search?.status === 'EXACT' || search?.status === 'ALIAS';
  const normalize = (value: string) => value.trim().replace(/\s+/gu, ' ').toLowerCase();
  const productCorrection =
    !!context.product && normalize(context.product.version) !== normalize(draft.version);

  useEffect(() => {
    latest.cancel();
    setSearching(true);
    setSearchError('');
    const timeout = setTimeout(() => {
      if (!draft.brand.trim() || !draft.model.trim() || !draft.version.trim()) {
        setSearching(false);
        setSearch(null);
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
          setSearchError(error);
          setSearch(null);
          setSearching(false);
        },
      );
    }, 250);
    return () => {
      clearTimeout(timeout);
      latest.cancel();
    };
  }, [draft, query, context.findingId, identityKey, latest, searchRevision]);

  function edit(field: keyof MmvResolutionIdentity, value: string) {
    latest.cancel();
    setSelected('');
    setSearch(null);
    setConfirmed(false);
    setSameProductConfirmed(false);
    setDistinctConfirmed(false);
    setDraft((old) => ({ ...old, [field]: value }));
    setSearching(true);
  }

  async function save(action: MmvResolutionCommand['action']) {
    if (action === 'CREATE' && !createOpen) {
      setCreateOpen(true);
      return;
    }
    if (saving || stale || !search || searching || searchError) return;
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
      confirmed,
      distinctConfirmed,
      sameProductConfirmed,
      note,
      evidenceIds,
      reference: referenceUrl.trim()
        ? { url: referenceUrl.trim(), excerpt: referenceExcerpt.trim() }
        : null,
    };
    try {
      const response = await fetch(endpoint, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ findingId: context.findingId, identityKey, command }),
      });
      const body = await response.json();
      if (!response.ok) {
        if (body.code === 'MMV_REVIEW_STALE') onRefresh();
        if (body.code === 'MMV_EXACT_EXISTS') {
          setSelected('');
          setSearching(true);
          setSearchRevision((n) => n + 1);
        }
        if (
          body.code === 'MMV_REVIEW_STALE' ||
          body.code === 'MMV_REVIEW_NOT_ACTIVE' ||
          body.code === 'MMV_PRODUCT_ALREADY_LINKED' ||
          body.code === 'MMV_REVIEW_ALREADY_DECIDED'
        )
          setStale(true);
        if (body.code === 'MMV_REVIEW_NOT_ACTIVE') router.refresh();
        throw new Error(
          body.error || 'Não foi possível salvar. Nenhuma aplicação parcial foi gravada.',
        );
      }
      setReceipt(body);
      router.refresh();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'Erro ao salvar.');
    } finally {
      setSaving(false);
    }
  }

  if (receipt)
    return (
      <div role="status" className="ui-form-section text-sm">
        MMV {receipt.action === 'CREATE' ? 'criado e validado' : 'vinculado'}.
        {receipt.productId
          ? ` Produto ${receipt.productId} preservado e associado.`
          : ' Identidade canônica validada.'}{' '}
        FIPE, MY, Specs e Preços serão reavaliados pelo Planner.
        <p className="mt-2 text-xs">Recibo: {receipt.decisionId}</p>
      </div>
    );

  return (
    <div className="ui-form-section space-y-4" aria-label="Resolver identidade MMV">
      <div className="grid gap-3 md:grid-cols-2 text-sm">
        <div>
          <p className="font-semibold">Identidade atual do produto</p>
          <p>{identityText(context.currentIdentity)}</p>
          {context.product ? (
            <p>
              Produto {context.product.id} · MY{context.product.modelYear}
            </p>
          ) : (
            <p>Proposta sem produto existente associado.</p>
          )}
        </div>
        <div>
          <p className="font-semibold">Identidade proposta pelo agente</p>
          <p>{identityText(context.agentIdentity)}</p>
        </div>
      </div>
      {context.staleFinding ? (
        <p role="status" className="text-sm text-[#A9541B]">
          O produto mudou após o finding. A revisão usa os valores atuais; confira as fontes antes
          de confirmar.
        </p>
      ) : null}
      {createOpen ? (
        <fieldset disabled={saving || stale} className="space-y-3">
          <legend className="font-semibold text-sm">Identidade validada pelo operador</legend>
          <div className="grid gap-3 md:grid-cols-3">
            {(['brand', 'model', 'version'] as const).map((field) => (
              <label key={field} className="text-xs">
                {{ brand: 'Marca', model: 'Modelo', version: 'Versão comercial' }[field]}
                <input
                  className="ui-field mt-1 w-full"
                  value={draft[field]}
                  readOnly={!!context.product && field !== 'version'}
                  maxLength={field === 'brand' ? 120 : 200}
                  onChange={(e) => edit(field, e.target.value)}
                />
              </label>
            ))}
          </div>
          {context.product ? (
            <p className="text-xs text-[#526670]">
              Marca e modelo preservam o escopo do produto atual. Editar o nome da versão não
              comprova equivalência documental.
            </p>
          ) : null}
          <div className="grid gap-3 md:grid-cols-3">
            <label className="text-xs">
              Propulsão
              <select
                className="ui-field mt-1 w-full"
                value={draft.propulsion ?? ''}
                onChange={(e) => edit('propulsion', e.target.value)}
              >
                <option value="">Não informada</option>
                {['ICE', 'MHEV', 'HEV', 'PHEV', 'BEV'].map((v) => (
                  <option key={v}>{v}</option>
                ))}
              </select>
            </label>
            <label className="text-xs">
              Motorização
              <input
                className="ui-field mt-1 w-full"
                value={draft.powertrain ?? ''}
                maxLength={200}
                onChange={(e) => edit('powertrain', e.target.value)}
              />
            </label>
            <label className="text-xs">
              Carroceria
              <input
                className="ui-field mt-1 w-full"
                value={draft.bodyStyle ?? ''}
                maxLength={200}
                onChange={(e) => edit('bodyStyle', e.target.value)}
              />
            </label>
          </div>
        </fieldset>
      ) : null}
      <AdminProductCombobox
        label="Buscar MMV canônico existente"
        value={selected}
        options={options}
        remoteResults
        clearLabel="Limpar MMV"
        disabled={saving || stale}
        emptyMessage={
          searching
            ? 'Consultando catálogo…'
            : searchError
              ? 'Catálogo indisponível.'
              : 'Nenhum MMV compatível encontrado.'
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
      {searching ? (
        <p role="status" className="text-xs">
          Consultando catálogo e duplicidades…
        </p>
      ) : searchError ? (
        <p role="alert" className="text-sm">
          {searchError} A criação está bloqueada até a consulta funcionar.
        </p>
      ) : search ? (
        <p role="status" className="text-sm">
          {kinds[search.status]}
          {exact
            ? '. Não é possível criar outro MMV equivalente. Selecione o existente para vincular.'
            : ''}
        </p>
      ) : (
        <p className="text-xs">Preencha marca, modelo e versão para consultar o catálogo.</p>
      )}
      {search?.matches.some((m) => !m.compatible) ? (
        <div className="space-y-1 rounded-md border border-[#D6DEE3] p-3 text-xs">
          <p className="font-semibold">Compare as diferenças antes de criar</p>
          {search.matches
            .filter((m) => !m.compatible)
            .map((m) => (
              <p key={m.id}>
                {identityText(m)}
                {m.propulsion ? ` · ${m.propulsion}` : ''}
                {m.powertrain ? ` · ${m.powertrain}` : ''} ·{' '}
                {m.match === 'POSSIBLE_DUPLICATE'
                  ? 'Versão comercial diferente; vínculo direto indisponível.'
                  : 'Configuração técnica divergente; revise os dados e as fontes.'}
              </p>
            ))}
          {search.status === 'POSSIBLE_DUPLICATE' ? (
            <label className="flex gap-2 pt-2">
              <input
                type="checkbox"
                checked={distinctConfirmed}
                onChange={(e) => setDistinctConfirmed(e.target.checked)}
              />
              Conferi as fontes e justifico que esta identidade comercial é distinta.
            </label>
          ) : null}
        </div>
      ) : null}
      <fieldset disabled={saving || stale} className="space-y-2 text-xs">
        <legend className="font-semibold">Referências oficiais conferidas pelo operador</legend>
        <p>
          Selecione as fontes que fundamentam a identidade e explique a confirmação. Referência
          disponível não significa versão automaticamente comprovada.
        </p>
        {context.evidence.map((e) => (
          <label key={e.id} className="flex items-start gap-2">
            <input
              type="checkbox"
              checked={evidenceIds.includes(e.id)}
              onChange={(event) =>
                setEvidenceIds((ids) =>
                  event.target.checked ? [...ids, e.id] : ids.filter((id) => id !== e.id),
                )
              }
            />
            <span>
              <a
                href={e.url}
                target="_blank"
                rel="noopener noreferrer"
                className="underline break-all"
              >
                {e.title || e.url}
              </a>
              <span className="block text-[#526670]">{e.excerpt}</span>
            </span>
          </label>
        ))}
        <details>
          <summary className="cursor-pointer">Informar outra referência oficial conferida</summary>
          <label className="block mt-2">
            URL oficial
            <input
              type="url"
              className="ui-field mt-1 w-full"
              value={referenceUrl}
              maxLength={2000}
              onChange={(e) => setReferenceUrl(e.target.value)}
            />
          </label>
          <label className="block mt-2">
            Trecho que fundamenta a identidade
            <textarea
              className="ui-field mt-1 w-full"
              value={referenceExcerpt}
              maxLength={1000}
              onChange={(e) => setReferenceExcerpt(e.target.value)}
            />
          </label>
        </details>
        <label className="block">
          Justificativa da identidade e das correções
          <textarea
            className="ui-field mt-1 w-full"
            value={note}
            minLength={20}
            maxLength={4000}
            onChange={(e) => setNote(e.target.value)}
          />
        </label>
        <label className="flex gap-2">
          <input
            type="checkbox"
            checked={confirmed}
            onChange={(e) => setConfirmed(e.target.checked)}
          />
          Validei a identidade comercial e a configuração nas referências indicadas. A decisão não
          se baseia apenas em semelhança de nomes.
        </label>
      </fieldset>
      {productCorrection ? (
        <label className="flex gap-2 text-xs">
          <input
            type="checkbox"
            checked={sameProductConfirmed}
            onChange={(e) => setSameProductConfirmed(e.target.checked)}
          />
          Conferi que o nome corrigido identifica a mesma versão e configuração do produto atual. A
          correção não troca trim, motor ou bateria nem transfere specs para outra versão.
        </label>
      ) : null}
      {message ? (
        <p role="alert" className="text-sm">
          {message}
        </p>
      ) : null}
      {stale ? (
        <button type="button" className="ui-button ui-button--secondary" onClick={onRefresh}>
          Atualizar contexto e dedupe
        </button>
      ) : null}
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className="ui-button ui-button--primary ui-button--action"
          disabled={
            saving ||
            stale ||
            searching ||
            !selected ||
            !compatible.some((m) => m.id === selected) ||
            !confirmed ||
            (productCorrection && !sameProductConfirmed) ||
            note.trim().length < 20
          }
          onClick={() => void save('LINK')}
        >
          VINCULAR MMV
        </button>
        <button
          type="button"
          className="ui-button ui-button--secondary ui-button--action"
          disabled={
            saving ||
            stale ||
            searching ||
            !search ||
            !!searchError ||
            exact ||
            (createOpen &&
              (!confirmed ||
                (productCorrection && !sameProductConfirmed) ||
                note.trim().length < 20 ||
                (search.status === 'POSSIBLE_DUPLICATE' && !distinctConfirmed)))
          }
          onClick={() => void save('CREATE')}
        >
          CRIAR MMV
        </button>
      </div>
      <p className="text-xs text-[#526670]">
        {saving
          ? 'Salvando decisão e vínculo em operação única…'
          : 'Sem decisão, a revisão permanece aguardando. O ano-modelo não faz parte da chave MMV.'}
      </p>
    </div>
  );
}
