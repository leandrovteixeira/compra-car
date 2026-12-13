/** S27/S28 orchestration preflight — pure, fail-closed, zero side effects.
 * This describes dispatch eligibility only; a transactional DB dispatcher
 * must recheck every precondition immediately before enqueueing a job.
 */
export const S27_ORCHESTRATION_STAGES = [
  'WATCHER',
  'BRAND_CONNECTOR',
  'MMV_DISCOVERY',
  'GENERATION_CLASSIFIER',
  'FIPE_DISCOVERY',
  'PRODUCT_YEAR',
  'PRICE_INTELLIGENCE',
  'SPEC_INTELLIGENCE',
] as const;
export type S27OrchestrationStage = (typeof S27_ORCHESTRATION_STAGES)[number];
export type S27GateDecision = Readonly<{
  stage: S27OrchestrationStage;
  outcome: 'ELIGIBLE' | 'WAITING_REVIEW' | 'BLOCKED';
  reason: string;
  requiresPaidReservation: boolean;
}>;
export type S27OrchestrationPreflight = Readonly<{
  market: 'BR';
  brand: string;
  productId: number | null;
  activeJobs: readonly S27OrchestrationStage[];
  enabledStages: readonly S27OrchestrationStage[];
  watcherSourceVerified: boolean;
  brandSourceApproved: boolean;
  mmvCanonical: boolean;
  fipeStatus: 'NOT_CHECKED' | 'PENDING' | 'CONFIRMED' | 'UNAVAILABLE';
  hasCanonicalModelYear: boolean;
  modelYearApproved: boolean;
  priceSourceVerified: boolean;
  specSourcesVerified: boolean;
  specQuality: 'UNKNOWN' | 'AMBIGUOUS' | 'CORROBORATED';
  specCanonicalApproved: boolean;
  paidBudgets: Partial<
    Record<
      S27OrchestrationStage,
      Readonly<{
        capUsd: number;
        reservedUsd: number;
        unknownReservationCount: number;
      }>
    >
  >;
}>;
const paid = new Set<S27OrchestrationStage>([
  'BRAND_CONNECTOR',
  'MMV_DISCOVERY',
  'GENERATION_CLASSIFIER',
  'PRODUCT_YEAR',
  'PRICE_INTELLIGENCE',
  'SPEC_INTELLIGENCE',
]);
export function gateS27OrchestrationStage(
  input: S27OrchestrationPreflight,
  stage: S27OrchestrationStage,
  mode: 'SUPERVISED' | 'SHADOW' = 'SUPERVISED',
): S27GateDecision {
  const result = (outcome: S27GateDecision['outcome'], reason: string): S27GateDecision => ({
    stage,
    outcome,
    reason,
    requiresPaidReservation: paid.has(stage),
  });
  if (input.market !== 'BR' || !input.brand.trim() || !S27_ORCHESTRATION_STAGES.includes(stage))
    return result('BLOCKED', 'INVALID_SCOPE');
  if (!input.enabledStages.includes(stage)) return result('BLOCKED', 'STAGE_DISABLED');
  if (input.activeJobs.includes(stage)) return result('BLOCKED', 'DUPLICATE_ACTIVE_JOB');
  const prerequisites: Partial<Record<S27OrchestrationStage, boolean>> = {
    BRAND_CONNECTOR: input.watcherSourceVerified,
    MMV_DISCOVERY: input.brandSourceApproved,
    GENERATION_CLASSIFIER: input.mmvCanonical,
    FIPE_DISCOVERY: input.mmvCanonical,
    PRODUCT_YEAR: input.mmvCanonical,
    PRICE_INTELLIGENCE: input.modelYearApproved,
    SPEC_INTELLIGENCE: input.modelYearApproved,
  };
  if (prerequisites[stage] === false) return result('WAITING_REVIEW', 'UPSTREAM_APPROVAL_REQUIRED');
  if (stage === 'PRODUCT_YEAR') {
    if (input.hasCanonicalModelYear) return result('BLOCKED', 'MY_ALREADY_CANONICAL');
    if (input.fipeStatus === 'NOT_CHECKED' || input.fipeStatus === 'PENDING')
      return result('BLOCKED', 'FIPE_FIRST_NOT_RESOLVED');
    if (input.fipeStatus === 'CONFIRMED') return result('BLOCKED', 'FIPE_MY_PRECEDENCE');
  }
  if (stage === 'PRICE_INTELLIGENCE' && input.priceSourceVerified)
    return result('BLOCKED', 'PRICE_SOURCE_ALREADY_VERIFIED');
  if (stage === 'SPEC_INTELLIGENCE') {
    if (input.productId === null) return result('BLOCKED', 'PRODUCT_ID_MISSING');
    if (!input.specSourcesVerified) return result('WAITING_REVIEW', 'SPEC_SOURCE_NOT_VERIFIED');
    if (input.specQuality === 'AMBIGUOUS') return result('BLOCKED', 'SPEC_SOURCE_AMBIGUOUS');
    if (input.specQuality === 'UNKNOWN') return result('WAITING_REVIEW', 'SPEC_QUALITY_UNASSESSED');
    if (input.specCanonicalApproved) return result('BLOCKED', 'SPEC_ALREADY_APPROVED');
  }
  if (mode === 'SHADOW') return result('ELIGIBLE', 'SHADOW_PLAN_ONLY');
  if (paid.has(stage)) {
    const budget = input.paidBudgets[stage];
    if (
      !budget ||
      ![budget.capUsd, budget.reservedUsd].every(Number.isFinite) ||
      budget.capUsd <= 0 ||
      budget.reservedUsd < 0 ||
      budget.unknownReservationCount < 0
    )
      return result('BLOCKED', 'BUDGET_NOT_VERIFIED');
    if (budget.unknownReservationCount > 0) return result('BLOCKED', 'UNRECONCILED_RESERVATIONS');
    if (budget.capUsd - budget.reservedUsd <= 0) return result('BLOCKED', 'BUDGET_EXHAUSTED');
  }
  return result('ELIGIBLE', 'SUPERVISED_DISPATCH_ONLY');
}
/** A selected source claim is never authorization to write a product value.
 * It requires a separate authenticated canonical decision and DB transaction.
 */
export function mayApplyS27SpecValue(input: {
  sourceQuality: 'UNKNOWN' | 'AMBIGUOUS' | 'CORROBORATED';
  canonicalReviewStatus: 'WAITING' | 'APPROVED' | 'REJECTED' | 'POSTPONED';
  hasAtomicDecisionReceipt: boolean;
}): boolean {
  return (
    input.sourceQuality === 'CORROBORATED' &&
    input.canonicalReviewStatus === 'APPROVED' &&
    input.hasAtomicDecisionReceipt
  );
}
