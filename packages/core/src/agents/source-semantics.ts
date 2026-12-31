import { createHash } from 'node:crypto';
import {
  segmentOfficialSource,
  semanticTextKey,
  semanticDigest,
  SOURCE_SEMANTIC_VALIDATION,
  assessSourceApplicability,
  type SourceSemanticEvidence,
  type SourceSection,
} from './source-semantic-validation';

export const SOURCE_SEMANTICS_REVISION = '28G.1';
export type SourceVehicle = Readonly<{
  model: string;
  version: string;
  modelYear: number | null;
  locator: string;
  excerpt: string;
  semanticEvidence?: SourceSemanticEvidence;
  rows?: readonly (readonly [string, string])[];
  offer?: Readonly<{ amount: number; terms: string }>;
}>;
export type SourceDocument = Readonly<{
  revision: typeof SOURCE_SEMANTICS_REVISION;
  text: string;
  vehicles: readonly SourceVehicle[];
  fingerprint: string;
  validationVersion?: typeof SOURCE_SEMANTIC_VALIDATION;
  sections?: readonly SourceSection[];
}>;
export type SourceDecision = Readonly<{
  state: 'BASELINE' | 'RELEVANT' | 'IRRELEVANT' | 'UNKNOWN';
  reason: string;
}>;

export function sourceText(html: string): string {
  return html
    .replace(/<(script|style|svg|noscript|header|footer|nav)\b[^>]*>[\s\S]*?<\/\1>/giu, ' ')
    .replace(/<!--[\s\S]*?-->/gu, ' ')
    .replace(/<[^>]+>/gu, ' ')
    .replace(/&#(?:x([\da-f]+)|(\d+));/giu, (_, hex: string, dec: string) => {
      const n = Number.parseInt(hex ?? dec, hex ? 16 : 10);
      return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : ' ';
    })
    .replace(/&nbsp;|&#160;/giu, ' ')
    .replace(/&amp;/giu, '&')
    .replace(/&quot;/giu, '"')
    .replace(/&#39;/giu, "'")
    .replace(/\s+/gu, ' ')
    .trim();
}
const digest = (text: string) => createHash('sha256').update(text).digest('hex');
const key = (text: string) =>
  sourceText(text)
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/gu, '')
    .toLowerCase();

/** Follow at most two model-directed articles beneath an approved media root. */
export function officialVersionArticleLinks(
  html: string,
  rootUrl: string,
  model: string,
): readonly string[] {
  const root = new URL(rootUrl),
    urls = new Set<string>();
  const modelKey = key(model).replace(/\s+/g, ' ');
  if (root.protocol !== 'https:' || root.username || root.password) return [];
  for (const link of html.matchAll(/<a\b[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/giu)) {
    const label = key(link[2]!);
    if (!label.includes(modelKey) || !/(?:bev|phev|reev)\d{2,3}|nova\s+vers[aã]o/iu.test(label))
      continue;
    try {
      const url = new URL(link[1]!, root);
      if (
        url.origin === root.origin &&
        !url.username &&
        !url.password &&
        !url.search &&
        !url.hash &&
        url.pathname.startsWith(root.pathname.replace(/\/$/, '') + '/news/') &&
        /^[\w/-]+$/.test(url.pathname)
      )
        urls.add(url.href);
    } catch {
      continue;
    }
    if (urls.size === 2) break;
  }
  return [...urls];
}

/** Bind labeled columns and the advertised price to the same literal version. */
function versionDetails(html: string, vehicle: SourceVehicle): SourceVehicle {
  const trim = key(vehicle.version);
  const model = key(vehicle.model).split(' ').at(-1);
  const headers = [
    ...html.matchAll(/<button\b[^>]*data-col="([^"]+)"[^>]*>([\s\S]*?)<\/button>/giu),
  ];
  const matching = headers.filter((h) => key(h[1]!) === trim);
  if (matching.length !== 1 || key(matching[0]![2]!) !== model + ' ' + trim) return vehicle;
  const rows: [string, string][] = [];
  for (const row of html.matchAll(/<div\b[^>]*role="row"[^>]*>([\s\S]*?)<\/div>/giu)) {
    const label = sourceText(/<span role="rowheader">([^<]+)<\/span>/iu.exec(row[1]!)?.[1] ?? '');
    const cells = [
      ...row[1]!.matchAll(
        /<span role="cell" data-col="([^"]+)" data-rotulo="([^"]+)"[^>]*>([\s\S]*?)(?=<span role="cell"|$)/giu,
      ),
    ].filter((c) => key(c[1]!) === trim && key(c[2]!) === trim);
    if (label && cells.length === 1 && rows.length < 350)
      rows.push([label, sourceText(cells[0]![3]!).slice(0, 160)]);
  }
  const sections = [
    ...html.matchAll(/<article\b[^>]*data-versao-painel="([^"]+)"[^>]*>([\s\S]*?)<\/article>/giu),
  ].filter((a) => key(a[1]!) === trim);
  const section = sections.length === 1 ? sections[0]![2]! : '';
  const literal = sourceText(section);
  const price = [...section.matchAll(/data-preco="([1-9]\d{4,6})"/gu)];
  const offer = /R\$ *(\d{2,3}\.\d{3}) *\* *(\*?Válido até \d{2}\/\d{2}\/\d{4}[^.]*\.)/iu.exec(
    literal,
  );
  const evidence =
    price.length === 1 &&
    offer &&
    offer[1]!.replace('.', '') === price[0]![1] &&
    vehicle.excerpt.endsWith('R$ ' + offer[1]) &&
    key(literal).startsWith(key(vehicle.model + ' ' + vehicle.version) + ' ') &&
    !/bônus|a partir de|desconto|financiamento|parcelas/iu.test(literal)
      ? { amount: Number(price[0]![1]), terms: offer[2]! }
      : undefined;
  return { ...vehicle, rows, ...(evidence ? { offer: evidence } : {}) };
}

/** Literal source data only. No script execution, model calls or inferred model years. */
export function extractSourceDocument(input: {
  html: string;
  brand: string;
  url: string;
  sourceType: string;
  knownModels?: readonly string[];
  observedAt?: string;
}): SourceDocument | null {
  if (Buffer.byteLength(input.html) > 3_000_000) return null;
  const region =
    /<main\b[^>]*>([\s\S]*?)<\/main>/iu.exec(input.html)?.[1] ??
    /<article\b[^>]*>([\s\S]*?)<\/article>/iu.exec(input.html)?.[1] ??
    input.html;
  const text = sourceText(region);
  const segmented = segmentOfficialSource(input.html);
  if (!text || text.length > 300_000) return null;
  const vehicles: SourceVehicle[] = [];
  const url = new URL(input.url);
  // A news lead can wake an approved manufacturer page. Only a literal,
  // adjacent model/version pair is evidence; dates in prose are never MY.
  if (input.sourceType === 'MODEL_PAGE' || input.sourceType === 'MEDIA_CENTER') {
    for (const model of input.knownModels ?? []) {
      const escaped = model.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/\s+/g, '\\s+');
      const literal = new RegExp(
        '(?:^|[^\\p{L}\\p{N}])(' + escaped + ')\\s+((?:BEV|PHEV|REEV)\\d{2,3})(?![\\p{L}\\p{N}])',
        'giu',
      );
      for (const match of text.matchAll(literal))
        vehicles.push({
          model,
          version: match[2]!.toUpperCase(),
          modelYear: null,
          locator: 'literal-electric-version:' + match.index,
          excerpt: match[0].trim(),
        });
    }
  }
  // Only explicit trim/price headings on the manufacturer's own vehicle page.
  const baic = /^\/veiculos\/arcfox-(t[15])\/?$/iu.exec(url.pathname);
  if (
    baic &&
    key(input.brand) === 'baic' &&
    url.origin === 'https://www.baicauto.com.br' &&
    input.sourceType === 'MODEL_PAGE'
  ) {
    const series = baic[1]!.toUpperCase();
    if (new RegExp('arcfox\\s+' + series + '\\b', 'iu').test(text)) {
      for (const match of text.matchAll(
        /\b(T[15])\s+(PRO|MAX)\s*\*?\s*R\$\s*\d{2,3}\.\d{3}(?:,\d{2})?(?!\d)/giu,
      )) {
        if (match[1]!.toUpperCase() !== series) continue;
        vehicles.push({
          model: 'Arcfox ' + series,
          version: match[2]!.toUpperCase(),
          modelYear: null,
          locator: 'price-heading:' + match.index,
          excerpt: match[0],
        });
      }
    }
  }
  if (
    key(input.brand) === 'kia' &&
    /(^|\.)kia\.com\.br$/iu.test(url.hostname) &&
    input.sourceType === 'MODEL_PAGE'
  ) {
    const tabs = [
      ...input.html.matchAll(
        /<a\b[^>]*href=["']#([^"']+)["'][^>]*role=["']tab["'][^>]*>([\s\S]*?)<\/a>/giu,
      ),
    ];
    for (const tab of tabs) {
      const escaped = tab[1]!.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');
      const start = new RegExp(
        `<div\\b[^>]*role=["']tabpanel["'][^>]*id=["']${escaped}["'][^>]*>`,
        'iu',
      ).exec(input.html);
      if (!start) continue;
      const section = input.html
        .slice(start.index + start[0].length)
        .split(/<div\b[^>]*role=["']tabpanel["']/iu)[0]!;
      const heading = sourceText(
        /<h2\b[^>]*class=["']versao-name["'][^>]*>([\s\S]*?)<\/h2>/iu.exec(section)?.[1] ?? '',
      );
      const version = sourceText(tab[2]!);
      const hero = [...input.html.matchAll(/<h[1-3]\b[^>]*>([\s\S]*?)<\/h[1-3]>/giu)]
        .map((m) => sourceText(m[1]!))
        .find((t) => /^Kia\s+/u.test(t) && key(heading).startsWith(key(t.replace(/^Kia\s+/u, ''))));
      const model = hero?.replace(/^Kia\s+/u, '').trim();
      if (
        !model ||
        !version ||
        !(key(heading) === key(version) || key(heading).endsWith(' ' + key(version))) ||
        model.length > 100 ||
        version.length > 150
      )
        continue;
      const dated = /Ano\s+(20\d{2}),\s*Modelo\s+(20\d{2})/iu.exec(sourceText(section));
      vehicles.push({
        model,
        version,
        modelYear: dated ? Number(dated[2]) : null,
        locator: `tabpanel:${tab[1]}`,
        excerpt: sourceText(section).slice(0, 2000),
      });
    }
  }
  // Schema.org Vehicle/Car: require explicit brand, model and trim; Product names alone are not MMVs.
  for (const script of input.html.matchAll(
    /<script\b[^>]*type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/giu,
  )) {
    let parsed: unknown;
    try {
      parsed = JSON.parse(script[1]!);
    } catch {
      continue;
    }
    const objects = Array.isArray(parsed) ? parsed : [parsed];
    for (const obj of objects.flatMap((p) =>
      p && typeof p === 'object' && '@graph' in p && Array.isArray(p['@graph']) ? p['@graph'] : [p],
    )) {
      if (!obj || !['Vehicle', 'Car'].includes(obj['@type'])) continue;
      const brand = typeof obj.brand === 'string' ? obj.brand : obj.brand?.name;
      if (
        typeof brand !== 'string' ||
        key(brand) !== key(input.brand) ||
        typeof obj.model !== 'string' ||
        typeof obj.vehicleConfiguration !== 'string'
      )
        continue;
      const model = sourceText(obj.model),
        version = sourceText(obj.vehicleConfiguration);
      if (
        !model ||
        !version ||
        model.length > 100 ||
        version.length > 150 ||
        !key(text).includes(key(model)) ||
        !key(text).includes(key(version))
      )
        continue;
      vehicles.push({
        model,
        version,
        modelYear: /^20\d{2}$/u.test(String(obj.vehicleModelDate))
          ? Number(obj.vehicleModelDate)
          : null,
        locator: 'schema.org/Vehicle',
        excerpt: `${brand} ${model} ${version}`,
      });
    }
  }
  const unique = [
    ...new Map(
      vehicles.map((v) => [JSON.stringify([v.model, v.version, v.modelYear]), v]),
    ).values(),
  ];
  const scoped = unique.map((vehicle) => {
    const needle = ' ' + semanticTextKey(vehicle.model + ' ' + vehicle.version) + ' ';
    const candidates = segmented.sections.filter((s) =>
      (' ' + semanticTextKey(s.text) + ' ').includes(needle),
    );
    const contexts = candidates.map((s) => {
      const scopeKey = ' ' + semanticTextKey(s.scopeText ?? '') + ' ';
      const competing = unique.some(
        (other) =>
          other !== vehicle &&
          semanticTextKey(other.model + ' ' + other.version) !==
            semanticTextKey(vehicle.model + ' ' + vehicle.version) &&
          scopeKey.includes(' ' + semanticTextKey(other.model + ' ' + other.version) + ' '),
      );
      const unboundTemporal =
        competing &&
        /\b(?:MY\s*20\d{2}|modelo\s+20\d{2}|v[aá]lid[oa]s?\s+at[eé])|\d{2}\/\d{2}\/20\d{2}/iu.test(
          s.scopeText ?? '',
        );
      const scopedText = s.scopeText && !competing ? s.scopeText : s.text;
      const explicitYears = [
        ...new Set(
          unique
            .filter(
              (other) =>
                semanticTextKey(other.model + ' ' + other.version) ===
                  semanticTextKey(vehicle.model + ' ' + vehicle.version) &&
                other.modelYear !== null,
            )
            .map((other) => other.modelYear!),
        ),
      ].sort();
      const visibleYears = [
        ...scopedText.matchAll(/\b(?:MY\s*|modelo\s+)(20\d{2})(?:\s*\/\s*(20\d{2}))?/giu),
      ].flatMap((m) => (m[2] ? [Number(m[1]), Number(m[2])] : [Number(m[1])]));
      const conflictingYears =
        visibleYears.length > 0 && explicitYears.some((year) => !visibleYears.includes(year));
      const context = explicitYears.length
        ? `${scopedText} [explicit source model year: ${explicitYears.map((year) => 'MY' + year).join(', ')}]`
        : scopedText;
      const headingMatches =
        segmented.pageHeading &&
        (' ' + semanticTextKey(segmented.pageHeading) + ' ').includes(
          ' ' + semanticTextKey(vehicle.model) + ' ',
        );
      const evidence: SourceSemanticEvidence = {
        version: SOURCE_SEMANTIC_VALIDATION,
        sectionId: scopedText === s.scopeText ? s.scopeId! : s.id,
        role:
          unboundTemporal || conflictingYears
            ? 'UNSCOPED'
            : s.role === 'UNSCOPED' && headingMatches
              ? 'MAIN'
              : s.role,
        context,
        contextDigest: semanticDigest(context),
        pageHeading: segmented.pageHeading,
        publishedAt: segmented.publishedAt,
        sourceType: input.sourceType,
        observedAt: input.observedAt ?? null,
      };
      return evidence;
    });
    const selected =
      contexts.find((e) =>
        input.observedAt
          ? assessSourceApplicability({
              context: e.context,
              model: vehicle.model,
              version: vehicle.version,
              evaluatedAt: input.observedAt,
              evidence: e,
            }).eligibleForNewIdentity
          : e.role === 'MAIN',
      ) ?? contexts[0];
    const semanticEvidence: SourceSemanticEvidence = selected ?? {
      version: SOURCE_SEMANTIC_VALIDATION,
      sectionId: 'unverified',
      role: 'UNSCOPED',
      context: vehicle.excerpt,
      contextDigest: semanticDigest(vehicle.excerpt),
      pageHeading: segmented.pageHeading,
      publishedAt: segmented.publishedAt,
      sourceType: input.sourceType,
      observedAt: input.observedAt ?? null,
    };
    return { ...versionDetails(region, vehicle), semanticEvidence };
  });
  return {
    revision: SOURCE_SEMANTICS_REVISION,
    text,
    vehicles: scoped,
    validationVersion: SOURCE_SEMANTIC_VALIDATION,
    sections: segmented.sections.map(({ scopeText, ...section }) => {
      void scopeText;
      return section;
    }),
    fingerprint: digest(
      JSON.stringify([
        SOURCE_SEMANTICS_REVISION,
        SOURCE_SEMANTIC_VALIDATION,
        text,
        scoped.map((v) => [
          v.model,
          v.version,
          v.modelYear,
          v.semanticEvidence.contextDigest,
          v.semanticEvidence.role,
        ]),
      ]),
    ),
  };
}

/** Unknown is an explicit dependency, never an assertion of commercial relevance. */
export function classifySourceChange(input: {
  changeType: string;
  sourceType: string;
  previous: SourceDocument | null;
  current: SourceDocument | null;
}): SourceDecision {
  if (input.changeType === 'FIRST_OBSERVATION')
    return input.current?.vehicles.length
      ? { state: 'RELEVANT', reason: 'NEW_OFFICIAL_LITERAL_IDENTITY_EVIDENCE' }
      : { state: 'BASELINE', reason: 'FIRST_OBSERVATION_BASELINE' };
  if (!input.current || !input.previous)
    return { state: 'UNKNOWN', reason: 'HISTORICAL_CONTENT_UNAVAILABLE' };
  if (input.current.revision !== input.previous.revision)
    return { state: 'UNKNOWN', reason: 'SEMANTIC_REVISION_CHANGED' };
  if (
    JSON.stringify(input.previous.vehicles.map((v) => [v.model, v.version, v.modelYear])) !==
      JSON.stringify(input.current.vehicles.map((v) => [v.model, v.version, v.modelYear])) &&
    input.current.vehicles.length &&
    input.current.text === input.previous.text
  )
    return { state: 'RELEVANT', reason: 'OFFICIAL_LITERAL_IDENTITIES_CHANGED' };
  if (
    input.current.fingerprint === input.previous.fingerprint ||
    input.current.text === input.previous.text
  )
    return { state: 'IRRELEVANT', reason: 'IDENTICAL_SEMANTIC_CONTENT' };
  const before = input.previous.text.split(/(?<=[.!?])\s+/u),
    after = input.current.text.split(/(?<=[.!?])\s+/u);
  const changed = [
    ...before.filter((s) => !after.includes(s)),
    ...after.filter((s) => !before.includes(s)),
  ];
  const automotive =
    /\b(?:motor|vers[aã]o|modelo|equipamento|airbag|pre[cç]o|pot[eê]ncia|autonomia|lan[cç]amento)\b|R\$|\b\d+\s*(?:cv|kwh|km|nm)\b/iu;
  if (
    input.sourceType === 'MEDIA_CENTER' &&
    changed.length &&
    changed.every(
      (s) => /campanha|publicit|filme|patroc[ií]nio|festival/iu.test(s) && !automotive.test(s),
    )
  )
    return { state: 'IRRELEVANT', reason: 'EDITORIAL_ONLY_NO_AUTOMOTIVE_CHANGE' };
  if (
    ['MODEL_PAGE', 'CONFIGURATOR', 'TECHNICAL_SHEET'].includes(input.sourceType) &&
    input.current.vehicles.length &&
    changed.some((s) => automotive.test(s))
  )
    return { state: 'RELEVANT', reason: 'OFFICIAL_AUTOMOTIVE_CONTENT_CHANGED' };
  if (
    JSON.stringify(input.previous.vehicles.map((v) => [v.model, v.version, v.modelYear])) !==
      JSON.stringify(input.current.vehicles.map((v) => [v.model, v.version, v.modelYear])) &&
    input.current.vehicles.length
  )
    return { state: 'RELEVANT', reason: 'OFFICIAL_LITERAL_IDENTITIES_CHANGED' };
  return { state: 'UNKNOWN', reason: 'SEMANTIC_INTERPRETATION_REQUIRED' };
}
