/** A completed collection receipt must precede proof assessment. A proof retry cannot fail the collection. */
export async function reassessCommercialReviews<T>(refresh: () => Promise<T>) {
  try {
    return { status: 'REASSESSED' as const, receipt: await refresh() };
  } catch (error) {
    const timeout =
      error instanceof Error &&
      /^PRICE_MY_(INPUTS|RECEIPT)_FAILED sqlstate=57014$/u.test(error.message);
    return {
      status: 'REASSESSMENT_PENDING' as const,
      providerCalls: 0,
      costUsd: 0,
      reason: timeout ? 'DATABASE_TIMEOUT' : 'PROOF_ASSESSMENT_RETRY_REQUIRED',
    };
  }
}
export async function completeAndReassessCommercial<T>(
  complete: () => Promise<void>,
  refresh: () => Promise<T>,
) {
  await complete();
  return reassessCommercialReviews(refresh);
}
