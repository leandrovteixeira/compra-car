import { fordBuilder, fordOffers } from './ford-configurator';
import { createHash } from 'node:crypto';
import { canonicalAgentJson } from '../agent-platform/rules';
import type { CanonicalMmv } from './mmv-apply-contract';
import { vehicleTextComparisonKey as key } from '../admin/vehicle-text-normalization';

export const BRAND_MMV_CLASSIFICATION_REVISION = 'FORD_LITERAL_IDENTITY_V1';
export type ClassifiedVariant = Readonly<{
  model: string;
  version: string;
  modelYear: number | null;
  yearObservations: readonly number[];
  evidence: string;
  locator: string;
}>;
export type ClassifiedBrandSource = Readonly<{
  brand: string;
  url: string;
  sourceType: string;
  sha256: string | null;
  snapshotId: string | null;
  status: 'VERIFIED' | 'AMBIGUOUS' | 'NO_IDENTITY' | 'UNAVAILABLE';
  model: string | null;
  variants: readonly ClassifiedVariant[];
  ambiguities: readonly string[];
  reason: string;
}>;

function plain(value: string): string {
  return value
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/giu, ' ')
    .replace(/<style\b[^>]*>[\s\S]*?<\/style>/giu, ' ')
    .replace(/<[^>]+>/gu, ' ')
    .replace(/&#(?:x([\da-f]+)|(\d+));/giu, (_, hex: string, dec: string) => {
      const n = Number.parseInt(hex ?? dec, hex ? 16 : 10);
      return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : ' ';
    })
    .replace(/&nbsp;/giu, ' ')
    .replace(/&amp;/giu, '&')
    .replace(/&quot;/giu, '"')
    .replace(/\s+/gu, ' ')
    .trim();
}
const label = (s: string) => plain(s).replace(/[®™]/gu, '').trim();
function boundedText(value: unknown): string | null {
  return typeof value === 'string' && value.trim().length > 0 && value.length <= 200
    ? label(value)
    : null;
}
const years = (s: string) => [...s.matchAll(/\b(20\d{2})\b/gu)].map((x) => Number(x[1]));
const stripYear = (s: string) => s.replace(/\s+20\d{2}$/u, '').trim();
const withoutModel = (s: string, model: string) =>
  key(s).startsWith(key(model) + ' ') ? s.slice(model.length).trim() : s;

/** Reads one JSON assignment as data. Never evaluates manufacturer scripts. */
function vehicleJson(html: string): Record<string, unknown> | null {
  const objects: Record<string, unknown>[] = [];
  for (const match of html.matchAll(/FMC\.context\.vehicle\s*=\s*(\{)/gu)) {
    const start = match.index! + match[0].length - 1;
    let depth = 0,
      quoted = false,
      escaped = false;
    for (let i = start; i < Math.min(html.length, start + 150_000); i++) {
      const c = html[i];
      if (quoted) {
        if (escaped) escaped = false;
        else if (c === '\\') escaped = true;
        else if (c === '"') quoted = false;
      } else if (c === '"') quoted = true;
      else if (c === '{') depth++;
      else if (c === '}' && --depth === 0) {
        try {
          const object: unknown = JSON.parse(html.slice(start, i + 1));
          if (
            object &&
            typeof object === 'object' &&
            !Array.isArray(object) &&
            Array.isArray((object as Record<string, unknown>).trims)
          )
            objects.push(object as Record<string, unknown>);
        } catch {
          /* A malformed or executable object is not identity evidence. */
        }
        break;
      }
    }
  }
  return objects.length === 1 ? objects[0]! : null;
}

export function classifyFordIdentitySource(input: {
  url: string;
  sourceType: string;
  sha256: string | null;
  snapshotId: string | null;
  html?: string;
  httpStatus?: number;
  finalUrl?: string;
}): ClassifiedBrandSource {
  const base = {
    brand: 'Ford',
    url: input.url,
    sourceType: input.sourceType,
    sha256: input.sha256,
    snapshotId: input.snapshotId,
  };
  const result = (
    status: ClassifiedBrandSource['status'],
    reason: string,
    model: string | null = null,
    variants: readonly ClassifiedVariant[] = [],
    ambiguities: readonly string[] = [],
  ): ClassifiedBrandSource => ({ ...base, status, reason, model, variants, ambiguities });
  let url: URL;
  try {
    url = new URL(input.url);
  } catch {
    return result('UNAVAILABLE', 'INVALID_SOURCE_URL');
  }
  if (
    url.protocol !== 'https:' ||
    url.hostname !== 'www.ford.com.br' ||
    url.username ||
    url.password ||
    url.port
  )
    return result('UNAVAILABLE', 'UNQUALIFIED_ORIGIN');
  if (input.finalUrl) {
    try {
      const final = new URL(input.finalUrl);
      if (
        final.protocol !== 'https:' ||
        final.hostname !== url.hostname ||
        final.username ||
        final.password ||
        final.port
      )
        return result('UNAVAILABLE', 'UNQUALIFIED_FINAL_ORIGIN');
    } catch {
      return result('UNAVAILABLE', 'INVALID_FINAL_URL');
    }
  }
  if (input.httpStatus !== undefined && input.httpStatus !== 200)
    return result('UNAVAILABLE', 'HTTP_NOT_SUCCESSFUL');
  if (input.sourceType !== 'MODEL_PAGE') return result('NO_IDENTITY', 'NON_IDENTITY_SOURCE_TYPE');
  const html = input.html;
  if (!html || html.length > 3_000_000 || !input.sha256)
    return result('UNAVAILABLE', 'IDENTITY_BODY_NOT_AVAILABLE');
  if (input.url === fordBuilder) {
    const offers = fordOffers(html);
    return result(
      offers.length ? 'VERIFIED' : 'NO_IDENTITY',
      'FORD_EXACT_CONFIGURATOR',
      'Ranger',
      offers,
    );
  }
  // Dedicated product structures only. Navigation, URL slugs and asset filenames never create identities.
  const title = plain(/<title\b[^>]*>([\s\S]*?)<\/title>/iu.exec(html)?.[1] ?? '');
  const legacyModel = label(
    /class=["'][^"']*fds-billboard__content--title[^"']*["'][^>]*>([\s\S]*?)<\/div>/iu.exec(
      html,
    )?.[1] ?? '',
  );
  const legacyVersion = label(
    /class=["'][^"']*fds-billboard__content--body[^"']*["'][^>]*>([\s\S]*?)<\/div>/iu.exec(
      html,
    )?.[1] ?? '',
  );
  if (
    legacyModel === 'Ranger' &&
    /^(?:XL|XLS|XLT|Limited|Black|Stormtrak)\b/iu.test(legacyVersion)
  ) {
    const observed = [...new Set([...years(title), ...years(legacyVersion)])].sort();
    const version = stripYear(legacyVersion);
    return result('VERIFIED', 'LITERAL_MODEL_AND_VERSION', legacyModel, [
      {
        model: legacyModel,
        version,
        modelYear: observed.length === 1 ? observed[0]! : null,
        yearObservations: observed,
        locator: 'fds-billboard__content--title/body',
        evidence: `${legacyModel} | ${legacyVersion}; document title: ${title}`.slice(0, 700),
      },
    ]);
  }
  const vehicle = vehicleJson(html);
  if (!vehicle) return result('NO_IDENTITY', 'NO_DEDICATED_IDENTITY_PAYLOAD');
  if (
    !/FMC\.context\.site\.make\s*=\s*["']Ford["']/u.test(html) ||
    !/FMC\.context\.site\.country\s*=\s*["']BR["']/u.test(html)
  )
    return result('AMBIGUOUS', 'STRUCTURED_BRAND_OR_MARKET_UNCONFIRMED');
  let model = boundedText(vehicle.displayName);
  const headline = label(
    /class=["'][^"']*cmp-billboard__headline[^"']*["'][^>]*>([\s\S]*?)<\/span>/iu.exec(html)?.[1] ??
      '',
  );
  if (!model || !headline || key(model) !== key(headline))
    return result(
      'AMBIGUOUS',
      'VISIBLE_AND_STRUCTURED_MODEL_CONFLICT',
      headline || model,
      [],
      [`Visible model: ${headline}; structured model: ${model ?? '(absent)'}`],
    );
  const trims = vehicle.trims as unknown[];
  if (!trims.length || trims.length > 50)
    return result('AMBIGUOUS', 'INVALID_VARIANT_CARDINALITY', model);
  const baseModel = model.replace(/^(?:Nova|Novo)\s+/iu, '');
  if (baseModel !== model) {
    // Remove a marketing prefix only when every published trim independently
    // names the same base model. The URL is never the authority for this alias.
    const corroborated = trims.every((raw) => {
      if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return false;
      const display = boundedText((raw as Record<string, unknown>).displayName);
      return (
        display !== null && key(display.replace(/^Ford\s+/iu, '')).startsWith(key(baseModel) + ' ')
      );
    });
    if (!corroborated) return result('AMBIGUOUS', 'MARKETING_MODEL_LABEL_NOT_CORROBORATED', model);
    model = baseModel;
  }
  const cards = [
    ...html.matchAll(
      /<h[1-4]\b[^>]*class=["'][^"']*modelName[^"']*["'][^>]*>([\s\S]*?)<\/h[1-4]>/giu,
    ),
  ].map((x) => label(x[1]!));
  const variants: ClassifiedVariant[] = [],
    ambiguities: string[] = [];
  for (const [i, raw] of trims.entries()) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
      ambiguities.push(`trims[${i}]: invalid object`);
      continue;
    }
    const trim = raw as Record<string, unknown>;
    const name = boundedText(trim.trimName),
      display = boundedText(trim.displayName);
    if (!name || !display) {
      ambiguities.push(`trims[${i}]: missing literal labels`);
      continue;
    }
    const canonicalName = withoutModel(name, model);
    const canonicalDisplay = withoutModel(display, model);
    const cardProvesShortName = cards.some((c) => key(c) === key(name));
    const scopedShortCard =
      cardProvesShortName && !key(name).startsWith(key(model).split(' ')[0]! + ' ');
    if (key(canonicalName) !== key(canonicalDisplay) && !scopedShortCard) {
      ambiguities.push(`trims[${i}]: trimName=${name}; displayName=${display}`);
      continue;
    }
    const yearText =
      typeof trim.modelYear === 'string' || typeof trim.modelYear === 'number'
        ? String(trim.modelYear)
        : typeof vehicle.modelYear === 'string' || typeof vehicle.modelYear === 'number'
          ? String(vehicle.modelYear)
          : '';
    const observed = [...new Set([...years(yearText), ...years(title), ...years(name)])].sort();
    const version = stripYear(canonicalName);
    if (!version || key(version) === key(model)) {
      ambiguities.push(`trims[${i}]: no distinct version`);
      continue;
    }
    variants.push({
      model,
      version,
      modelYear: observed.length === 1 ? observed[0]! : null,
      yearObservations: observed,
      locator: `FMC.context.vehicle.trims[${i}] + visible headline${cardProvesShortName ? '/modelName' : ''}`,
      evidence:
        `${model} | ${name}; displayName=${display}; modelYear=${yearText || '(absent)'}`.slice(
          0,
          700,
        ),
    });
  }
  return result(
    ambiguities.length ? 'AMBIGUOUS' : variants.length ? 'VERIFIED' : 'NO_IDENTITY',
    ambiguities.length ? 'VARIANT_LABEL_CONFLICT' : 'LITERAL_MODEL_AND_VERSION',
    model,
    variants,
    ambiguities,
  );
}

export function classifiedSourceFingerprint(sources: readonly ClassifiedBrandSource[]): string {
  // Audit hashes remain in receipts; UI nonces/timestamps cannot create more work for identical identities.
  return createHash('sha256')
    .update(
      canonicalAgentJson(
        sources
          .map((s) => ({
            url: s.url,
            type: s.sourceType,
            status: s.status,
            reason: s.reason,
            model: s.model,
            variants: s.variants
              .map((v) => ({
                model: v.model,
                version: v.version,
                modelYear: v.modelYear,
                yearObservations: v.yearObservations,
                evidence: v.evidence,
              }))
              .sort((a, b) => canonicalAgentJson(a).localeCompare(canonicalAgentJson(b))),
            ambiguities: s.ambiguities.map((a) => a.replace(/trims\[\d+\]/gu, 'trims[]')).sort(),
          }))
          .sort((a, b) => a.url.localeCompare(b.url)),
      ),
    )
    .digest('hex');
}

export type ClassifiedMmvAction = Readonly<{
  kind: 'REUSE' | 'CREATE' | 'AMBIGUOUS';
  mmvId: string | null;
  candidateMmvIds: readonly string[];
  identityKey: string;
  sourceUrl: string;
  sourceSha256: string;
  sourceSnapshotId: string;
  variant: ClassifiedVariant;
  reason: string;
}>;

export function reconcileClassifiedMmvSources(
  sources: readonly ClassifiedBrandSource[],
  mmvs: readonly CanonicalMmv[],
): readonly ClassifiedMmvAction[] {
  const actions: ClassifiedMmvAction[] = [];
  for (const source of sources)
    for (const variant of source.variants) {
      if (
        !source.sha256 ||
        !source.snapshotId ||
        !['VERIFIED', 'AMBIGUOUS'].includes(source.status)
      )
        continue;
      const scoped = mmvs.filter(
        (m) =>
          m.market === 'BR' &&
          m.status === 'ACTIVE' &&
          key(m.brand) === 'ford' &&
          key(m.model) === key(variant.model),
      );
      const exact = scoped.filter(
        (m) => key(m.officialVersionLabel ?? '') === key(variant.version),
      );
      // A richer label is not proof of a new trim when the prior canonical label is incomplete.
      const related = scoped.filter((m) => {
        const a = key(m.officialVersionLabel ?? ''),
          b = key(variant.version);
        return (
          a &&
          (a.startsWith(b + ' ') ||
            b.startsWith(a + ' ') ||
            (a.split(' ')[0] === b.split(' ')[0] &&
              /\b\d[.,]\d\b/u.exec(a)?.[0] === /\b\d[.,]\d\b/u.exec(b)?.[0]))
        );
      });
      const kind =
        exact.length === 1 ? 'REUSE' : exact.length || related.length ? 'AMBIGUOUS' : 'CREATE';
      const identityKey =
        exact.length === 1
          ? exact[0]!.identityKey
          : JSON.stringify([
              'mmv-current:v2',
              'ford',
              key(variant.model),
              key(variant.version),
              null,
            ]);
      if (actions.some((a) => a.identityKey === identityKey && a.kind === kind)) continue;
      actions.push({
        kind,
        mmvId: exact.length === 1 ? exact[0]!.id : null,
        candidateMmvIds: (exact.length ? exact : related).map((m) => m.id).sort(),
        identityKey,
        sourceUrl: source.url,
        sourceSha256: source.sha256,
        sourceSnapshotId: source.snapshotId,
        variant,
        reason:
          kind === 'REUSE'
            ? 'EXACT_CANONICAL_IDENTITY'
            : kind === 'CREATE'
              ? 'OFFICIAL_LITERAL_NEW_VARIANT'
              : 'CANONICAL_DESCRIPTOR_AMBIGUITY',
      });
    }
  return actions;
}
