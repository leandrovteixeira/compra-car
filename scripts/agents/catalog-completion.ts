export type CatalogCompletionInput = Readonly<{
  mmvId: string;
  productId?: number;
  modelYear: number | null;
  validSpecIds: readonly number[];
  applicability: Readonly<{
    specIds: readonly number[];
    essentialSpecIds: readonly number[];
    evidenceRef: string;
    completeInventory: boolean;
  }> | null;
  pendingReviews: number;
  source: string | null;
  updatedAt: string | null;
}>;

export function catalogCompletion(input: CatalogCompletionInput) {
  const valid = new Set(input.validSpecIds);
  const scope = input.applicability;
  const applicable = scope?.evidenceRef.trim() ? new Set(scope.specIds) : null;
  const validApplicable = applicable ? [...valid].filter((id) => applicable.has(id)).length : null;
  const denominator =
    applicable && applicable.size > 0 && scope?.completeInventory ? applicable.size : null;
  const missingEssential =
    applicable && scope
      ? [...new Set(scope.essentialSpecIds)]
          .filter((id) => applicable.has(id) && !valid.has(id))
          .sort((a, b) => a - b)
      : null;
  const stage =
    input.modelYear === null
      ? 'AWAITING_CANONICAL_MY'
      : input.pendingReviews > 0
        ? 'WAITING_REVIEW'
        : denominator === null
          ? 'APPLICABILITY_UNVERIFIED'
          : validApplicable === denominator
            ? 'APPLICABLE_INVENTORY_COMPLETE'
            : 'ENRICHMENT_PENDING';
  return {
    mmvId: input.mmvId,
    productId: input.productId ?? null,
    modelYear: input.modelYear,
    validSpecs: valid.size,
    applicableSpecsKnown: applicable?.size ?? null,
    missingEssential,
    coveragePercent:
      denominator !== null && validApplicable !== null
        ? Math.round((validApplicable / denominator) * 10_000) / 100
        : null,
    stage,
    applicabilityEvidence: applicable ? scope?.evidenceRef : null,
    pendingReviews: input.pendingReviews,
    source: input.source,
    updatedAt: input.updatedAt,
  };
}
