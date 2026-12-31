import { createHash } from 'node:crypto';

export const SOURCE_SEMANTIC_VALIDATION = 'SOURCE_SEMANTIC_VALIDATION_V1' as const;
export type SourceSectionRole =
  'MAIN' | 'REFERENCE' | 'HISTORICAL' | 'COMMERCIAL_TERMS' | 'FOOTER' | 'UNSCOPED';
export interface SourceSection {
  readonly id: string;
  readonly role: SourceSectionRole;
  readonly text: string;
  readonly digest: string;
  readonly heading: string | null;
  readonly scopeId?: string;
  readonly scopeText?: string;
}
export interface SourceSemanticEvidence {
  readonly version: typeof SOURCE_SEMANTIC_VALIDATION;
  readonly sectionId: string;
  readonly role: SourceSectionRole;
  readonly context: string;
  readonly contextDigest: string;
  readonly pageHeading: string | null;
  readonly publishedAt: string | null;
  readonly sourceType: string;
  readonly observedAt: string | null;
}
export interface SourceApplicability {
  readonly eligibleForNewIdentity: boolean;
  readonly reason: string;
  readonly temporalStatus: 'CURRENT' | 'HISTORICAL' | 'EXPIRED' | 'FUTURE' | 'UNKNOWN';
  readonly validUntil: string | null;
  readonly modelYears: readonly number[];
  readonly launchAnnouncement: boolean;
}
export const semanticTextKey = (s: string) =>
  s
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/gu, '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
export const semanticDigest = (s: string) => createHash('sha256').update(s).digest('hex');
export function semanticPlainText(html: string): string {
  return html
    .replace(/<(script|style|svg|noscript)\b[^>]*>[\s\S]*?<\/\1>/giu, ' ')
    .replace(/<!--[\s\S]*?-->/gu, ' ')
    .replace(/<[^>]+>/gu, ' ')
    .replace(/&#(?:x([\da-f]+)|(\d+));/giu, (_, h: string, d: string) => {
      const n = Number.parseInt(h ?? d, h ? 16 : 10);
      return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : ' ';
    })
    .replace(/&nbsp;/giu, ' ')
    .replace(/&amp;/giu, '&')
    .replace(/&quot;/giu, '"')
    .replace(/&#39;/giu, "'")
    .replace(/\s+/gu, ' ')
    .trim();
}
/** Bounded inert tokenization: do not execute markup or flatten semantic section boundaries. */
export function segmentOfficialSource(html: string): {
  sections: readonly SourceSection[];
  pageHeading: string | null;
  publishedAt: string | null;
} {
  type Node = {
    tag: string;
    role: SourceSectionRole;
    parts: string[];
    id: string;
    heading: boolean;
    scope?: Node;
    scopeParts?: string[];
    scopeLength?: number;
    scopeText?: string;
  };
  const clean = html
    .replace(/<(script|style|svg|noscript)\b[^>]*>[\s\S]*?<\/\1>/giu, ' ')
    .replace(/<!--[\s\S]*?-->/gu, ' ');
  const root: Node = { tag: 'body', role: 'UNSCOPED', parts: [], id: 'section:0', heading: false },
    stack: Node[] = [root],
    nodes: Node[] = [root];
  const blocks = new Set([
    'main',
    'article',
    'section',
    'div',
    'p',
    'li',
    'td',
    'th',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'footer',
    'header',
    'nav',
    'aside',
  ]);
  let pageHeading: string | null = null;
  for (const token of clean.matchAll(/<\/?[a-z][^>]*>|[^<]+/giu)) {
    const text = token[0];
    if (!text.startsWith('<')) {
      stack.at(-1)!.parts.push(text);
      if (stack.at(-1)!.role !== 'FOOTER')
        for (const ancestor of stack)
          if (ancestor.scopeParts) {
            ancestor.scopeLength = (ancestor.scopeLength ?? 0) + text.length;
            if (ancestor.scopeLength <= 8000) ancestor.scopeParts.push(text);
          }
      continue;
    }
    const close = /^<\/([a-z\d]+)/iu.exec(text);
    if (close) {
      for (let i = stack.length - 1; i > 0; i--)
        if (stack[i]!.tag === close[1]!.toLowerCase()) {
          stack.splice(i);
          break;
        }
      continue;
    }
    const tag = /^<([a-z\d]+)/iu.exec(text)?.[1]?.toLowerCase();
    if (!tag || !blocks.has(tag)) continue;
    const parent = stack.at(-1)!;
    const attributes = semanticTextKey(text.replace(/data-[\w-]+=(?:"[^"]*"|'[^']*')/giu, ''));
    let role = parent.role;
    if (
      ['footer', 'header', 'nav', 'aside'].includes(tag) ||
      /\b(?:footer|rodape|contentinfo|navigation|cookie|menu)\b/u.test(attributes)
    )
      role = 'FOOTER';
    else if (role !== 'FOOTER') {
      if (
        /\b(?:archive|archived|historico|historical|descontinuado|anteriores)\b/u.test(attributes)
      )
        role = 'HISTORICAL';
      else if (/\b(?:related|reference|referencias|recomendados|relacionados)\b/u.test(attributes))
        role = 'REFERENCE';
      else if (/\b(?:legal|disclaimer|terms|condicoes|regulamento|financing)\b/u.test(attributes))
        role = 'COMMERCIAL_TERMS';
      else if ((tag === 'main' || tag === 'article') && role === 'UNSCOPED') role = 'MAIN';
    }
    const node: Node = {
      tag,
      role,
      parts: [],
      id: 'section:' + nodes.length,
      heading: /^h[1-6]$/u.test(tag),
      scope: parent.scope,
    };
    if (tag === 'article' || tag === 'section' || /\btabpanel\b/u.test(attributes)) {
      node.scope = node;
      node.scopeParts = [];
      node.scopeLength = 0;
    }
    nodes.push(node);
    stack.push(node);
    if (stack.length > 128) return { sections: [], pageHeading: null, publishedAt: null };
    if (nodes.length > 30000) break;
  }
  const sections: SourceSection[] = [];
  for (const n of nodes) {
    const text = semanticPlainText(n.parts.join(' '));
    if (!text) continue;
    if (n.tag === 'h1' && n.role !== 'FOOTER' && !pageHeading) pageHeading = text;
    let role = n.role;
    const normalized = semanticTextKey(text);
    if (
      role !== 'FOOTER' &&
      /\b(?:condicoes de elegibilidade|custo efetivo total|propostas estarao sujeitas|apolice de seguro|valores e promocoes validos)\b/u.test(
        normalized,
      )
    )
      role = 'COMMERCIAL_TERMS';
    if (role === 'UNSCOPED' && n.heading) role = 'MAIN';
    sections.push({
      id: n.id,
      role,
      text,
      digest: semanticDigest(text),
      heading: n.heading ? text : null,
      ...(n.scope?.scopeParts
        ? {
            scopeId: n.scope.id,
            scopeText:
              (n.scope.scopeLength ?? 0) <= 8000
                ? (n.scope.scopeText ??= semanticPlainText(n.scope.scopeParts.join(' ')))
                : undefined,
          }
        : {}),
    });
  }
  const published =
    /<meta\b[^>]*(?:property|name)=["'](?:article:published_time|datePublished|date)["'][^>]*content=["']([^"']+)["']/iu.exec(
      html,
    )?.[1] ??
    /<time\b[^>]*datetime=["']([^"']+)["']/iu.exec(html)?.[1] ??
    null;
  const publishedAt =
    published && Number.isFinite(Date.parse(published)) ? new Date(published).toISOString() : null;
  return { sections, pageHeading, publishedAt };
}
function dateISO(d: string, m: string, y: string): string | null {
  const value = y + '-' + m.padStart(2, '0') + '-' + d.padStart(2, '0');
  const n = Date.parse(value + 'T00:00:00Z');
  return Number.isFinite(n) && new Date(n).toISOString().startsWith(value) ? value : null;
}
export function assessSourceApplicability(input: {
  context: string;
  model: string;
  version: string;
  evaluatedAt: string;
  evidence?: SourceSemanticEvidence | null;
}): SourceApplicability {
  const now = Date.parse(input.evaluatedAt);
  if (!Number.isFinite(now)) throw Error('SOURCE_SEMANTIC_TIME_REQUIRED');
  const e = input.evidence,
    context = input.context,
    k = semanticTextKey(context),
    year = new Date(now).getUTCFullYear();
  const years = [
    ...context.matchAll(
      /\b(?:MY\s*|modelo\s+|ano\s*\/\s*modelo\s*)(20\d{2})(?:\s*\/\s*(20\d{2}))?/giu,
    ),
  ].flatMap((m) => (m[2] ? [Number(m[1]), Number(m[2])] : [Number(m[1])]));
  const endMatches = [
    ...context.matchAll(
      /(?:v[aá]lid[oa]s?\s+at[eé]|vig[eê]ncia\s+at[eé]|encerr[ao]u?\s+em|entre\b[^.]{0,90}?\be)\s*(?:os?\s+dias?\s*)?(\d{1,2})\/(\d{1,2})\/(20\d{2})/giu,
    ),
  ];
  const ends = endMatches
    .map((m) => dateISO(m[1]!, m[2]!, m[3]!))
    .filter((d): d is string => d !== null)
    .sort();
  const validUntil = ends[0] ?? null;
  const launchAnnouncement =
    /\b(?:lanca|lancamento|estreia|apresenta|nova versao|novo modelo|retorna|relancamento)\b/u.test(
      k,
    );
  const result = (
    eligibleForNewIdentity: boolean,
    reason: string,
    temporalStatus: SourceApplicability['temporalStatus'],
  ): SourceApplicability => ({
    eligibleForNewIdentity,
    reason,
    temporalStatus,
    validUntil,
    modelYears: [...new Set(years)].sort(),
    launchAnnouncement,
  });
  if (ends.length !== endMatches.length) return result(false, 'INVALID_EVIDENCE_DATE', 'UNKNOWN');
  if (validUntil && Date.parse(validUntil + 'T23:59:59.999-03:00') < now)
    return result(false, 'EXPIRED_COMMERCIAL_CONDITIONS', 'EXPIRED');
  if (years.length && Math.max(...years) < year)
    return result(false, 'HISTORICAL_MODEL_YEAR_ONLY', 'HISTORICAL');
  if (
    /\b(?:historico|historical|descontinuad[oa]|foi lancad[oa]|era oferecid[oa]|oferecid[oa] em 20\d{2})\b/u.test(
      k,
    )
  )
    return result(false, 'HISTORICAL_MENTION_ONLY', 'HISTORICAL');
  if (
    !e ||
    e.version !== SOURCE_SEMANTIC_VALIDATION ||
    e.context !== context ||
    e.contextDigest !== semanticDigest(context)
  )
    return result(false, 'PRIMARY_SCOPE_NOT_VERIFIED', 'UNKNOWN');
  if (e.role !== 'MAIN') return result(false, 'NON_PRIMARY_' + e.role, 'UNKNOWN');
  if (!(' ' + k + ' ').includes(' ' + semanticTextKey(input.model + ' ' + input.version) + ' '))
    return result(false, 'IDENTITY_NOT_LITERAL_IN_SECTION', 'UNKNOWN');
  if (
    e.pageHeading &&
    e.sourceType === 'MODEL_PAGE' &&
    !(' ' + semanticTextKey(e.pageHeading) + ' ').includes(' ' + semanticTextKey(input.model) + ' ')
  )
    return result(false, 'CROSS_MODEL_REFERENCE', 'UNKNOWN');
  if (e.publishedAt && e.sourceType === 'MEDIA_CENTER') {
    const t = Date.parse(e.publishedAt);
    if (!Number.isFinite(t)) return result(false, 'INVALID_SEMANTIC_EVIDENCE', 'UNKNOWN');
    if (t > now) return result(false, 'ANNOUNCEMENT_NOT_YET_EFFECTIVE', 'FUTURE');
    if (now - t > 366 * 86400000) return result(false, 'HISTORICAL_PUBLICATION', 'HISTORICAL');
  }
  if (e.sourceType === 'MEDIA_CENTER' && (!launchAnnouncement || !e.publishedAt))
    return result(false, 'CURRENT_LAUNCH_NOT_PROVEN', 'UNKNOWN');
  return result(
    true,
    launchAnnouncement ? 'CURRENT_LAUNCH_ANNOUNCEMENT' : 'CURRENT_PRIMARY_COMMERCIAL_IDENTITY',
    'CURRENT',
  );
}

export interface CommercialIdentityHistory {
  readonly id: string;
  readonly model: string;
  readonly version: string;
  readonly active: boolean;
  readonly source: 'MMV' | 'PRODUCT';
  readonly modelYear: number | null;
}
export function assessSourceVehicle(
  document: { text: string },
  vehicle: {
    model: string;
    version: string;
    locator: string;
    excerpt: string;
    semanticEvidence?: SourceSemanticEvidence;
  },
  evaluatedAt: string,
): SourceApplicability {
  const e = vehicle.semanticEvidence;
  let context = e?.context;
  if (!context) {
    const literal = (vehicle.model + ' ' + vehicle.version).toLowerCase();
    const offset = Number(/:(\d+)$/u.exec(vehicle.locator)?.[1]);
    const i =
      Number.isSafeInteger(offset) && offset >= 0 && offset < document.text.length
        ? offset
        : document.text.toLowerCase().indexOf(literal);
    context = i >= 0 ? document.text.slice(Math.max(0, i - 800), i + 1200) : vehicle.excerpt;
  }
  return assessSourceApplicability({
    context,
    model: vehicle.model,
    version: vehicle.version,
    evaluatedAt,
    evidence: e,
  });
}
export function reconcileSourceIdentity(
  model: string,
  version: string,
  history: readonly CommercialIdentityHistory[],
) {
  const exact = history.filter(
    (h) =>
      semanticTextKey(h.model) === semanticTextKey(model) &&
      semanticTextKey(h.version) === semanticTextKey(version),
  );
  return {
    state: exact.some((h) => h.active)
      ? 'KNOWN_CURRENT'
      : exact.length
        ? 'KNOWN_HISTORICAL'
        : 'UNSEEN',
    references: exact,
  } as const;
}
