import { createHash } from 'node:crypto';

export type CommercialPriceKind =
  | 'MSRP'
  | 'PROMOTIONAL'
  | 'STARTING_AT'
  | 'FINANCING'
  | 'INSTALLMENT'
  | 'BONUS'
  | 'TRADE_IN'
  | 'FIPE'
  | 'ACCESSORY'
  | 'SUBSCRIPTION'
  | 'DEPOSIT'
  | 'UNCLASSIFIED';
export type CommercialEvidence = Readonly<{
  fingerprint: string;
  sourceUrl: string;
  capturedAt: string;
  locator: string;
  method: 'HTML' | 'JSON_LD' | 'EMBEDDED_JSON' | 'PUBLIC_JSON' | 'PDF' | 'RENDERED';
  amount: string;
  currency: 'BRL';
  kind: CommercialPriceKind;
  identityText: string;
  versionHint: string | null;
  excerpt: string;
  conditions: string;
  modelYear: number | null;
  validFrom: string | null;
  validTo: string | null;
  confidence: number;
  conflicts: readonly string[];
}>;
export type CommercialTarget = Readonly<{
  productId: string;
  mmvId: string;
  brand: string;
  model: string;
  version: string;
  modelYear: number;
  aliases?: readonly string[];
}>;
export type CommercialMatch = Readonly<{
  evidence: CommercialEvidence;
  status: 'PRICE_CANDIDATE' | 'AMBIGUOUS_IDENTITY';
  candidateProductIds: readonly string[];
  mmvIds: readonly string[];
  reason: string;
  publicationEligible: false;
}>;
export const commercialKey = (s: string) =>
  s
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/gu, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/gu, ' ')
    .trim();
const sha = (s: string) => createHash('sha256').update(s).digest('hex');
export function commercialText(html: string): string {
  return html
    .replace(/<(script|style|svg|noscript)\b[^>]*>[\s\S]*?<\/\1>/giu, ' ')
    .replace(/<[^>]+>/gu, ' ')
    .replace(/&nbsp;|&#160;|\u00a0|\u200b/giu, ' ')
    .replace(/&quot;/giu, '"')
    .replace(/&apos;|&#39;/giu, "'")
    .replace(/&amp;/giu, '&')
    .replace(/&#(?:x([a-f0-9]+)|(\d+));/giu, (_m, hex: string, dec: string) => {
      const n = Number.parseInt(hex ?? dec, hex ? 16 : 10);
      return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : ' ';
    })
    .replace(/\s+/gu, ' ')
    .trim();
}
function brl(raw: unknown, localized = false): string | null {
  if (typeof raw !== 'number' && typeof raw !== 'string') return null;
  const s = String(raw).replace(/R\$|\s/gu, '');
  const n = Number(localized || s.includes(',') ? s.replace(/\./gu, '').replace(',', '.') : s);
  return Number.isFinite(n) && n > 0 && n <= 20_000_000 ? n.toFixed(2) : null;
}
function date(raw: string | undefined): string | null {
  if (!raw) return null;
  const m = /^(\d{2})\/(\d{2})\/(\d{4})$/u.exec(raw);
  const iso = m ? `${m[3]}-${m[2]}-${m[1]}` : raw.slice(0, 10);
  const d = new Date(iso + 'T12:00:00Z');
  return Number.isFinite(d.valueOf()) && d.toISOString().slice(0, 10) === iso ? iso : null;
}
function year(text: string): number | null {
  const explicit = [...text.matchAll(/(?:ano[\s/-]*modelo|modelo|MY)\s*[:/-]?\s*(20\d{2})/giu)].map(
    (m) => Number(m[1]),
  );
  const pairs = [...text.matchAll(/\b(?:20)?\d{2}\s*\/\s*((?:20)?\d{2})\b/gu)]
    .filter(
      (m) => !/\d{2}\/\d{2}\/\d{4}/u.test(text.slice(Math.max(0, m.index! - 3), m.index! + 12)),
    )
    .map((m) => (m[1]!.length === 2 ? 2000 + Number(m[1]) : Number(m[1])));
  const years = [...new Set([...explicit, ...pairs].filter((v) => v >= 2000 && v <= 2100))];
  return years.length === 1 ? years[0]! : null;
}
function kind(prefix: string, suffix: string): CommercialPriceKind {
  const p = commercialKey(prefix).slice(-180),
    near = p.slice(-65),
    after = commercialKey(suffix).slice(0, 55);
  if (/fipe/u.test(near)) return 'FIPE';
  if (/(?:bonus|bonificacao)(?: de| no valor de| total de)\s*$/u.test(near)) return 'BONUS';
  if (/(?:reserva|sinal|entrada)(?: de| no valor de)?\s*$/u.test(near)) return 'DEPOSIT';
  if (
    /parcela|mensalidade|vezes|\b\d+ x\b/u.test(near) ||
    /^(?:por mes|mensais|cada parcela)/u.test(after)
  )
    return 'INSTALLMENT';
  if (/assinatura|aluguel|locacao/u.test(near)) return 'SUBSCRIPTION';
  if (/bonus|bonificacao/u.test(near) && !/preco|por\s*$/u.test(near)) return 'BONUS';
  if (/troca|avaliacao do usado/u.test(near)) return 'TRADE_IN';
  if (/reserva|sinal|entrada/u.test(near) && !/preco unico|preco sugerido/u.test(near))
    return 'DEPOSIT';
  if (/acessorio|pintura|opcional/u.test(near)) return 'ACCESSORY';
  if (/a partir de/u.test(near)) return 'STARTING_AT';
  if (/financiamento|financiado/u.test(near)) return 'FINANCING';
  if (/promoc|oferta|condicao especial|lancamento|\bpor\s*$/u.test(p)) return 'PROMOTIONAL';
  if (/preco|valor a vista|valor de venda/u.test(p)) return 'MSRP';
  return 'UNCLASSIFIED';
}
function nodes(
  value: unknown,
  depth = 0,
  out: Record<string, unknown>[] = [],
): Record<string, unknown>[] {
  if (depth > 10 || out.length >= 5000) return out;
  if (Array.isArray(value)) for (const item of value.slice(0, 300)) nodes(item, depth + 1, out);
  else if (value && typeof value === 'object') {
    out.push(value as Record<string, unknown>);
    for (const v of Object.values(value).slice(0, 100))
      if (v && typeof v === 'object') nodes(v, depth + 1, out);
  }
  return out;
}
/** Parse balanced JSON only. Executable JavaScript is never evaluated. */
export function embeddedCommercialJson(html: string): readonly unknown[] {
  const found: unknown[] = [];
  for (const m of html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/giu)) {
    if (found.length >= 30) break;
    const body = m[2]!.trim();
    if (body.length > 1_000_000) continue;
    if (/application\/ld\+json/iu.test(m[1]!)) continue;
    if (/application\/(?:ld\+)?json/iu.test(m[1]!)) {
      try {
        found.push(JSON.parse(body));
      } catch {
        /* invalid state is not evidence */
      }
      continue;
    }
    const start = body.search(/(?:window\.[\w.]+|(?:var|let|const)\s+\w+)\s*=/u);
    if (start < 0) continue;
    const tail = body
      .slice(start)
      .replace(/^[^=]+=/u, '')
      .trim();
    if (!/^[{[]/u.test(tail)) continue;
    let level = 0,
      quoted = false,
      escaped = false;
    for (let i = 0; i < tail.length; i++) {
      const c = tail[i]!;
      if (quoted) {
        if (escaped) escaped = false;
        else if (c === '\\') escaped = true;
        else if (c === '"') quoted = false;
      } else if (c === '"') quoted = true;
      else if (c === '{' || c === '[') level++;
      else if (c === '}' || c === ']') {
        level--;
        if (level === 0) {
          try {
            found.push(JSON.parse(tail.slice(0, i + 1)));
          } catch {
            /* no eval */
          }
          break;
        }
      }
    }
  }
  return found;
}
export function extractCommercialEvidence(input: {
  body: string;
  sourceUrl: string;
  capturedAt: string;
  method?: CommercialEvidence['method'];
}): readonly CommercialEvidence[] {
  if (Buffer.byteLength(input.body) > 4_000_000) return [];
  const out: CommercialEvidence[] = [];
  const add = (
    amount: string,
    identityText: string,
    excerpt: string,
    locator: string,
    method: CommercialEvidence['method'],
    priceKind: CommercialPriceKind,
    extra: Partial<CommercialEvidence> = {},
  ) => {
    const literalVersions = [
      ...new Set(
        [...identityText.matchAll(/\b(?:BEV|PHEV|REEV|HEV)\s*\d{2,3}\b/giu)].map((m) =>
          m[0].replace(/\s/gu, '').toUpperCase(),
        ),
      ),
    ];
    const dates = [...excerpt.matchAll(/\b\d{2}\/\d{2}\/\d{4}\b/gu)]
      .map((m) => date(m[0]))
      .filter((d): d is string => Boolean(d));
    const fromTo = /(?:entre|de)\s+\d{2}\/\d{2}\/\d{4}\s+(?:e|ate|até)/iu.test(excerpt);
    const value = {
      sourceUrl: input.sourceUrl,
      capturedAt: input.capturedAt,
      amount,
      currency: 'BRL' as const,
      identityText,
      versionHint: literalVersions.length === 1 ? literalVersions[0]! : null,
      excerpt,
      conditions: excerpt,
      locator,
      method,
      kind: priceKind,
      modelYear: year(identityText),
      validFrom: fromTo ? (dates[0] ?? null) : null,
      validTo: dates.at(-1) ?? null,
      confidence: method === 'HTML' ? 0.85 : 0.92,
      conflicts:
        literalVersions.length > 1 ? ['MULTIPLE_LITERAL_TRIMS'] : ([] as readonly string[]),
      ...extra,
    };
    out.push({
      ...value,
      fingerprint: sha(
        JSON.stringify([
          input.sourceUrl,
          amount,
          value.kind,
          commercialKey(identityText),
          commercialKey(excerpt),
          value.modelYear,
          value.validFrom,
          value.validTo,
        ]),
      ),
    });
  };
  const pageIdentity = [
    ...input.body.matchAll(/<(?:h1|title)\b[^>]*>([\s\S]*?)<\/(?:h1|title)>/giu),
  ]
    .map((m) => commercialText(m[1]!))
    .join(' ')
    .slice(0, 500);
  const headings = [...input.body.matchAll(/<h[1-4]\b[^>]*>([\s\S]*?)<\/h[1-4]>/giu)].map((m) => ({
    at: m.index!,
    text: commercialText(m[1]!),
  }));
  const blocks = [...input.body.matchAll(/<(p|article|li|tr|section)\b[^>]*>([\s\S]*?)<\/\1>/giu)]
    .map((m) => ({ text: commercialText(m[2]!), locator: `html:${m.index}`, at: m.index! }))
    .filter((b) => b.text.includes('R$') && b.text.length < 12000);
  const texts = blocks.length
    ? blocks
    : [{ text: commercialText(input.body), locator: input.method ?? 'document', at: 0 }];
  for (const block of texts.slice(0, 150)) {
    for (const m of block.text.matchAll(
      /R\$\s*(\d{1,3}(?:\.\d{3})+(?:,\d{2})?|\d{4,8}(?:,\d{2})?)/gu,
    )) {
      const amount = brl(m[1], true);
      if (!amount) continue;
      const offset = m.index!,
        prefix = block.text.slice(Math.max(0, offset - 220), offset);
      const suffix = block.text.slice(offset + m[0].length, offset + m[0].length + 100);
      const prior = headings
        .filter((h) => h.at < block.at)
        .slice(-2)
        .map((h) => h.text)
        .join(' ')
        .slice(-300);
      const localIdentity =
        (prefix.split(/R\$\s*[\d.,]+/u).at(-1) ?? prefix).split(/\.(?:\s|$)|[;•]/u).at(-1) ??
        prefix;
      const excerpt =
        block.text.length <= 4000
          ? block.text
          : block.text.slice(Math.max(0, offset - 700), offset + 1500);
      const role = kind(prefix || prior, suffix);
      const advertised =
        role === 'UNCLASSIFIED' &&
        pageIdentity.length > 0 &&
        localIdentity.trim().length <= 160 &&
        /\p{L}/u.test(localIdentity) &&
        Number(amount) >= 20000;
      add(
        amount,
        pageIdentity + ' ' + (localIdentity.length < 35 ? prior : '') + ' ' + localIdentity,
        excerpt,
        block.locator + ':' + offset,
        input.method ?? 'HTML',
        advertised ? 'MSRP' : role,
      );
    }
  }
  const jsonBodies: { value: unknown; method: CommercialEvidence['method'] }[] = [];
  for (const m of input.body.matchAll(
    /<script\b[^>]*type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/giu,
  )) {
    try {
      jsonBodies.push({ value: JSON.parse(m[1]!), method: 'JSON_LD' });
    } catch {
      /* receipt captures failed strategy */
    }
  }
  for (const value of embeddedCommercialJson(input.body))
    jsonBodies.push({ value, method: 'EMBEDDED_JSON' });
  if (input.method === 'PUBLIC_JSON') {
    try {
      jsonBodies.push({ value: JSON.parse(input.body), method: 'PUBLIC_JSON' });
    } catch {
      /* invalid response */
    }
  }
  for (const parsed of jsonBodies) {
    for (const o of nodes(parsed.value)) {
      const name = [o.name, o.model, o.versionName, o.vehicleConfiguration, o.trim]
        .filter((v) => typeof v === 'string')
        .join(' ');
      const offers = o.offers ? (Array.isArray(o.offers) ? o.offers : [o.offers]) : [o];
      for (const raw of offers) {
        if (!raw || typeof raw !== 'object') continue;
        const offer = raw as Record<string, unknown>,
          currency = offer.priceCurrency ?? offer.currency ?? o.priceCurrency ?? o.currency;
        const amount = currency === 'BRL' ? brl(offer.price ?? offer.salePrice) : null;
        if (!amount || !name) continue;
        const excerpt = JSON.stringify({ name, offer }).slice(0, 4000);
        add(amount, name, excerpt, `json:${out.length}`, parsed.method, 'MSRP', {
          modelYear: /^20\d{2}$/u.test(String(o.vehicleModelDate ?? o.modelYear))
            ? Number(o.vehicleModelDate ?? o.modelYear)
            : null,
          validFrom: date(String(offer.validFrom ?? '')),
          validTo: date(String(offer.priceValidUntil ?? offer.validThrough ?? '')),
        });
      }
    }
  }
  return [...new Map(out.map((e) => [e.fingerprint, e])).values()].slice(0, 250);
}
const has = (text: string, label: string) =>
  (' ' + commercialKey(text) + ' ').includes(' ' + commercialKey(label) + ' ');
/** Identity is a separate stage; this function never creates MMVs or infers MY. */
export function reconcileCommercialEvidence(
  evidence: CommercialEvidence,
  targets: readonly CommercialTarget[],
): CommercialMatch {
  // Broad commercial terms may mention neighboring trims. They are never identity evidence.
  const text = evidence.identityText;
  const models = targets.filter((t) => has(text, t.model));
  const versions = models.filter(
    (t) =>
      [t.version, ...(t.aliases ?? [])].some((v) => has(text, v)) &&
      (!evidence.versionHint ||
        [t.version, ...(t.aliases ?? [])].some((v) =>
          commercialKey(v)
            .replace(/ /gu, '')
            .includes(commercialKey(evidence.versionHint!).replace(/ /gu, '')),
        )),
  );
  const applicable = (versions.length ? versions : evidence.versionHint ? [] : models).filter(
    (t) => evidence.modelYear === null || t.modelYear === evidence.modelYear,
  );
  const mmvs = [...new Set(applicable.map((t) => t.mmvId))];
  const exact = versions.length > 0 && mmvs.length === 1 && !evidence.conflicts.length;
  return {
    evidence,
    status: exact ? 'PRICE_CANDIDATE' : 'AMBIGUOUS_IDENTITY',
    candidateProductIds: [...new Set(applicable.map((t) => t.productId))],
    mmvIds: mmvs,
    reason: !exact
      ? 'COMMERCIAL_TRIM_NOT_UNIQUE'
      : evidence.modelYear === null
        ? applicable.length > 1
          ? 'MULTIPLE_MODEL_YEARS_REQUIRE_EVIDENCE'
          : 'MODEL_YEAR_NOT_EXPLICIT'
        : 'EXPLICIT_TRIM_AND_MODEL_YEAR',
    publicationEligible: false,
  };
}

export function reconcileCommercialPage(
  evidence: readonly CommercialEvidence[],
  targets: readonly CommercialTarget[],
): readonly CommercialMatch[] {
  const matches = evidence.map((e) => reconcileCommercialEvidence(e, targets));
  return matches.map((match) => {
    if (match.status !== 'PRICE_CANDIDATE' || match.candidateProductIds.length !== 1) return match;
    const peers = matches.filter(
      (m) =>
        m.candidateProductIds[0] === match.candidateProductIds[0] &&
        m.evidence.kind === match.evidence.kind &&
        m.evidence.validFrom === match.evidence.validFrom &&
        m.evidence.validTo === match.evidence.validTo,
    );
    if (new Set(peers.map((m) => m.evidence.amount)).size < 2) return match;
    return {
      ...match,
      reason: 'CONTRADICTORY_OFFICIAL_AMOUNTS',
      evidence: {
        ...match.evidence,
        confidence: Math.min(match.evidence.confidence, 0.7),
        conflicts: [...match.evidence.conflicts, 'CONTRADICTORY_OFFICIAL_AMOUNTS'],
      },
    };
  });
}
