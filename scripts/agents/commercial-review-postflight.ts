/** A completed collection receipt must precede proof assessment. A proof retry cannot fail the collection. */
export async function reassessCommercialReviews<T>(refresh: () => Promise<T>) {
  try {
    return { status: 'REASSESSED' as const, receipt: await refresh() };
  } catch {
    return { status: 'REASSESSMENT_PENDING' as const, providerCalls: 0, costUsd: 0 };
  }
}
export async function completeAndReassessCommercial<T>(
  complete: () => Promise<void>,
  refresh: () => Promise<T>,
) {
  await complete();
  return reassessCommercialReviews(refresh);
}
