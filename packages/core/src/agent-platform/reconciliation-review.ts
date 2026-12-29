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
  applicability?: PriceMyApplicability | null;
  identity: ReviewProductIdentity | null;
  amount: string | null;
  observedAmount?: string | null;
  priceType?: string | null;
  endsOn?: string | null;
  effectiveStartsOn?: string | null;
  commercialTerms?: string | null;
  evidenceAt?: string | null;
  bonus?: string | null;
  canReject?: boolean;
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
function reviewAmount(value: unknown): string | null {
  if (typeof value !== 'number' && typeof value !== 'string') return null;
  return canonicalProductPublicPriceAmount(String(value));
}

export type PriceReviewEvidence = {
  sourceUrl: string | null;
  evidenceAt: string;
  observedAmount: unknown;
  period: {
    startsOn: string | null;
    endsOn: string | null;
    priceType: string;
    effectiveStartsOn?: string;
    commercialTerms?: string;
    myApplicabilityVerified?: boolean;
    applicability?: PriceMyApplicability;
  } | null;
  verified: boolean;
  validNow: boolean;
  bonus: string | null;
};
export type PriceMyApplicability = {
  status: string;
  reason?: string;
  revision: number;
  inputHash: string;
  canConfirm: boolean;
  choices: readonly { productId: string; modelYear: number }[];
  sourceUrl?: string;
  evidenceText?: string;
};

export function resolvePriceReview(
  f: PriceReviewFinding,
  p: ReviewProductIdentity | undefined,
  latestReviewId: string | null = null,
  evidence?: PriceReviewEvidence,
): PriceReviewContext {
  const proposal =
    f.proposal && typeof f.proposal === 'object' && !Array.isArray(f.proposal)
      ? (f.proposal as Record<string, unknown>)
      : {};
  const amount = reviewAmount(proposal.amount);
  const observedAmount = reviewAmount(evidence?.observedAmount ?? f.payload?.observedAmount);
  const priceType = evidence?.period?.priceType ?? proposal.priceType ?? 'msrp';
  const currencyCode = typeof proposal.currencyCode === 'string' ? proposal.currencyCode : null;
  const pointer = f.subject.mmvIdentity ?? f.subject.mmvId;
  const linked =
    !!p &&
    p.active &&
    (p.mmvVerified || evidence?.period?.myApplicabilityVerified === true) &&
    (p.yearVerified || evidence?.period?.myApplicabilityVerified === true) &&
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
    priceType === 'msrp' &&
    (observation === undefined || reviewAmount(observation) === amount) &&
    (!evidence ||
      (evidence.verified &&
        evidence.sourceUrl?.startsWith('https://') === true &&
        (!evidence.period || observedAmount === amount))) &&
    (!Array.isArray(f.payload?.ambiguityReasons) || f.payload.ambiguityReasons.length === 0);
  return {
    identity: linked ? p! : null,
    amount,
    currencyCode,
    observedAmount,
    priceType: typeof priceType === 'string' ? priceType : null,
    startsOn:
      evidence?.period?.startsOn ??
      (typeof proposal.startsOn === 'string' ? proposal.startsOn : null),
    endsOn: evidence?.period?.endsOn ?? null,
    effectiveStartsOn: evidence?.verified
      ? (evidence.period?.effectiveStartsOn ?? evidence.period?.startsOn ?? null)
      : null,
    commercialTerms: evidence?.verified ? (evidence.period?.commercialTerms ?? null) : null,
    evidenceAt: evidence?.verified ? evidence.evidenceAt : null,
    bonus: evidence?.verified ? evidence.bonus : null,
    sourceUrl: evidence?.sourceUrl ?? null,
    // Rejecting an incomplete candidate never publishes or weakens an acceptance check.
    canReject: true,
    applicability: evidence?.period?.applicability ?? null,
    canDecide: linked && consistent && (!evidence || evidence.validNow),
    blockedReason: evidence?.period?.applicability?.canConfirm
      ? 'Confirme o ano-modelo aplicável com a evidência oficial.'
      : !linked
        ? 'Identidade canônica não comprovada para o produto/MMV/MY.'
        : !consistent
          ? 'Valor ou evidência de preço inconsistente.'
          : evidence && !evidence.validNow
            ? 'Preço fora do período de vigência.'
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
