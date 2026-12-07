import type { ConfiguratorEvidence } from './configurator-evidence';

/** Catalog snapshots must come from current QA; no copies of canonical rows in code. */
export interface CanonicalSpecReference {
  readonly code: string;
  readonly displayLabel: string;
  readonly type: string;
  readonly unit?: string | null;
  readonly active: boolean;
}
/** Already-confirmed and scope-qualified alias data supplied by the existing ledger. */
export interface ConfirmedScopedAlias {
  readonly rawLabel: string;
  readonly targetSpecCode: string;
  readonly status: 'CONFIRMED';
  readonly market: string;
  readonly brand: string | null;
  readonly model: string | null;
}
export interface CanonicalPreviewRow {
  readonly sourceLabel: string;
  readonly sourceUrl: string;
  readonly identityKey: string;
  readonly classification: 'EXACT_CATALOG_LABEL' | 'CONFIRMED_SCOPED_ALIAS' |
    'AMBIGUOUS' | 'UNMATCHED' | 'SOURCE_REVIEW';
  readonly candidateCodes: readonly string[];
  readonly requiresReview: boolean;
}

function normalize(raw: string): string {
  return raw.normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
    .toLocaleLowerCase('pt-BR').replace(/[^a-z0-9]+/g, ' ').trim();
}
export function previewConfiguratorCanonicalMatches(input: {
  evidences: readonly ConfiguratorEvidence[];
  catalog: readonly CanonicalSpecReference[];
  approvedAliases: readonly ConfirmedScopedAlias[];
}): {
  readonly rows: CanonicalPreviewRow[];
  readonly counts: Record<CanonicalPreviewRow['classification'], number>;
  readonly canonicalWrites: 0;
} {
  const active = input.catalog.filter(x => x.active);
  const byCode = new Map(active.map(x => [x.code, x]));
  const rows = input.evidences.map((ev): CanonicalPreviewRow => {
    const key = normalize(ev.itemLabel);
    let classification: CanonicalPreviewRow['classification'] = 'UNMATCHED';
    let candidateCodes: string[] = [];
    if (ev.availability === 'UNKNOWN' || ev.status === 'NEEDS_REVIEW') {
      classification = 'SOURCE_REVIEW';
    } else {
      const aliases = input.approvedAliases.filter(a =>
        a.status === 'CONFIRMED' && a.market === ev.identity.market &&
        (!a.brand || normalize(a.brand) === normalize(ev.identity.brand)) &&
        (!a.model || normalize(a.model) === normalize(ev.identity.model)) &&
        normalize(a.rawLabel) === key && byCode.has(a.targetSpecCode));
      const aliased = [...new Set(aliases.map(a => a.targetSpecCode))];
      const exact = [...new Set(active.filter(c => normalize(c.displayLabel) === key)
        .map(c => c.code))];
      if (aliased.length > 1) {
        classification = 'AMBIGUOUS'; candidateCodes = aliased;
      } else if (aliased.length === 1) {
        classification = 'CONFIRMED_SCOPED_ALIAS'; candidateCodes = aliased;
      } else if (exact.length > 1) {
        classification = 'AMBIGUOUS'; candidateCodes = exact;
      } else if (exact.length === 1) {
        classification = 'EXACT_CATALOG_LABEL'; candidateCodes = exact;
      }
    }
    // Even an exact string match is only a dry-run candidate. The genuine
    // canonical binding requires product/MMV resolution and value-type checks.
    return {
      sourceLabel: ev.itemLabel, sourceUrl: ev.sourceUrl,
      identityKey: ev.identityKey, classification,
      candidateCodes, requiresReview: classification !== 'CONFIRMED_SCOPED_ALIAS',
    };
  });
  const counts = {
    EXACT_CATALOG_LABEL: 0, CONFIRMED_SCOPED_ALIAS: 0,
    AMBIGUOUS: 0, UNMATCHED: 0, SOURCE_REVIEW: 0,
  };
  for (const row of rows) counts[row.classification]++;
  return { rows, counts, canonicalWrites: 0 };
}
