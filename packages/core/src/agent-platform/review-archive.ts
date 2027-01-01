export type ReviewOperationalState =
  'ACTIVE' | 'ARCHIVED' | 'EXCLUDED' | 'SUPPRESSED' | 'RESOLVED' | 'INVESTIGATING';
export interface ReviewArchiveState {
  readonly state: ReviewOperationalState;
  readonly reason: string;
  readonly batchId?: string;
  readonly archivedAt?: string;
}
export interface ReviewArchiveHistoryItem {
  readonly entityId: string;
  readonly entityKind: 'FINDING' | 'CASE' | 'FIPE';
  readonly batchId: string;
  readonly batchStatus: 'APPLIED' | 'REVERSED';
  readonly archivedAt: string;
  readonly reason: string;
  readonly classification: string;
  readonly originalDecision: string | null;
  readonly title: string;
  readonly agent: string;
  readonly brand: string;
  readonly model: string;
  readonly version: string;
  readonly modelYear: number | null;
  readonly fingerprint: string;
  readonly findingId: string | null;
  readonly runId: string | null;
  readonly jobId: string | null;
  readonly sourceUrl: string | null;
  readonly reviews: readonly {
    readonly decision: string;
    readonly note: string | null;
    readonly identityKey?: string;
    readonly at: string;
  }[];
  readonly caseDecisions: readonly {
    readonly decision: string;
    readonly note: string | null;
    readonly identityKey?: string;
    readonly at: string;
  }[];
}
/** Operational archiving never rewrites APPROVED/REJECTED or the original human decision. */
export function canDecideOperationalReview(state: ReviewOperationalState | undefined): boolean {
  return state === undefined || state === 'ACTIVE';
}
