'use client';
import { catalogJsonReplacer } from '@/application/catalog/catalog-json';
import { extractionReviewOptions27 } from '@compra-car/core/spec-extraction-review';
import { replaySpecExtraction27 } from '@compra-car/core/spec-extraction-learning';

import { Fragment, useActionState, useEffect, useRef, useState } from 'react';
import { reviewMmvIdentityAction } from '@/app/admin/agents/identity-actions';
import { reviewConnectorAction } from '@/app/admin/agents/connector-decisions';
import { reviewModelYearAction } from '@/app/admin/agents/model-year-decisions';
import { reviewSpecFindingAction } from '@/app/admin/agents/spec-decisions';
import { reviewFipeCandidateAction } from '@/app/admin/agents/fipe-decisions';
import { reviewGenerationDecisionAction } from '@/app/admin/agents/generation-decisions';
import {
  decideOperatorSpec,
  linkOperatorExistingMmv,
} from '@/app/admin/agents/operator-binding-actions';
import { SpecValueReviewControls } from './spec-value-review-controls';
import { allowsOperatorSpecLearning } from '@/application/admin/spec-operator-learning';
import { formatReviewVehicle } from '@/application/admin/format-review-vehicle';
import { PriceReviewControls, SourceValidityReviewDetail } from './reconciliation-review-details';
import type { PriceReviewContext } from '@compra-car/core/agent-platform';
import { formatPriceReviewAmount } from '@/application/admin/reconciliation-review-projection';
import { useRouter, useSearchParams } from 'next/navigation';
import type { ReviewStatus } from '@compra-car/core/agent-platform';
import type {
  ReviewInboxRow,
  ReviewSort,
  ReviewDirection,
} from '@/application/admin/agent-review-inbox';

type FindingDetail = {
  priceReview?: PriceReviewContext | null;
  findingId: string;
  title: string;
  canonicalOptions?: readonly {
    id: number;
    code: string;
    label: string;
    group: string;
    type: string;
  }[];
  specReviewHints?: readonly {
    code: string;
    label: string;
    score: number;
    reasons: readonly string[];
  }[];
  semanticSuggestions?: { version: string; action: string; codes: string[] } | null;
  aliasTeachingAvailable?: boolean;
  existingMmvOptions?: readonly { id: string; label: string }[];
  summary: string | null;
  sourceAgent: string;
  sourceRunMode?: string | null;
  verifiedConfiguratorAliasSpecId?: number | null;
  subject: Record<string, unknown>;
  proposal: Record<string, unknown> | null;
  reasonCode: string | null;
  evidenceAssessment: unknown;
  technicalPayload: Record<string, unknown>;
  evidence: readonly {
    title: string | null;
    excerpt: string | null;
    sourceType: string;
    url: string | null;
    capturedAt: string | null;
  }[];
  history: readonly { decision: string; note: string | null; at: string }[];
};

const statusLabels: Record<ReviewStatus, string> = {
  WAITING: 'Aguardando',
  APPROVED: 'Aprovado',
  REJECTED: 'Rejeitado',
  POSTPONED: 'Adiado',
};
const date = (raw: string | null) =>
  raw && Number.isFinite(Date.parse(raw))
    ? new Intl.DateTimeFormat('pt-BR', {
        dateStyle: 'short',
        timeStyle: 'short',
        timeZone: 'America/Sao_Paulo',
      }).format(new Date(raw))
    : '—';
const percent = (v: number | null) =>
  v === null
    ? '—'
    : new Intl.NumberFormat('pt-BR', {
        style: 'percent',
        maximumFractionDigits: 0,
      }).format(v);
const labelClasses: Record<ReviewStatus, string> = {
  WAITING: 'bg-[#FFF1E7] text-[#B85C1B]',
  APPROVED: 'bg-[#E8F6EF] text-[#246946]',
  REJECTED: 'bg-[#FDEDEE] text-[#A33737]',
  POSTPONED: 'bg-[#F3F4F5] text-[#526670]',
};
function Status({ status }: { readonly status: ReviewStatus }) {
  return (
    <span
      className={`inline-flex whitespace-nowrap rounded-md px-2 py-1 text-[11px] font-semibold ${labelClasses[status]}`}
    >
      {statusLabels[status]}
    </span>
  );
}
/** UI-only proposal. All values remain subject to server-side unit/source checks. */
function compactSpecDraft(raw: string, unit: string | null): string {
  const value = raw.trim();
  if (/^-?\d+(?:,\d+)?$/u.test(value)) return value.replace(',', '.');
  // In manufacturer Brazilian tables, 1.885 mm and 1.419 L are thousands,
  // not decimals. Never infer this pattern for kWh, Nm or seconds.
  if (
    ['mm', 'l', 'kg', 'km'].includes((unit ?? '').toLowerCase()) &&
    /^-?\d{1,3}(?:\.\d{3})+$/u.test(value)
  )
    return value.replace(/\./gu, '');
  if (/^-?\d+\.\d+$/u.test(value)) return value;
  return '';
}
function compactSpecMethod(excerpt: string, label: string): string {
  const text = (excerpt + ' ' + label).toUpperCase();
  if (text.includes('WLTP')) return 'WLTP';
  if (text.includes('INMETRO')) return 'INMETRO';
  if (text.includes('EPA')) return 'EPA';
  return 'OEM_CATALOG';
}
function compactSpecPresence(raw: string): string {
  const normalized = raw.trim().normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
  if (['n', 'nao', 'ausente', 'nao disponivel', 'not available', 'false', '0'].includes(normalized))
    return 'false';
  if (['', 'unknown', 'opt', 'opcional', 'a confirmar'].includes(normalized)) return '';
  return 'true';
}

type ChoiceOption = { id: number | string; code: string; label: string; group: string };
function CanonicalSpecCombobox({
  options,
  value,
  onChange,
  disabled,
  id,
  suggestedCodes = [],
  compact = false,
}: {
  options: readonly ChoiceOption[];
  compact?: boolean;
  suggestedCodes?: readonly string[];
  value: string;
  onChange: (next: string) => void;
  disabled: boolean;
  id: string;
}) {
  const root = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const [query, setQuery] = useState('');
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(0);
  const [showAll, setShowAll] = useState(false);
  const normalize = (raw: string) =>
    raw.normalize('NFD').replace(/\p{M}/gu, '').toLocaleLowerCase('pt-BR').trim();
  const selected = options.find((option) => String(option.id) === value);
  const words = normalize(query).split(/\s+/u).filter(Boolean);
  const ranked = [...options].sort((a, b) => {
    const ai = suggestedCodes.indexOf(a.code),
      bi = suggestedCodes.indexOf(b.code);
    if (ai >= 0 && bi < 0) return -1;
    if (ai < 0 && bi >= 0) return 1;
    if (ai >= 0 && bi >= 0) return ai - bi;
    return a.code.localeCompare(b.code);
  });
  // Start with only the relevant review hints; searching always searches the
  // entire compatible catalog. Showing all is an explicit operator choice.
  const scoped = words.length
    ? ranked.filter((option) => {
        const haystack = normalize([option.code, option.label, option.group].join(' '));
        return words.every((word) => haystack.includes(word));
      })
    : showAll || compact
      ? ranked
      : ranked.filter((option) => suggestedCodes.includes(option.code));
  const matches = scoped.slice(0, 50);
  useEffect(() => {
    const outside = (event: PointerEvent) => {
      if (root.current && !root.current.contains(event.target as Node)) setOpen(false);
    };
    document.addEventListener('pointerdown', outside);
    return () => document.removeEventListener('pointerdown', outside);
  }, []);
  const choose = (option: ChoiceOption) => {
    onChange(String(option.id));
    setQuery('');
    setOpen(false);
    setActive(0);
    setShowAll(false);
  };
  const listId = id + '-options';
  return (
    <div ref={root} className="relative w-full">
      {!compact ? <input type="hidden" name="targetSpecId" value={value} /> : null}
      <div className="relative">
        <input
          ref={input}
          id={id}
          type="search"
          role="combobox"
          aria-autocomplete="list"
          aria-haspopup="listbox"
          aria-expanded={open}
          aria-controls={listId}
          aria-activedescendant={open && matches.length ? listId + '-' + active : undefined}
          autoComplete="off"
          disabled={disabled}
          value={
            open
              ? query
              : selected
                ? compact
                  ? selected.label
                  : selected.code + ' · ' + selected.label
                : query
          }
          placeholder={
            compact ? 'Escolher tipo de aprendizado' : 'Buscar spec por código ou descrição...'
          }
          className="w-full rounded-md border border-[#BCCAD0] bg-white py-2 pl-3 pr-9 text-xs outline-none focus:border-[#EF7732] focus:ring-1 focus:ring-[#EF7732]"
          onFocus={() => {
            setQuery('');
            setOpen(true);
            setActive(0);
            setShowAll(false);
          }}
          onChange={(event) => {
            setQuery(event.target.value);
            if (!compact) onChange('');
            setOpen(true);
            setActive(0);
            setShowAll(false);
          }}
          onKeyDown={(event) => {
            if (event.key === 'Escape') {
              setOpen(false);
              event.stopPropagation();
              return;
            }
            if (event.key === 'ArrowDown') {
              event.preventDefault();
              setOpen(true);
              setActive((i) => Math.min(matches.length - 1, Math.max(0, i + 1)));
              return;
            }
            if (event.key === 'ArrowUp') {
              event.preventDefault();
              setActive((i) => Math.max(0, i - 1));
              return;
            }
            if (event.key === 'Enter' && open) {
              event.preventDefault();
              if (matches[active]) choose(matches[active]);
            }
          }}
        />
        <button
          type="button"
          tabIndex={-1}
          aria-label={compact ? 'Mostrar tipos de aprendizado' : 'Mostrar especificações'}
          disabled={disabled}
          onClick={() => {
            setOpen((prev) => !prev);
            input.current?.focus();
          }}
          className="absolute right-2 top-1/2 -translate-y-1/2 px-1 text-[#526670]"
        >
          <svg
            aria-hidden="true"
            viewBox="0 0 24 24"
            width="16"
            height="16"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
            className="transition-transform duration-150"
            style={{ transform: open ? 'rotate(180deg)' : undefined }}
          >
            <path d="m6 9 6 6 6-6" />
          </svg>
        </button>
      </div>
      {open && !disabled ? (
        <div
          id={listId}
          role="listbox"
          aria-label={compact ? 'Tipos de aprendizado' : 'Especificações canônicas compatíveis'}
          className="absolute left-0 right-0 z-40 mt-1 max-h-60 overflow-y-auto rounded-md border border-[#BCCAD0] bg-white p-1 shadow-lg"
        >
          {matches.length ? (
            matches.map((option, i) => (
              <button
                type="button"
                key={option.id}
                role="option"
                id={listId + '-' + i}
                aria-selected={String(option.id) === value}
                onMouseEnter={() => setActive(i)}
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => choose(option)}
                className={
                  'block w-full rounded px-3 py-2 text-left text-xs ' +
                  (i === active ? 'bg-[#EDF4F6] text-[#293D47]' : 'hover:bg-[#EDF4F6]')
                }
              >
                {compact ? (
                  option.label
                ) : (
                  <>
                    <span className="font-semibold">{option.code}</span> · {option.label}
                  </>
                )}
                {suggestedCodes.includes(option.code) ? (
                  <span className="ml-1 text-[10px] text-[#A9541B]">· Sugestão para revisão</span>
                ) : null}
                {option.group ? (
                  <span className="ml-1 text-[#526670]">— {option.group}</span>
                ) : null}
              </button>
            ))
          ) : (
            <p className="px-3 py-2 text-xs text-[#526670]">
              {words.length ? 'Nenhum spec encontrado.' : 'Nenhuma sugestão segura para este item.'}
            </p>
          )}
          {!compact && !words.length && !showAll ? (
            <button
              type="button"
              onMouseDown={(event) => event.preventDefault()}
              onClick={() => {
                setShowAll(true);
                setActive(0);
              }}
              className="mt-1 w-full border-t border-[#EAF1F4] px-3 py-2 text-left text-xs font-medium text-[#A9541B] hover:bg-[#EDF4F6]"
            >
              {suggestedCodes.length
                ? 'Pesquisar também nos demais specs'
                : 'Ver catálogo completo'}
            </button>
          ) : null}
          {words.length && matches.length === 50 ? (
            <p className="px-3 py-2 text-[11px] text-[#526670]">
              Refine sua busca para ver mais resultados.
            </p>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}

function DetailContent({
  detail,
  row,
}: {
  readonly detail: FindingDetail;
  readonly row: ReviewInboxRow;
}) {
  const router = useRouter();
  const searchParams = useSearchParams();
  const returnTo = '/admin/agents' + (searchParams.toString() ? '?' + searchParams.toString() : '');
  const [reviewState, reviewAction, reviewPending] = useActionState(reviewMmvIdentityAction, {
    status: 'idle' as const,
    message: '',
  });
  const [connectorState, connectorAction, connectorPending] = useActionState(
    reviewConnectorAction,
    { status: 'idle' as const, message: '' },
  );
  const [yearState, yearAction, yearPending] = useActionState(reviewModelYearAction, {
    status: 'idle' as const,
    message: '',
  });
  const [generationState, generationAction, generationPending] = useActionState(
    reviewGenerationDecisionAction,
    { status: 'idle' as const, message: '' },
  );
  const [specState, specAction, specPending] = useActionState(reviewSpecFindingAction, {
    status: 'idle' as const,
    message: '',
  });
  const [specTargetId, setSpecTargetId] = useState(() => {
    const suggested =
      detail.sourceRunMode === 'OPERATOR_DOCUMENT_CONFIGURATOR_REVIEW'
        ? Array.isArray(detail.proposal?.candidateCodes)
          ? detail.proposal.candidateCodes
          : []
        : (detail.semanticSuggestions?.codes ?? detail.proposal?.candidateCodes ?? []);
    if (!Array.isArray(suggested)) return '';
    if (suggested.length !== 1) return '';
    const target = detail.canonicalOptions?.find((x) => x.code === suggested[0]);
    return target ? String(target.id) : '';
  });
  const [specNumericDraft, setSpecNumericDraft] = useState(() =>
    compactSpecDraft(
      typeof detail.proposal?.rawValue === 'string' ? detail.proposal.rawValue : '',
      typeof detail.proposal?.inputUnit === 'string' ? detail.proposal.inputUnit : null,
    ),
  );
  const [specPresentDraft, setSpecPresentDraft] = useState(() =>
    compactSpecPresence(
      typeof detail.proposal?.rawValue === 'string' ? detail.proposal.rawValue : '',
    ),
  );
  const [specMethodDraft, setSpecMethodDraft] = useState(() =>
    compactSpecMethod(
      typeof detail.technicalPayload.sourceExcerpt === 'string'
        ? detail.technicalPayload.sourceExcerpt
        : '',
      typeof detail.proposal?.sourceLabel === 'string' ? detail.proposal.sourceLabel : '',
    ),
  );
  const [specCorrectionsOpen, setSpecCorrectionsOpen] = useState(false);
  const [learningKind, setLearningKind] = useState('ALIAS');
  const [extractionCode, setExtractionCode] = useState('');
  const [valueBindingState, valueBindingAction, valueBindingPending] = useActionState(
    decideOperatorSpec,
    { status: 'idle' as const, message: '' },
  );
  const [mmvLinkState, mmvLinkAction, mmvLinkPending] = useActionState(linkOperatorExistingMmv, {
    status: 'idle' as const,
    message: '',
  });
  const [mmvSearch, setMmvSearch] = useState('');
  const [chosenMmvId, setChosenMmvId] = useState('');

  useEffect(() => {
    if (
      reviewState.status === 'success' ||
      connectorState.status === 'success' ||
      yearState.status === 'success' ||
      generationState.status === 'success' ||
      specState.status === 'success' ||
      valueBindingState.status === 'success' ||
      mmvLinkState.status === 'success'
    )
      router.refresh();
  }, [
    reviewState.status,
    connectorState.status,
    yearState.status,
    generationState.status,
    specState.status,
    valueBindingState.status,
    mmvLinkState.status,
    router,
  ]);
  const subject = detail.subject ?? {};
  const get = (key: string) => {
    const val = subject[key];
    return typeof val === 'string' || typeof val === 'number' ? String(val) : null;
  };
  const observed = formatReviewVehicle(
    get('brand') || row.brand,
    get('model') || row.model,
    row.version || get('officialVersionLabel'),
    get('modelYear'),
  );
  const proposal =
    detail.proposal && Array.isArray(detail.proposal.identities)
      ? (detail.proposal.identities as Record<string, unknown>[])
      : [];
  const selected = row.selectedIdentity;
  const technical = selected
    ? [
        ['Motorização', selected.powertrainLabel],
        ['Propulsão', selected.propulsion],
        ['Carroceria', selected.bodyStyle],
      ].filter(([, v]) => v !== null && v !== undefined && String(v).trim())
    : [];
  const versionLabels = proposal
    .map((v) => String(v.officialVersionLabel ?? '').trim())
    .filter(Boolean);
  const data = detail.evidenceAssessment as Record<string, unknown> | null;
  const readiness =
    data && typeof data === 'object' && typeof data.readiness === 'string' ? data.readiness : null;
  const generation = detail.technicalPayload.generationAssessment;
  const generationData =
    generation && typeof generation === 'object' && !Array.isArray(generation)
      ? (generation as Record<string, unknown>)
      : null;
  const signals = Array.isArray(generationData?.signals)
    ? generationData.signals.filter(
        (x): x is Record<string, unknown> =>
          x !== null && typeof x === 'object' && !Array.isArray(x),
      )
    : [];
  const generationLabels: Record<string, string> = {
    design: 'Design',
    powertrain: 'Motorização',
    dimensions: 'Dimensões',
  };
  const generationWeights: Record<string, string> = {
    design: '35%',
    powertrain: '35%',
    dimensions: '30%',
  };
  const currentGenerationMY = get('currentModelYear');
  const previousGenerationMY = get('previousModelYear');
  const isQaGenerationFixture = detail.technicalPayload.qaFixture === true;
  const isSpecCase = row.caseKind === 'SPEC_NEW' || row.caseKind === 'SPEC_AMBIGUOUS';
  const isPriceCase = row.caseKind === 'PRICE_NEW' || row.caseKind === 'PRICE_CHANGE';
  const priceReview = detail.priceReview ?? row.priceReview;
  const isSpecValueReview = row.findingType === 'SPEC_VALUE_REVIEW';
  const specName =
    typeof detail.proposal?.sourceLabel === 'string'
      ? detail.proposal.sourceLabel
      : (detail.title.split(' · ').slice(-1)[0] ?? detail.title);
  const specValue =
    typeof detail.proposal?.observedValue === 'string' ? detail.proposal.observedValue : null;
  const specUnit =
    typeof detail.proposal?.observedUnit === 'string' ? detail.proposal.observedUnit : null;
  const specRawLabel =
    typeof detail.proposal?.rawLabel === 'string' ? detail.proposal.rawLabel : null;
  const specKind = typeof detail.proposal?.kind === 'string' ? detail.proposal.kind : null;
  const specPage = typeof detail.proposal?.page === 'number' ? detail.proposal.page : null;
  const specVersions = Array.isArray(detail.proposal?.versionColumns)
    ? detail.proposal.versionColumns.filter((x): x is string => typeof x === 'string')
    : [];
  const specCandidates = Array.isArray(detail.proposal?.candidateCodes)
    ? detail.proposal.candidateCodes.filter((x): x is string => typeof x === 'string')
    : [];
  const applicableCatalog = detail.canonicalOptions ?? [];
  const specIsScale = specKind === 'scale';
  const scopeOnly = detail.technicalPayload.noProductAssignment === true;
  const findingValue =
    typeof detail.proposal?.rawValue === 'string' ? detail.proposal.rawValue.trim() : '';
  const safeDefaultNumeric = /^-?\d+(?:[.,]\d+)?$/u.test(findingValue)
    ? findingValue.replace(',', '.')
    : '';
  const selectedSpec = applicableCatalog.find((x) => String(x.id) === specTargetId);
  const userDocumentSpec =
    isSpecCase && detail.technicalPayload.sourceAuthority === 'OPERATOR_UPLOADED_UNVERIFIED';
  const configuratorSpec =
    isSpecCase &&
    detail.sourceRunMode === 'OPERATOR_DOCUMENT_CONFIGURATOR_REVIEW' &&
    detail.technicalPayload.availability === 'STD';
  const operatorSpec = userDocumentSpec || configuratorSpec;
  const extractionMethod = configuratorSpec ? 'HTML_CAPTURE' : 'PDF_VERIFIED_TEXT';
  const extractionStructure = configuratorSpec
    ? 'configurator-full-capture-v1'
    : 'operator-verified-pdf';
  const extractionExcerpt = String(detail.technicalPayload.sourceExcerpt ?? '');
  const extractionOptions =
    detail.technicalPayload.extractionLearningAvailable === true &&
    (configuratorSpec || detail.technicalPayload.extractionVerified === true)
      ? extractionReviewOptions27(extractionMethod, extractionExcerpt)
      : [];
  const extractionOption =
    extractionOptions.find((o) => o.target.code === extractionCode) ?? extractionOptions[0];
  const extractionTarget = applicableCatalog.find((o) => o.code === extractionOption?.target.code);
  const extractionSource = {
    sha256: '0'.repeat(64),
    url: 'https://preview.invalid',
    locator: configuratorSpec ? 'Equipamentos de série' : String(detail.proposal?.sourcePage ?? ''),
  };
  const extractionPreview = extractionOption
    ? replaySpecExtraction27(
        [
          {
            ...extractionOption,
            decisionId: 'preview',
            evidence: extractionSource,
            method: extractionMethod,
            structure: extractionStructure,
          },
        ],
        {
          method: extractionMethod,
          structure: extractionStructure,
          identityVerified: true,
          availability: configuratorSpec ? 'STANDARD' : 'TECHNICAL_DATA',
          evidence: extractionSource,
          label: extractionOption.anchor,
          literal: extractionOption.literal,
        },
      )[0]
    : null;
  const learningExtraction =
    learningKind === 'EXTRACTION' && !!extractionPreview && !!extractionTarget;
  // Measurement cycles matter for range/consumption, not dimensional measurements.
  const methodRelevant =
    !!selectedSpec &&
    (/^OW_000[2-8]$/u.test(selectedSpec.code) ||
      /(?:autonomia|consumo|range|wltp|inmetro)/iu.test(specName));

  const autonomyConflict =
    isSpecCase &&
    /autonomia.*eletrica.*combinada/iu.test(
      specName.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase(),
    );
  const canLearnOperatorAlias = allowsOperatorSpecLearning({
    source: configuratorSpec ? 'configurator' : 'document',
    kind: specKind,
    ambiguous: autonomyConflict,
    selectedSpecId: selectedSpec?.id,
    verifiedConfiguratorAliasSpecId: detail.verifiedConfiguratorAliasSpecId ?? null,
  });
  return (
    <div className="rounded-b-lg border border-t-0 border-[#D6DEE3] bg-[#F6F7F8] p-3 sm:p-4">
      <div className="grid gap-3 xl:grid-cols-[1fr_1fr_1.1fr]">
        <section className="rounded-md bg-white p-3">
          <h3 className="mb-2 text-xs font-semibold uppercase tracking-wide text-[#526670]">
            {isSpecCase ? '1. Dado encontrado' : 'Observado'}
          </h3>
          <p className="text-[13px] font-semibold">{observed || detail.title}</p>
          {isPriceCase ? (
            <p className="mt-3 text-lg font-bold text-[#293D47]">
              {formatPriceReviewAmount(
                priceReview
                  ? { ...priceReview, amount: priceReview.observedAmount ?? priceReview.amount }
                  : null,
              ) ?? 'Valor não comprovado'}
            </p>
          ) : null}
          {isSpecCase ? (
            <div className="mt-2 space-y-2 rounded-md border border-[#F2C0A0] bg-[#FFF3EA] p-3 text-sm">
              {!userDocumentSpec ? (
                <p className="text-[11px] font-semibold uppercase tracking-wide text-[#A9541B]">
                  Especificação identificada na fonte
                </p>
              ) : null}
              <p className="break-words text-base font-bold leading-6 text-[#293D47]">{specName}</p>
              {specValue !== null ? (
                <p className="text-sm font-semibold text-[#293D47]">
                  Valor observado: {specValue}
                  {specUnit ? ' ' + specUnit : ''}
                </p>
              ) : null}
              {specRawLabel && specRawLabel !== specName ? (
                <p className="text-xs text-[#526670]">Texto original: {specRawLabel}</p>
              ) : null}
              {!userDocumentSpec ? (
                <p className="text-xs text-[#526670]">
                  Tipo: {specKind ?? 'não informado'}
                  {specPage ? ' · Página ' + specPage : ''}
                </p>
              ) : null}
              {specVersions.length ? (
                <p className="text-xs text-[#526670]">
                  Colunas da ficha: {specVersions.join(' · ')}
                </p>
              ) : null}
              {scopeOnly ? (
                <p className="text-xs font-medium text-[#A9541B]">
                  Descoberta de vocabulário: ainda não vinculada a uma versão ou MY.
                </p>
              ) : null}
            </div>
          ) : null}
          {!userDocumentSpec && row.version ? (
            <p className="mt-1 text-xs font-medium text-[#526670]">
              Versão selecionada: {row.version}
            </p>
          ) : null}
          {row.caseKind === 'MMV_GENERATION' && previousGenerationMY && currentGenerationMY ? (
            <p className="mt-1 text-xs font-medium text-[#526670]">
              Comparação: MY {previousGenerationMY} → MY {currentGenerationMY}
            </p>
          ) : null}
          {isQaGenerationFixture ? (
            <p className="mt-2 text-xs font-semibold text-[#A9541B]">
              QA: teste de aprovação, não é confirmação técnica do veículo.
            </p>
          ) : null}
          {technical.length ? (
            <p className="mt-1 text-xs text-[#526670]">
              {technical.map(([k, v]) => k + ': ' + String(v)).join(' · ')}
            </p>
          ) : null}
          {!selected && versionLabels.length ? (
            <p className="mt-1 text-xs font-medium text-[#526670]">
              Versões observadas: {versionLabels.join(' · ')}
            </p>
          ) : null}
          {!userDocumentSpec && detail.summary ? (
            <details className="mt-2 text-xs leading-5 text-[#526670]">
              <summary className="cursor-pointer line-clamp-2">{detail.summary}</summary>
              <p className="mt-2 whitespace-pre-wrap">{detail.summary}</p>
            </details>
          ) : null}
          {!userDocumentSpec && detail.reasonCode ? (
            <p className="mt-2 text-xs text-[#526670]">
              Motivo: <strong>{detail.reasonCode}</strong>
            </p>
          ) : null}
        </section>
        <section className="rounded-md bg-white p-3">
          <h3 className="mb-2 text-xs font-semibold uppercase tracking-wide text-[#526670]">
            {isSpecCase ? '2. Escolher destino' : 'Proposta e decisão'}
          </h3>
          {!userDocumentSpec ? (
            <p className="text-[13px] font-semibold">{row.recommendation}</p>
          ) : null}
          {isPriceCase && priceReview ? (
            <PriceReviewControls
              context={priceReview}
              findingId={detail.findingId}
              fingerprint={row.snapshotFingerprint}
              open={row.status === 'WAITING' || row.status === 'POSTPONED'}
            />
          ) : null}
          {row.possibleAppearanceVariant ? (
            <p className="mt-2 text-xs leading-5 text-[#526670]">
              Possível variação de cor/acabamento: MERGE vincula a versão-base, sem apagar
              informações comerciais ou preços próprios. A escolha exigirá confirmação do destino.
            </p>
          ) : null}
          {!userDocumentSpec ? (
            <p className="mt-1 text-xs text-[#526670]">
              Confiança {percent(row.confidence)}
              {readiness ? ` · Evidência: ${readiness}` : ''}
            </p>
          ) : null}
          {isSpecValueReview ? (
            <SpecValueReviewControls
              findingId={detail.findingId}
              fingerprint={row.snapshotFingerprint}
              revision={row.caseVersion}
              proposal={detail.proposal}
              payload={detail.technicalPayload}
              status={row.status}
            />
          ) : null}
          {isSpecCase && !isSpecValueReview && !operatorSpec ? (
            <form
              action={specAction}
              onClick={(event) => event.stopPropagation()}
              className="mt-3 space-y-3"
            >
              <input type="hidden" name="findingId" value={detail.findingId} />
              <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
              <div className="space-y-1">
                <label
                  htmlFor={'spec-canonical-' + detail.findingId}
                  className="block text-xs font-semibold"
                >
                  Especificação canônica existente
                </label>
                <CanonicalSpecCombobox
                  id={'spec-canonical-' + detail.findingId}
                  options={applicableCatalog}
                  suggestedCodes={[
                    ...new Set([
                      ...(detail.semanticSuggestions?.codes ?? []),
                      ...(detail.specReviewHints ?? []).map((h) => h.code),
                    ]),
                  ]}
                  value={specTargetId}
                  onChange={setSpecTargetId}
                  disabled={specPending || specIsScale}
                />
                {detail.semanticSuggestions ? (
                  <p className="text-xs text-[#526670]">
                    {detail.semanticSuggestions.codes.length
                      ? 'Correspondências candidatas: ' +
                        detail.semanticSuggestions.codes.join(' · ')
                      : 'Nenhuma correspondência segura. Confira o catálogo.'}{' '}
                    A escolha precisa ser conferida; nada é vinculado automaticamente.
                  </p>
                ) : null}
                {autonomyConflict ? (
                  <p
                    role="alert"
                    className="rounded-md border border-amber-300 bg-amber-50 p-2 text-xs text-amber-900"
                  >
                    Atenção: “autonomia elétrica combinada” pode designar autonomia TOTAL no REEV,
                    com extensor a combustão. Não crie um alias geral entre autonomia elétrica e
                    total. Confira ciclo WLTP/Inmetro e versão.
                  </p>
                ) : null}
                {!detail.semanticSuggestions && specCandidates.length ? (
                  <p className="text-xs text-[#526670]">Sugestões: {specCandidates.join(' · ')}</p>
                ) : null}
                {specIsScale ? (
                  <p className="text-xs text-[#A9541B]">
                    Specs de escala exigem vínculo com família de opções; canonicalização
                    desabilitada nesta etapa.
                  </p>
                ) : null}
              </div>
              <div className="flex flex-wrap gap-2">
                <button
                  type="submit"
                  name="decision"
                  value="CANONICALIZE"
                  disabled={
                    specPending || !specTargetId || specIsScale || !detail.aliasTeachingAvailable
                  }
                  className="ui-button ui-button--primary ui-button--action"
                >
                  Ensinar equivalência
                </button>
                <button
                  type="button"
                  disabled
                  title="Criação de specs na próxima etapa de manutenção do catálogo"
                  className="ui-button ui-button--secondary ui-button--action opacity-50 cursor-not-allowed"
                >
                  Criar (em breve)
                </button>
                <button
                  type="submit"
                  name="decision"
                  value="REJECT"
                  disabled={specPending}
                  className="ui-button ui-button--destructive ui-button--action"
                >
                  Rejeitar
                </button>
              </div>
              {specPending ? (
                <p
                  role="status"
                  className="flex items-center gap-2 text-xs font-medium text-[#A9541B]"
                >
                  <span
                    className="inline-block size-3 animate-spin rounded-full border-2 border-[#EF7732] border-t-transparent"
                    aria-hidden="true"
                  />
                  Registrando a decisão do spec...
                </p>
              ) : null}
              {specState.message ? (
                <p role={specState.status === 'error' ? 'alert' : 'status'} className="text-xs">
                  {specState.message}
                </p>
              ) : null}
              {!detail.aliasTeachingAvailable ? (
                <p className="text-xs text-[#526670]">
                  Vinculação individual de valor e ensino de semântica deste documento ainda
                  dependem de um contrato seguro de gravação no QA. Nenhuma decisão fica ativa até
                  essa integração.
                </p>
              ) : (
                <p className="text-xs text-[#526670]">
                  Ensinar equivalência cria um alias reutilizável, mas não salva o valor no veículo.
                </p>
              )}
            </form>
          ) : null}
          {operatorSpec ? (
            <div className="mt-3 space-y-2">
              <CanonicalSpecCombobox
                id={'operator-spec-' + detail.findingId}
                options={
                  configuratorSpec
                    ? applicableCatalog.filter((option) => specCandidates.includes(option.code))
                    : applicableCatalog
                }
                suggestedCodes={
                  configuratorSpec
                    ? specCandidates
                    : [
                        ...new Set([
                          ...(detail.semanticSuggestions?.codes ?? []),
                          ...specCandidates,
                          ...(detail.specReviewHints ?? []).map((h) => h.code),
                        ]),
                      ]
                }
                value={specTargetId}
                onChange={setSpecTargetId}
                disabled={valueBindingPending}
              />
              <div className="flex items-center justify-between gap-2 text-xs">
                <span className="text-[#526670]">
                  Valor extraído:{' '}
                  <strong className="text-[#293D47]">
                    {findingValue || 'Não identificado'}
                    {typeof detail.proposal?.inputUnit === 'string'
                      ? ' ' + detail.proposal.inputUnit
                      : ''}
                  </strong>
                </span>
                {detail.semanticSuggestions?.codes.length === 1 ? (
                  <span className="text-[#526670]">Spec sugerido</span>
                ) : null}
              </div>
              {autonomyConflict ? (
                <p
                  role="alert"
                  className="rounded-md border border-[#E9BD73] bg-[#FFF7E8] p-2 text-xs font-medium text-[#704414]"
                >
                  Autonomia total WLTP do REEV, não autonomia elétrica. Use Vincular; aprendizado
                  global bloqueado.
                </p>
              ) : null}
              <form
                action={valueBindingAction}
                className="space-y-2"
                onClick={(event) => event.stopPropagation()}
              >
                <input type="hidden" name="findingId" value={detail.findingId} />
                <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
                {extractionOptions.length ? (
                  <fieldset className="space-y-2 rounded border p-2 text-xs">
                    <legend>Tipo de aprendizado</legend>
                    <label className="sr-only" htmlFor={'learning-kind-' + detail.findingId}>
                      Tipo de aprendizado
                    </label>
                    <CanonicalSpecCombobox
                      compact
                      id={'learning-kind-' + detail.findingId}
                      value={learningKind}
                      onChange={setLearningKind}
                      disabled={valueBindingPending}
                      options={[
                        { id: 'ALIAS', code: '1', label: 'Alias', group: '' },
                        { id: 'EXTRACTION', code: '2', label: 'Regra de extração', group: '' },
                      ]}
                    />
                    {learningKind === 'EXTRACTION' ? (
                      <>
                        <label className="block">
                          Destino
                          <select
                            className="ml-2"
                            value={extractionOption?.target.code ?? ''}
                            onChange={(e) => setExtractionCode(e.target.value)}
                          >
                            {extractionOptions.map((o) => (
                              <option key={o.target.code} value={o.target.code}>
                                {o.target.code}
                              </option>
                            ))}
                          </select>
                        </label>
                        <dl className="space-y-2">
                          <div>
                            <dt className="font-semibold">Spec de destino</dt>
                            <dd>
                              {extractionOption?.target.code} · {extractionTarget?.label}
                            </dd>
                          </div>
                          <div>
                            <dt className="font-semibold">Âncora</dt>
                            <dd>{extractionOption?.anchor}</dd>
                          </div>
                          <div>
                            <dt className="font-semibold">Método de extração</dt>
                            <dd>
                              {configuratorSpec
                                ? 'Captura do configurador'
                                : 'Trecho conferido do PDF'}{' '}
                              · {extractionOption?.transform}
                            </dd>
                          </div>
                          <div>
                            <dt className="font-semibold">
                              Trecho original ·{' '}
                              {configuratorSpec
                                ? extractionSource.locator
                                : 'página ' + extractionSource.locator}
                            </dt>
                            <dd className="whitespace-pre-wrap">{extractionExcerpt}</dd>
                          </div>
                          <div>
                            <dt className="font-semibold">Valor extraído</dt>
                            <dd>
                              {extractionPreview?.rawValue} {extractionPreview?.unit}
                            </dd>
                          </div>
                        </dl>
                      </>
                    ) : null}
                  </fieldset>
                ) : null}
                <input type="hidden" name="learningKind" value={learningKind} />
                <input
                  type="hidden"
                  name="extractionCode"
                  value={extractionOption?.target.code ?? ''}
                />
                <input
                  type="hidden"
                  name="extractionLiteral"
                  value={extractionOption?.literal ?? ''}
                />
                <input
                  type="hidden"
                  name="extractionTargetSpecId"
                  value={String(extractionTarget?.id ?? '')}
                />
                <input type="hidden" name="targetSpecId" value={specTargetId} />
                <input type="hidden" name="valueKind" value={selectedSpec?.type ?? ''} />
                <input
                  type="hidden"
                  name="numericValue"
                  value={configuratorSpec ? safeDefaultNumeric : specNumericDraft}
                />
                <input
                  type="hidden"
                  name="isPresent"
                  value={configuratorSpec ? 'true' : specPresentDraft}
                />
                <input
                  type="hidden"
                  name="measurementMethod"
                  value={configuratorSpec ? 'OEM_CATALOG' : specMethodDraft}
                />
                <div className="flex flex-wrap items-center gap-1.5 pt-1">
                  <button
                    type="submit"
                    name="action"
                    value="LINK"
                    disabled={
                      valueBindingPending ||
                      !selectedSpec ||
                      (specIsScale && !configuratorSpec) ||
                      (configuratorSpec && !specCandidates.includes(selectedSpec.code)) ||
                      (selectedSpec.type === 'numeric' &&
                        !(configuratorSpec ? safeDefaultNumeric : specNumericDraft)) ||
                      (selectedSpec.type === 'binary' && !configuratorSpec && !specPresentDraft)
                    }
                    className="ui-button ui-button--primary ui-button--action"
                  >
                    Vincular
                  </button>
                  <button
                    type="submit"
                    name="action"
                    value="LEARN"
                    formNoValidate
                    disabled={
                      valueBindingPending ||
                      !(learningKind === 'EXTRACTION' ? learningExtraction : canLearnOperatorAlias)
                    }
                    className="ui-button ui-button--secondary ui-button--action"
                  >
                    Aprender
                  </button>
                  <button
                    type="submit"
                    name="action"
                    value="BOTH"
                    disabled={
                      valueBindingPending ||
                      !(learningKind === 'EXTRACTION'
                        ? learningExtraction && extractionTarget?.id === selectedSpec?.id
                        : canLearnOperatorAlias) ||
                      (selectedSpec?.type === 'numeric' &&
                        !(configuratorSpec ? safeDefaultNumeric : specNumericDraft)) ||
                      (selectedSpec?.type === 'binary' && !configuratorSpec && !specPresentDraft)
                    }
                    className="ui-button ui-button--secondary ui-button--action"
                  >
                    Ambos
                  </button>
                  <button
                    type="submit"
                    name="action"
                    value="REJECT"
                    formNoValidate
                    disabled={valueBindingPending}
                    className="ui-button ui-button--destructive ui-button--action"
                  >
                    Rejeitar
                  </button>
                </div>
                {valueBindingState.message ? (
                  <p
                    role={valueBindingState.status === 'error' ? 'alert' : 'status'}
                    className="text-xs"
                  >
                    {valueBindingState.message}
                  </p>
                ) : null}
              </form>
              {!configuratorSpec ? (
                <button
                  type="button"
                  onClick={() => setSpecCorrectionsOpen((x) => !x)}
                  className="text-xs font-medium text-[#A9541B] underline underline-offset-2"
                >
                  {specCorrectionsOpen
                    ? 'Ocultar correção'
                    : methodRelevant
                      ? 'Corrigir valor ou método'
                      : 'Corrigir valor'}
                </button>
              ) : null}
              {!configuratorSpec && specCorrectionsOpen ? (
                <div className="space-y-2 rounded-md border border-[#D6DEE3] bg-[#F8FAFB] p-2">
                  {selectedSpec?.type === 'numeric' ? (
                    <label className="block text-xs">
                      Valor canônico ({selectedSpec?.label ?? 'selecionado'})
                      <input
                        type="text"
                        inputMode="decimal"
                        value={specNumericDraft}
                        onChange={(event) => setSpecNumericDraft(event.target.value)}
                        placeholder="Ex.: 1885 ou 7.8"
                        className="ui-field mt-1 w-full"
                      />
                    </label>
                  ) : null}
                  {selectedSpec?.type === 'binary' ? (
                    <label className="block text-xs">
                      Disponibilidade
                      <select
                        value={specPresentDraft}
                        onChange={(event) => setSpecPresentDraft(event.target.value)}
                        className="ui-field mt-1 w-full"
                      >
                        <option value="">Não identificada</option>
                        <option value="true">Presente</option>
                        <option value="false">Não disponível</option>
                      </select>
                    </label>
                  ) : null}
                  {methodRelevant ? (
                    <label className="block text-xs">
                      Ciclo de medição
                      <select
                        value={specMethodDraft}
                        onChange={(event) => setSpecMethodDraft(event.target.value)}
                        className="ui-field mt-1 w-full"
                      >
                        <option value="OEM_CATALOG">Informação do catálogo</option>
                        <option value="WLTP">WLTP</option>
                        <option value="INMETRO">Inmetro</option>
                        <option value="EPA">EPA</option>
                        <option value="OTHER_VERIFIED">Outro verificado</option>
                      </select>
                    </label>
                  ) : null}
                </div>
              ) : null}
            </div>
          ) : null}
          {row.caseKind === 'MMV_GENERATION' && signals.length ? (
            <details className="mt-3 rounded-md border border-[#D6DEE3] p-2 text-xs">
              <summary className="cursor-pointer font-medium">Comparação técnica</summary>
              <div className="mt-2 space-y-1.5">
                <p className="font-semibold">
                  Classificação: {String(detail.proposal?.changeType ?? '—')}
                </p>
                {signals.map((signal, i) => (
                  <p key={i} className="flex justify-between gap-3">
                    <span>
                      {generationLabels[String(signal.dimension)] ?? String(signal.dimension)} (
                      {generationWeights[String(signal.dimension)] ?? '—'})
                    </span>
                    <strong>
                      {typeof signal.severity === 'number'
                        ? `${signal.severity}/3`
                        : 'Sem evidência'}
                    </strong>
                  </p>
                ))}
                <p className="border-t border-[#EAF1F4] pt-1 text-[#526670]">
                  Índice ponderado:{' '}
                  {typeof detail.proposal?.weightedScore === 'number'
                    ? Number(detail.proposal.weightedScore).toLocaleString('pt-BR', {
                        maximumFractionDigits: 2,
                      })
                    : 'não calculado'}
                </p>
              </div>
            </details>
          ) : null}
          {row.caseKind === 'MMV_GENERATION' ? (
            <form
              action={generationAction}
              className="mt-3 flex flex-wrap gap-2"
              onClick={(event) => event.stopPropagation()}
            >
              <input type="hidden" name="findingId" value={detail.findingId} />
              <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
              <button
                type="submit"
                name="decision"
                value="ACCEPT"
                disabled={generationPending || detail.proposal?.changeType === 'UNKNOWN'}
                className="ui-button ui-button--primary ui-button--action"
              >
                Aprovar
              </button>
              <button
                type="submit"
                name="decision"
                value="REJECT"
                disabled={generationPending}
                className="ui-button ui-button--destructive ui-button--action"
              >
                Rejeitar
              </button>

              {generationState.message ? (
                <p
                  className="w-full text-xs"
                  role={generationState.status === 'error' ? 'alert' : 'status'}
                >
                  {generationState.message}
                </p>
              ) : null}
              {detail.proposal?.changeType === 'UNKNOWN' ? (
                <p className="w-full text-xs text-[#526670]">
                  Sem evidência para classificar. Permanecerá pendente.
                </p>
              ) : null}
            </form>
          ) : null}
          {row.findingType === 'PRODUCT_YEAR_UNCERTAIN' ? (
            <div className="mt-3 space-y-2 text-sm text-text-secondary">
              <p>
                O ano-modelo permanece desconhecido. Complemente as evidências antes de aplicar um
                MY.
              </p>
              <a
                className="text-[#A9541B] underline"
                onClick={(event) => event.stopPropagation()}
                href={'/admin/agents/findings/' + encodeURIComponent(detail.findingId)}
              >
                Revisar evidências e histórico
              </a>
            </div>
          ) : null}
          {row.caseKind === 'MODEL_YEAR_NEW' && row.findingType !== 'PRODUCT_YEAR_UNCERTAIN' ? (
            <form
              action={yearAction}
              className="mt-3 flex flex-wrap gap-2"
              onClick={(event) => event.stopPropagation()}
            >
              <input type="hidden" name="findingId" value={detail.findingId} />
              <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
              <button
                type="submit"
                name="decision"
                value="ACCEPT"
                disabled={yearPending}
                className="ui-button ui-button--primary ui-button--action"
              >
                Aprovar
              </button>
              <button
                type="submit"
                name="decision"
                value="REJECT"
                disabled={yearPending}
                className="ui-button ui-button--destructive ui-button--action"
              >
                Rejeitar
              </button>

              {yearPending ? (
                <p
                  className="flex w-full items-center gap-2 text-xs font-medium text-[#A9541B]"
                  role="status"
                  aria-live="polite"
                >
                  <span
                    className="inline-block size-3 animate-spin rounded-full border-2 border-[#EF7732] border-t-transparent"
                    aria-hidden="true"
                  />
                  Aplicando decisão de ano-modelo...
                </p>
              ) : null}
              {yearState.message ? (
                <p
                  className="w-full text-xs"
                  role={yearState.status === 'error' ? 'alert' : 'status'}
                >
                  {yearState.message}
                </p>
              ) : null}
            </form>
          ) : null}
          {row.caseKind === 'CONNECTOR_NEW' || row.caseKind === 'CONNECTOR_UPDATE' ? (
            <form
              action={connectorAction}
              className="mt-3 flex flex-wrap gap-2"
              onClick={(event) => event.stopPropagation()}
            >
              <input type="hidden" name="findingId" value={detail.findingId} />
              <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
              <button
                type="submit"
                name="decision"
                value="ACCEPT"
                disabled={connectorPending}
                className="ui-button ui-button--primary ui-button--action"
              >
                Aprovar
              </button>
              <button
                type="submit"
                name="decision"
                value="REJECT"
                disabled={connectorPending}
                className="ui-button ui-button--destructive ui-button--action"
              >
                Rejeitar
              </button>

              {connectorState.message ? (
                <p
                  className="w-full text-xs"
                  role={connectorState.status === 'error' ? 'alert' : 'status'}
                >
                  {connectorState.message}
                </p>
              ) : null}
            </form>
          ) : null}
          {row.caseKind === 'MMV_AMBIGUOUS' ? (
            <div className="mt-3 rounded-md border border-[#D6DEE3] p-3">
              <p className="text-sm font-semibold">Vincular a um MMV existente</p>
              <label className="mt-2 block text-xs">
                Buscar modelo ou versão
                <input
                  className="ui-field mt-1 w-full"
                  type="search"
                  value={mmvSearch}
                  onChange={(e) => {
                    setMmvSearch(e.target.value);
                    setChosenMmvId('');
                  }}
                  placeholder="Digite para buscar no catálogo"
                />
              </label>
              <div className="mt-2 max-h-32 overflow-y-auto">
                {(detail.existingMmvOptions ?? [])
                  .filter((x) =>
                    x.label
                      .toLocaleLowerCase('pt-BR')
                      .includes(mmvSearch.trim().toLocaleLowerCase('pt-BR')),
                  )
                  .map((x) => (
                    <button
                      type="button"
                      key={x.id}
                      onClick={() => setChosenMmvId(x.id)}
                      className={
                        'block w-full rounded-md p-2 text-left text-xs ' +
                        (chosenMmvId === x.id ? 'bg-[#EDF4F6] font-semibold' : 'hover:bg-[#F0F3F5]')
                      }
                    >
                      {x.label}
                    </button>
                  ))}
              </div>
              {!(detail.existingMmvOptions ?? []).length ? (
                <p className="mt-1 text-xs text-[#526670]">
                  Nenhum MMV compatível cadastrado. O caso permanece pendente até uma nova
                  identidade comercial ser criada no Cadastro de Modelos.
                </p>
              ) : null}
              <form
                action={mmvLinkAction}
                className="mt-2 flex flex-wrap items-center gap-2"
                onClick={(e) => e.stopPropagation()}
              >
                <input type="hidden" name="findingId" value={detail.findingId} />
                <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
                <input type="hidden" name="targetMmvId" value={chosenMmvId} />
                <button
                  type="submit"
                  disabled={mmvLinkPending || !chosenMmvId}
                  className="ui-button ui-button--primary ui-button--action"
                >
                  Vincular MMV
                </button>
                <a
                  href="/admin/products"
                  className="ui-button ui-button--secondary ui-button--action"
                >
                  Cadastro de Modelos
                </a>
                {mmvLinkState.message ? (
                  <p
                    role={mmvLinkState.status === 'error' ? 'alert' : 'status'}
                    className="w-full text-xs"
                  >
                    {mmvLinkState.message}
                  </p>
                ) : null}
              </form>
            </div>
          ) : null}
          {row.caseKind === 'MMV_NEW' && typeof row.selectedIdentity?.identityKey === 'string' ? (
            <form
              action={reviewAction}
              className="mt-3 flex flex-wrap gap-2"
              onClick={(event) => event.stopPropagation()}
            >
              <input type="hidden" name="findingId" value={detail.findingId} />
              <input
                type="hidden"
                name="identityKey"
                value={String(row.selectedIdentity?.identityKey)}
              />
              <input type="hidden" name="fingerprint" value={row.snapshotFingerprint} />
              <button
                type="submit"
                name="decision"
                value="ACCEPT"
                disabled={reviewPending}
                className="ui-button ui-button--primary ui-button--action"
              >
                Aprovar
              </button>
              <button
                type="submit"
                name="decision"
                value="REJECT"
                disabled={reviewPending}
                className="ui-button ui-button--destructive ui-button--action"
              >
                Rejeitar
              </button>

              {reviewState.message ? (
                <p
                  className="w-full text-xs"
                  role={reviewState.status === 'error' ? 'alert' : 'status'}
                >
                  {reviewState.message}
                </p>
              ) : null}
            </form>
          ) : row.caseKind === 'CONNECTOR_NEW' ||
            row.caseKind === 'CONNECTOR_UPDATE' ||
            row.caseKind === 'MODEL_YEAR_NEW' ||
            row.caseKind === 'MMV_GENERATION' ||
            row.caseKind === 'MMV_AMBIGUOUS' ||
            isSpecCase ||
            isPriceCase ? null : (
            <div className="mt-2">
              <p className="text-xs text-[#526670]">
                Ações por identidade indisponíveis neste caso; o finding de origem pode conter
                múltiplas versões.
              </p>
              <a
                className="mt-2 inline-block text-xs text-[#A9541B] underline"
                href={'/admin/agents/findings/' + encodeURIComponent(detail.findingId)}
                onClick={(event) => event.stopPropagation()}
              >
                Abrir detalhe e histórico
              </a>
            </div>
          )}
        </section>
        <section className="rounded-md bg-white p-3">
          <h3 className="mb-2 text-xs font-semibold uppercase tracking-wide text-[#526670]">
            {isSpecCase ? '3. Conferir fonte' : 'Evidências'}
          </h3>
          {!detail.evidence.length ? (
            <p className="text-xs text-[#526670]">Nenhuma fonte disponível.</p>
          ) : (
            <div className="max-h-44 space-y-2 overflow-x-auto overflow-y-auto">
              {detail.evidence
                .filter((e) => !!e.url)
                .map((e, i) => (
                  <div key={i} className="min-w-0 border-b border-[#EAF1F4] pb-2 text-xs">
                    <a
                      href={e.url!}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="block font-medium text-[#A9541B] underline underline-offset-2"
                    >
                      {e.title || e.url}
                    </a>
                    {row.caseKind === 'CONNECTOR_NEW' || row.caseKind === 'CONNECTOR_UPDATE' ? (
                      <p className="mt-1 max-w-full whitespace-nowrap font-mono text-[11px] text-[#526670]">
                        {e.url}
                      </p>
                    ) : null}
                    {isPriceCase && e.excerpt ? (
                      <p className="mt-2 break-words leading-5 text-[#526670]">{e.excerpt}</p>
                    ) : null}
                    {isSpecCase && e.excerpt ? (
                      <p className="mt-1 line-clamp-1 text-[#526670]">{e.excerpt}</p>
                    ) : null}
                  </div>
                ))}
              {!detail.evidence.some((e) => !!e.url) ? (
                <p className="text-xs text-[#526670]">
                  Documentos e evidências disponíveis no histórico.
                </p>
              ) : null}
              <details className="text-xs text-[#526670]">
                <summary className="cursor-pointer">Ver detalhes das fontes</summary>
                {detail.evidence.map((e, i) => (
                  <p key={i} className="mt-1 break-words">
                    {e.sourceType} · {date(e.capturedAt)} · {e.excerpt || e.title || 'Fonte'}
                  </p>
                ))}
              </details>
            </div>
          )}
        </section>
      </div>
      <details className="mt-3 rounded-md border border-[#D6DEE3] bg-white p-3 text-xs text-[#526670]">
        <summary className="cursor-pointer font-medium">Dados da execução</summary>
        <p className="mt-2">
          <strong>Run:</strong> <code>{row.runId}</code>
        </p>
        <p>
          <strong>Finding:</strong> <code>{row.findingId}</code>
        </p>
        <p>
          <strong>Data:</strong> {date(row.observedAt)} · {row.priorRuns} observação(ões)
        </p>
        <a
          className="mt-2 inline-block underline underline-offset-2"
          href={'/admin/agents/runs/' + row.runId + '?returnTo=' + encodeURIComponent(returnTo)}
          onClick={(event) => event.stopPropagation()}
        >
          Abrir execução de origem
        </a>
      </details>
      <details className="mt-3 rounded-md border border-[#D6DEE3] bg-white p-3 text-xs">
        <summary className="cursor-pointer font-medium">
          Histórico e dados técnicos (sob demanda)
        </summary>
        <p className="mt-3 font-semibold">Histórico</p>
        {!detail.history.length ? (
          <p className="mt-1 text-[#526670]">Sem decisões anteriores.</p>
        ) : (
          <ul className="mt-2 space-y-1">
            {detail.history.map((item, i) => (
              <li key={i}>
                {item.decision} · {date(item.at)} {item.note ? `— ${item.note}` : ''}
              </li>
            ))}
          </ul>
        )}
        <p className="mt-3 font-semibold">JSON técnico</p>
        <pre className="mt-2 max-h-64 overflow-auto whitespace-pre-wrap break-all rounded bg-[#F6F7F8] p-2 text-[11px]">
          {JSON.stringify(
            {
              subject: detail.subject,
              proposal: detail.proposal,
              payload: detail.technicalPayload,
            },
            catalogJsonReplacer,
            2,
          )}
        </pre>
      </details>
    </div>
  );
}

function FipeReviewDetail({ row }: { row: ReviewInboxRow }) {
  const router = useRouter();
  const [state, action, pending] = useActionState(reviewFipeCandidateAction, {
    status: 'idle' as const,
    message: '',
  });
  const [copied, setCopied] = useState(false);
  useEffect(() => {
    if (state.status === 'success') router.refresh();
  }, [state.status, router]);
  const candidate = row.fipeCandidate;
  if (!candidate) return null;
  const officialResultUrl = (() => {
    try {
      const url = new URL(candidate.url);
      return ['veiculos.fipe.org.br', 'www.fipe.org.br'].includes(url.hostname) &&
        url.protocol === 'https:'
        ? url.toString()
        : null;
    } catch {
      return null;
    }
  })();
  return (
    <div className="grid gap-3 border-t border-[#D6DEE3] bg-[#F6F7F8] p-4 lg:grid-cols-3">
      <section className="rounded-md bg-white p-3">
        <h3 className="text-xs font-semibold uppercase text-[#526670]">1. Código encontrado</h3>
        <p className="mt-2 text-sm font-semibold">
          {row.brand} {row.model} {row.version}
        </p>
        <p className="mt-2 text-base font-semibold">{candidate.code}</p>
        <p className="mt-1 text-xs text-[#526670]">{candidate.label}</p>
      </section>
      <section className="rounded-md bg-white p-3">
        <h3 className="text-xs font-semibold uppercase text-[#526670]">2. Decisão</h3>
        <p className="mt-2 text-sm font-medium">Vincular código FIPE a este MMV?</p>
        <form
          action={action}
          onClick={(e) => e.stopPropagation()}
          className="mt-3 flex flex-wrap gap-2"
        >
          <input type="hidden" name="candidateId" value={candidate.id} />
          <button
            type="submit"
            name="decision"
            value="ACCEPT"
            disabled={pending || !['READY', 'APPLIED'].includes(candidate.dependencyState)}
            className="ui-button ui-button--primary ui-button--action"
          >
            Vincular FIPE
          </button>
          <button
            type="submit"
            name="decision"
            value="REJECT"
            disabled={pending}
            className="ui-button ui-button--destructive ui-button--action"
          >
            Rejeitar
          </button>
          {state.message ? (
            <p role={state.status === 'error' ? 'alert' : 'status'} className="w-full text-xs">
              {state.message}
            </p>
          ) : null}
        </form>
        {!['READY', 'APPLIED'].includes(candidate.dependencyState) ? (
          <p className="mt-2 text-xs text-[#526670]">
            Vínculo indisponível até resolver a identidade do MMV.
          </p>
        ) : null}
      </section>
      <section className="rounded-md bg-white p-3">
        <h3 className="text-xs font-semibold uppercase text-[#526670]">3. Conferir FIPE</h3>
        <a
          className="mt-2 block text-xs font-medium text-[#A9541B] underline"
          href={officialResultUrl ?? 'https://veiculos.fipe.org.br/#carro'}
          target="_blank"
          rel="noopener noreferrer"
        >
          {officialResultUrl ? 'Abrir resultado oficial FIPE' : 'Abrir pesquisa oficial por código'}
        </a>
        <button
          type="button"
          className="mt-2 text-xs font-medium text-[#A9541B] underline"
          onClick={async () => {
            try {
              await navigator.clipboard.writeText(candidate.code);
              setCopied(true);
            } catch {
              setCopied(false);
            }
          }}
        >
          {copied ? 'Código copiado' : 'Copiar código ' + candidate.code}
        </button>
        {!officialResultUrl ? (
          <p className="mt-2 text-xs text-[#526670]">
            O resultado oficial exige a pesquisa do código e ano-modelo. O link direto só será
            exibido quando houver permalink oficial validado.
          </p>
        ) : null}
        <details className="mt-2 text-xs text-[#526670]">
          <summary className="cursor-pointer">Fonte complementar</summary>
          <a
            className="mt-1 block break-all text-[#A9541B] underline"
            href={candidate.url}
            target="_blank"
            rel="noopener noreferrer"
          >
            {candidate.url}
          </a>
        </details>
      </section>
    </div>
  );
}

export function AgentReviewInbox({
  items,
  sort,
  direction,
}: {
  readonly items: readonly ReviewInboxRow[];
  readonly sort: ReviewSort;
  readonly direction: ReviewDirection;
}) {
  const router = useRouter();
  const params = useSearchParams();
  const order = (field: ReviewSort) => {
    const next = new URLSearchParams(params.toString());
    next.set('sort', field);
    next.set(
      'direction',
      field === sort
        ? direction === 'asc'
          ? 'desc'
          : 'asc'
        : field === 'date' || field === 'confidence'
          ? 'desc'
          : 'asc',
    );
    next.delete('page');
    router.replace('/admin/agents?' + next.toString(), { scroll: false });
  };
  const th = (field: ReviewSort, label: string, width: string) => (
    <th
      scope="col"
      aria-sort={sort === field ? (direction === 'asc' ? 'ascending' : 'descending') : undefined}
      className="sticky top-0 z-20 border-b border-[#D6DEE3] bg-[#DCE8ED] px-2.5 py-3 text-left"
      style={{ width }}
    >
      <button
        type="button"
        onClick={() => order(field)}
        className="flex w-full items-center gap-1 whitespace-nowrap text-left hover:text-[#EF7732]"
        aria-label={`Ordenar por ${label}`}
      >
        {label}
        <span aria-hidden="true" className="text-[10px]">
          {sort === field ? (direction === 'asc' ? '↑' : '↓') : '↕'}
        </span>
      </button>
    </th>
  );
  const [expanded, setExpanded] = useState<string | null>(null);
  const [detail, setDetail] = useState<FindingDetail | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const selectedRow = items.find((row) => row.caseId === expanded);
  const selectedFindingId = selectedRow?.findingId ?? null;
  const selectedIsFipe = Boolean(selectedRow?.fipeCandidate);
  const selectedIsSource = Boolean(selectedRow?.sourceValidity);
  useEffect(() => {
    if (!expanded) {
      setDetail(null);
      setError(null);
      setLoading(false);
      return;
    }
    if (!selectedFindingId) {
      setExpanded(null);
      return;
    }
    if (selectedIsFipe || selectedIsSource) {
      setDetail(null);
      setError(null);
      setLoading(false);
      return;
    }
    const controller = new AbortController();
    setLoading(true);
    setError(null);
    setDetail(null);
    fetch('/admin/agents/review-detail/' + encodeURIComponent(selectedFindingId), {
      signal: controller.signal,
      cache: 'no-store',
    })
      .then(async (r) => {
        if (!r.ok) throw new Error('DETAIL_UNAVAILABLE');
        return r.json() as Promise<FindingDetail>;
      })
      .then((data) => {
        if (!controller.signal.aborted) setDetail(data);
      })
      .catch(() => {
        if (!controller.signal.aborted)
          setError('Não foi possível carregar o detalhe. Tente novamente.');
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, [expanded, selectedFindingId, selectedIsFipe, selectedIsSource]);
  const toggle = (id: string) => setExpanded((prev) => (prev === id ? null : id));
  const onKey = (event: React.KeyboardEvent, caseId: string) => {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      toggle(caseId);
    }
  };
  const body = (row: ReviewInboxRow) =>
    row.sourceValidity ? (
      <SourceValidityReviewDetail source={row.sourceValidity} />
    ) : row.fipeCandidate ? (
      <FipeReviewDetail row={row} />
    ) : loading ? (
      <div className="p-4 text-sm text-[#526670]" role="status">
        Carregando detalhes…
      </div>
    ) : error ? (
      <p role="alert" className="p-4 text-sm text-[#A33737]">
        {error}
      </p>
    ) : detail && detail.findingId === row.findingId ? (
      <DetailContent key={row.findingId} detail={detail} row={row} />
    ) : null;
  if (!items.length)
    return (
      <div className="rounded-lg border border-[#D6DEE3] bg-white px-4 py-12 text-center">
        <p className="font-semibold">Nenhuma descoberta neste filtro.</p>
        <p className="mt-1 text-sm text-[#526670]">
          Altere os filtros para visualizar outras revisões.
        </p>
      </div>
    );
  return (
    <>
      <div className="hidden rounded-lg border border-[#D6DEE3] lg:block">
        <table className="w-full table-fixed border-separate border-spacing-0 bg-white text-left text-[12px]">
          <thead className="text-[10px] font-semibold uppercase text-[#526670]">
            <tr>
              {th('brand', 'Marca', '8%')}
              {th('model', 'Modelo', '9%')}
              <th
                scope="col"
                className="sticky top-0 z-20 border-b border-[#D6DEE3] bg-[#DCE8ED] px-2.5 py-3"
                style={{ width: '12%' }}
              >
                VERSÃO
              </th>
              <th
                scope="col"
                className="sticky top-0 z-20 border-b border-[#D6DEE3] bg-[#DCE8ED] px-2.5 py-3"
                style={{ width: '19%' }}
              >
                DESCOBERTA
              </th>
              <th
                scope="col"
                className="sticky top-0 z-20 border-b border-[#D6DEE3] bg-[#DCE8ED] px-2.5 py-3"
                style={{ width: '9%' }}
              >
                VALOR
              </th>
              {th('agent', 'Agente', '8%')}
              {th('date', 'Data', '7%')}
              {th('confidence', 'Confiança', '6%')}
              <th
                scope="col"
                className="sticky top-0 z-20 border-b border-[#D6DEE3] bg-[#DCE8ED] px-2.5 py-3"
                style={{ width: '8%' }}
              >
                STATUS
              </th>
              <th
                scope="col"
                className="sticky top-0 z-20 border-b border-[#D6DEE3] bg-[#DCE8ED] px-2.5 py-3"
                style={{ width: '14%' }}
              >
                RECOMENDAÇÃO
              </th>
            </tr>
          </thead>
          <tbody>
            {items.map((row) => (
              <Fragment key={row.caseId}>
                <tr
                  tabIndex={0}
                  aria-label={`Abrir detalhes de ${row.brand} ${row.model} ${row.version}`}
                  aria-expanded={expanded === row.caseId}
                  onClick={() => toggle(row.caseId)}
                  onKeyDown={(e) => onKey(e, row.caseId)}
                  className={`cursor-pointer border-b border-[#EAF1F4] transition-colors hover:bg-[#EAF1F4] focus-visible:outline-2 focus-visible:outline-[#9ABCC8] ${expanded === row.caseId ? 'bg-[#EDF4F6]' : ''}`}
                >
                  <td className="px-2.5 py-3 font-semibold" title={row.brand}>
                    <p className="truncate">{row.brand || '—'}</p>
                  </td>
                  <td className="px-2.5 py-3 font-medium" title={row.model}>
                    <p className="truncate">{row.model || '—'}</p>
                  </td>
                  <td className="px-2.5 py-3" title={row.version}>
                    <p className="truncate font-medium">{row.version || '—'}</p>
                    {row.priceReview?.identity || row.sourceValidity ? (
                      <p className="text-[11px] text-[#526670]">
                        MY {row.priceReview?.identity?.modelYear ?? row.sourceValidity?.modelYear}
                      </p>
                    ) : null}
                  </td>
                  <td className="min-w-0 px-2.5 py-3" title={row.title}>
                    <p className="break-words font-medium">{row.title}</p>
                  </td>
                  <td
                    className="px-2.5 py-3 font-semibold tabular-nums"
                    title={row.specDisplayValue ?? undefined}
                  >
                    {row.specDisplayValue ?? '—'}
                  </td>
                  <td className="whitespace-nowrap px-2 py-3 text-[11px]" title={row.agentLabel}>
                    <p className="truncate">{row.agentLabel}</p>
                  </td>
                  <td
                    className="whitespace-nowrap px-2 py-3 text-[11px]"
                    title={date(row.observedAt)}
                  >
                    {date(row.observedAt)?.split(',')[0]}
                  </td>
                  <td className="whitespace-nowrap px-2 py-3 font-semibold tabular-nums">
                    {percent(row.confidence)}
                  </td>
                  <td className="px-2.5 py-3">
                    <Status status={row.status} />
                  </td>
                  <td className="min-w-0 px-2.5 py-3">
                    <p className="whitespace-normal break-words text-[11px] leading-4 font-medium">
                      {row.recommendation}
                    </p>
                  </td>
                </tr>
                {expanded === row.caseId ? (
                  <tr>
                    <td colSpan={10} className="p-0">
                      {body(row)}
                    </td>
                  </tr>
                ) : null}
              </Fragment>
            ))}
          </tbody>
        </table>
      </div>
      <section className="lg:hidden" aria-label="Revisões para celular">
        <div className="sticky top-0 z-10 flex items-center justify-between rounded-t-md border border-[#D6DEE3] bg-[#DCE8ED] px-3 py-3 text-[11px] font-semibold uppercase text-[#526670]">
          <span>Descoberta</span>
          <span>Status / ação</span>
        </div>
        <div className="divide-y divide-[#EAF1F4] border-x border-b border-[#D6DEE3] bg-white">
          {items.map((row) => (
            <article
              key={row.caseId}
              tabIndex={0}
              role="button"
              aria-expanded={expanded === row.caseId}
              aria-label={`Abrir detalhes de ${row.brand} ${row.model} ${row.version}`}
              onClick={(e) => {
                if (!(e.target as HTMLElement).closest('a,summary,details')) toggle(row.caseId);
              }}
              onKeyDown={(e) => onKey(e, row.caseId)}
              className="cursor-pointer px-3 py-3 hover:bg-[#EAF1F4] focus-visible:outline-2 focus-visible:outline-[#9ABCC8]"
            >
              <div className="flex items-start justify-between gap-2">
                <div className="min-w-0 flex-1">
                  <h3 className="text-[13px] font-semibold">
                    {[row.brand, row.model].filter(Boolean).join(' ')}
                  </h3>
                  {row.version ? (
                    <p className="mt-1 text-xs font-medium">Versão: {row.version}</p>
                  ) : null}
                  <p className="mt-1 text-xs">{row.title}</p>
                  {row.specDisplayValue ? (
                    <p className="mt-1 text-xs font-semibold">Valor: {row.specDisplayValue}</p>
                  ) : null}
                  <p className="mt-1 text-[11px] text-[#526670]">
                    {row.agentLabel} · {date(row.observedAt)} · {percent(row.confidence)}
                  </p>
                </div>
                <Status status={row.status} />
              </div>
              <p className="mt-2 whitespace-normal break-words text-xs font-medium">
                {row.recommendation}
              </p>
              {row.evidencePreview ? (
                <p className="mt-1 line-clamp-2 text-[11px] text-[#526670]">
                  {row.evidencePreview}
                </p>
              ) : null}
              {expanded === row.caseId ? (
                <div
                  className="mt-3"
                  onClick={(e) => e.stopPropagation()}
                  onKeyDown={(e) => e.stopPropagation()}
                >
                  {body(row)}
                </div>
              ) : null}
            </article>
          ))}
        </div>
      </section>
    </>
  );
}
