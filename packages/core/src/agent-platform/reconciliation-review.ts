import { canonicalProductPublicPriceAmount } from '../admin/product-public-price';
export type ReviewProductIdentity = {
  productId: number;
  mmvId: string;
  brand: string;
  model: string;
  version: string;
  modelYear: number;
  active: boolean;
  mmvVerified: boolean;
  yearVerified: boolean;
};
export type PriceReviewFinding = {
  id: string;
  subject: Readonly<Record<string, unknown>>;
  proposal: unknown;
  payload: Readonly<Record<string, unknown>> | null;
};
export type PriceReviewContext = {
  identity: ReviewProductIdentity | null;
  amount: string | null;
  currencyCode: string | null;
  startsOn: string | null;
  canDecide: boolean;
  blockedReason: string | null;
  latestReviewId: string | null;
  sourceUrl?: string | null;
  publishedPriceId?: string | null;
};
export function reviewProductId(value: unknown): number | null {
  if (!/^[1-9]\d*$/u.test(String(value ?? ''))) return null;
  const n = Number(value);
  return Number.isSafeInteger(n) ? n : null;
}
export function resolvePriceReview(
  f: PriceReviewFinding,
  p: ReviewProductIdentity | undefined,
  latestReviewId: string | null = null,
): PriceReviewContext {
  const proposal =
    f.proposal && typeof f.proposal === 'object' && !Array.isArray(f.proposal)
      ? (f.proposal as Record<string, unknown>)
      : {};
  const amount =
    typeof proposal.amount === 'string' ? canonicalProductPublicPriceAmount(proposal.amount) : null;
  const currencyCode = typeof proposal.currencyCode === 'string' ? proposal.currencyCode : null;
  const pointer = f.subject.mmvIdentity ?? f.subject.mmvId;
  const linked =
    !!p &&
    p.active &&
    p.mmvVerified &&
    p.yearVerified &&
    p.productId === reviewProductId(f.subject.productId) &&
    pointer === p.mmvId &&
    Number(f.subject.modelYear) === p.modelYear &&
    (f.subject.mmvId === undefined || f.subject.mmvId === p.mmvId) &&
    !!p.brand &&
    !!p.model &&
    !!p.version;
  const observation = f.payload?.observedAmount;
  const consistent =
    amount !== null &&
    currencyCode === 'BRL' &&
    (observation === undefined || observation === amount) &&
    (!Array.isArray(f.payload?.ambiguityReasons) || f.payload.ambiguityReasons.length === 0);
  return {
    identity: linked ? p! : null,
    amount,
    currencyCode,
    startsOn: typeof proposal.startsOn === 'string' ? proposal.startsOn : null,
    canDecide: linked && consistent,
    blockedReason: !linked
      ? 'Identidade canônica não comprovada para o produto/MMV/MY.'
      : !consistent
        ? 'Valor ou evidência de preço inconsistente.'
        : null,
    latestReviewId,
  };
}
export type SourceValidityReviewContext = {
  id: string;
  caseId: string;
  runId: string;
  status: 'WAITING' | 'POSTPONED' | 'APPROVED' | 'REJECTED';
  sourceStatus: string;
  revision: number;
  fingerprint: string;
  brand: string;
  model: string;
  version: string;
  modelYear: number;
  productId: number | null;
  document: { id: string; name: string; url: string | null; hash: string };
  applicability: Record<string, unknown>;
  canDecide: boolean;
  blockedReason: string | null;
  observedAt: string;
  history: readonly { decision: string; at: string }[];
};
export function officialReviewPdfUrl(url: unknown, brand: string): string | null {
  try {
    const u = new URL(String(url));
    const domain =
      brand.toLowerCase() === 'jeep'
        ? 'www.jeep.com.br'
        : brand.toLowerCase() === 'ford'
          ? 'www.ford.com.br'
          : null;
    return u.protocol === 'https:' &&
      !u.username &&
      !u.password &&
      !u.port &&
      u.hostname === domain &&
      u.pathname.toLowerCase().endsWith('.pdf')
      ? u.href
      : null;
  } catch {
    return null;
  }
}
