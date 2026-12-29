import { createHash } from 'node:crypto';
import {
  commercialText,
  extractCommercialEvidence,
  type CommercialTarget,
} from './commercial-source-intelligence';

export const COMMERCIAL_PROOF_REVISION = 'COMMERCIAL_PRICE_PROOF_V1';
const hash = (text: string) => createHash('sha256').update(text).digest('hex');
const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');
const literal = (s: string) => escape(s.trim()).replace(/\s+/gu, '\\s+');
function sections(body: string, identity: RegExp): string[] {
  const stack: { tag: string; at: number }[] = [],
    found: string[] = [];
  for (const m of body.matchAll(/<(\/?)(div|section|article|li|tr|p)\b[^>]*>/giu)) {
    const tag = m[2]!.toLowerCase();
    if (!m[1]) stack.push({ tag, at: m.index! });
    else {
      let at = stack.length - 1;
      while (at >= 0 && stack[at]!.tag !== tag) at--;
      if (at < 0) continue;
      const open = stack[at]!;
      stack.splice(at);
      const text = commercialText(body.slice(open.at, m.index! + m[0].length));
      identity.lastIndex = 0;
      if (text.length <= 12000 && text.includes('R$') && identity.test(text)) found.push(text);
    }
    if (stack.length > 500) return [];
  }
  return [...new Set(found)].sort((a, b) => a.length - b.length).slice(0, 100);
}
export type CommercialPriceProof = Readonly<{
  revision: typeof COMMERCIAL_PROOF_REVISION;
  amount: string;
  currencyCode: 'BRL';
  priceType: 'msrp';
  productId: string;
  mmvId: string;
  modelYear: number;
  startsOn: string | null;
  endsOn: string | null;
  commercialTerms: string;
  segmentSha256: string;
  textSha256: string;
  identityText: string;
}>;

/** Derive a narrow quote from original text. Never borrow dates/terms from a sibling trim. */
export function buildCommercialPriceProof(input: {
  body: string;
  sourceUrl: string;
  capturedAt: string;
  amount: string;
  target: CommercialTarget;
  targets: readonly CommercialTarget[];
}): CommercialPriceProof | null {
  const text = commercialText(input.body);
  if (text.length > 300000) return null;
  const t = input.target;
  const identity = new RegExp(`\\b${literal(t.model)}\\s+${literal(t.version)}\\b`, 'giu');
  const campaignHeadings = [...input.body.matchAll(/<(h[1-6]|b|strong)\b[^>]*>([\s\S]*?)<\/\1>/giu)]
    .map((m) => commercialText(m[2]!))
    .filter(
      (h) =>
        h.length < 300 &&
        /condi[cç][oõ]es|campanha|oferta|promo[cç][aã]o/iu.test(h) &&
        new RegExp(literal(t.model), 'iu').test(h),
    );
  const candidates: CommercialPriceProof[] = [];
  const scopedOffers: { amount: string; starts: string | null; ends: string | null }[] = [];
  const scoped = sections(input.body, identity);
  for (const localText of scoped.length ? scoped : [text]) {
    identity.lastIndex = 0;
    for (const mention of localText.matchAll(identity)) {
      const start = mention.index!;
      // Stop at another commercial identity, including an unknown numeric EV trim.
      const boundaries = input.targets
        .filter((other) => other.model !== t.model || other.version !== t.version)
        .map((other) => `${literal(other.model)}\\s+${literal(other.version)}`);
      const ev = `${literal(t.model)}\\s+(?:BEV|PHEV|REEV|HEV)\\s*\\d{2,3}\\b`;
      const nextIdentity = new RegExp(`\\b(?:${[...boundaries, ev].join('|')})`, 'giu');
      let end = Math.min(localText.length, start + 12000);
      for (const heading of campaignHeadings) {
        const boundary = localText.indexOf(heading, start + mention[0].length);
        if (boundary >= 0) end = Math.min(end, boundary);
      }
      for (const m of localText.slice(start + mention[0].length).matchAll(nextIdentity)) {
        if (new RegExp(`^${literal(t.model)}\\s+${literal(t.version)}$`, 'iu').test(m[0])) continue;
        end = Math.min(end, start + mention[0].length + m.index!);
        break;
      }
      const segment = localText.slice(start, end).trim();
      const evidence = extractCommercialEvidence({
        body: segment,
        sourceUrl: input.sourceUrl,
        capturedAt: input.capturedAt,
      });
      const offers = evidence.filter(
        (e) => ['MSRP', 'PROMOTIONAL'].includes(e.kind) && Number(e.amount) >= 20000,
      );
      const match = offers.find(
        (e) => e.amount === Number(input.amount).toFixed(2) && e.modelYear === t.modelYear,
      );
      scopedOffers.push(
        ...offers
          .filter((e) => e.modelYear === t.modelYear)
          .map((e) => ({ amount: e.amount, starts: e.validFrom, ends: e.validTo })),
      );
      if (!match || new Set(offers.map((e) => e.amount)).size !== 1 || match.conflicts.length)
        continue;
      // An explicit date range must be ordered; dates in unrelated paragraphs are never imported.
      if (match.validFrom && match.validTo && match.validFrom > match.validTo) continue;
      candidates.push({
        revision: COMMERCIAL_PROOF_REVISION,
        amount: match.amount,
        currencyCode: 'BRL',
        priceType: 'msrp',
        productId: t.productId,
        mmvId: t.mmvId,
        modelYear: t.modelYear,
        startsOn: match.validFrom,
        endsOn: match.validTo,
        commercialTerms: segment,
        segmentSha256: hash(segment),
        textSha256: hash(text),
        identityText: mention[0],
      });
    }
  }
  // Prefer the first complete identity before the price, never a trailing sentence after it.
  const selected = candidates[0];
  if (!selected) return null;
  if (
    scopedOffers.some(
      (o) =>
        o.amount !== selected.amount &&
        (o.starts ?? '0000') <= (selected.endsOn ?? '9999') &&
        (o.ends ?? '9999') >= (selected.startsOn ?? '0000'),
    )
  )
    return null;
  return selected;
}
