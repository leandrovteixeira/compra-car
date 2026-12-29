import {
  buildCommercialPriceProof,
  buildCommercialPriceSegment,
  type CommercialPriceProof,
} from './commercial-price-proof';
import { extractCommercialEvidence, type CommercialTarget } from './commercial-source-intelligence';

export type PriceMyDocument = {
  snapshotId: string;
  sourceUrl: string;
  capturedAt: string;
  artifactHash: string;
  body: string;
};
type ScopedProof = CommercialPriceProof & {
  snapshotId: string;
  artifactHash: string;
  sourceUrl: string;
};
/** Applicability comes from scoped manufacturer evidence or a separately audited human attestation. */
export function assessPriceModelYear(input: {
  target: CommercialTarget;
  targets: readonly CommercialTarget[];
  amount: string;
  primaryUrl: string;
  primaryArtifactHash: string;
  documents: readonly PriceMyDocument[];
  coverageComplete: boolean;
}) {
  const choices = input.targets
    .filter((t) => t.mmvId === input.target.mmvId)
    .map((t) => ({ productId: t.productId, modelYear: t.modelYear }));
  const primary = input.documents.find(
    (d) => d.sourceUrl === input.primaryUrl && d.artifactHash === input.primaryArtifactHash,
  );
  const segment =
    primary &&
    buildCommercialPriceSegment({
      ...primary,
      amount: input.amount,
      target: input.target,
      targets: input.targets,
      allowMissingModelYear: true,
    });
  const base =
    segment && primary
      ? {
          ...segment,
          snapshotId: primary.snapshotId,
          artifactHash: primary.artifactHash,
          sourceUrl: primary.sourceUrl,
        }
      : null;
  const claims: ScopedProof[] = [];
  for (const doc of input.documents) {
    const observed = extractCommercialEvidence(doc);
    const amounts = [
      ...new Set([
        input.amount,
        ...observed
          .filter((e) => ['MSRP', 'PROMOTIONAL'].includes(e.kind) && Number(e.amount) >= 20000)
          .map((e) => e.amount),
      ]),
    ].slice(0, 32);
    const years = [
      ...new Set([
        input.target.modelYear,
        ...observed.map((e) => e.modelYear).filter((y): y is number => y !== null),
      ]),
    ].slice(0, 12);
    for (const year of years)
      for (const amount of amounts) {
        const proof = buildCommercialPriceProof({
          ...doc,
          amount,
          target: { ...input.target, modelYear: year },
          targets: input.targets,
        });
        if (proof)
          claims.push({
            ...proof,
            snapshotId: doc.snapshotId,
            artifactHash: doc.artifactHash,
            sourceUrl: doc.sourceUrl,
          });
      }
  }
  const common = {
    revision: 'PRICE_MY_ASSESSMENT_V1',
    base,
    claims,
    choices,
    coverageComplete: input.coverageComplete,
    proof: null as ScopedProof | null,
  };
  if (!base)
    return {
      ...common,
      status: 'INVALID_COMMERCIAL_EVIDENCE',
      reason: 'NO_VERIFIED_PRICE_SEGMENT',
    };
  if (!input.coverageComplete)
    return { ...common, status: 'INCOMPLETE_COVERAGE', reason: 'SOURCE_REVIEW_INCOMPLETE' };
  const overlap = (p: ScopedProof) =>
    (p.startsOn ?? '0000') <= (base.endsOn ?? '9999') &&
    (p.endsOn ?? '9999') >= (base.startsOn ?? '0000');
  if (
    claims.some(
      (p) => p.modelYear === input.target.modelYear && p.amount !== base.amount && overlap(p),
    )
  )
    return {
      ...common,
      status: 'CONTRADICTORY_SOURCE',
      reason: 'CONTRADICTORY_OFFICIAL_PRICE_FOR_MY',
    };
  if (base.modelYear !== null && base.modelYear !== input.target.modelYear)
    return { ...common, status: 'YEAR_CONFLICT', reason: 'PRIMARY_SOURCE_IDENTIFIES_DIFFERENT_MY' };
  const observedDay = new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Sao_Paulo' }).format(
    new Date(primary!.capturedAt),
  );
  const current = (p: ScopedProof) =>
    observedDay >= (p.startsOn ?? '0000') && observedDay <= (p.endsOn ?? '9999');
  const matching = claims
    .filter((p) => p.modelYear === input.target.modelYear && p.amount === base.amount && overlap(p))
    .sort(
      (a, b) =>
        Number(current(b)) - Number(current(a)) ||
        Number(!!b.endsOn) + Number(!!b.startsOn) - Number(!!a.endsOn) - Number(!!a.startsOn),
    );
  if (matching[0])
    return {
      ...common,
      status: 'VERIFIED',
      reason: 'OFFICIAL_TRIM_MY_PRICE_PROOF',
      proof: matching[0],
    };
  if (claims.some((p) => p.amount === base.amount && overlap(p)))
    return { ...common, status: 'YEAR_CONFLICT', reason: 'OFFICIAL_PRICE_IDENTIFIES_DIFFERENT_MY' };
  return { ...common, status: 'NEEDS_CONFIRMATION', reason: 'OFFICIAL_PRICE_MY_NOT_EXPLICIT' };
}
