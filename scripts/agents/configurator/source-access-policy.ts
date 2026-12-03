/**
 * Source policy governs collection actions, not fact ownership.
 * A URL being public or detectable never grants automated collection rights.
 */
export type SourceOperation = "DISCOVER" | "READ_PUBLIC_FACTS" | "AUTOMATED_BROWSE" | "BULK_INGEST";
export type SourceDecision = "ALLOW" | "REVIEW_REQUIRED" | "DENY";
export interface SourcePolicy {
  sourceId: string;
  officialDomains: readonly string[];
  /** Explicit, reviewed authorization for browser automation. */
  automationAuthorized: boolean;
  /** Explicit, reviewed authorization for large-scale ingestion. */
  bulkIngestAuthorized: boolean;
  /** Terms may require legal review even for manual factual reuse. */
  factsReuseReviewRequired: boolean;
  notes: string;
}
export interface SourceAssessment {
  sourceId: string;
  operation: SourceOperation;
  decision: SourceDecision;
  reason: string;
}

/**
 * REVIEW_REQUIRED is not a legal conclusion or an assertion that facts
 * are copyright-protected. The policy is fail-closed for automation.
 */
export function assessSourceAccess(
  policy: SourcePolicy,
  operation: SourceOperation,
): SourceAssessment {
  let decision: SourceDecision;
  let reason: string;
  switch (operation) {
    case "DISCOVER":
      decision = "ALLOW";
      reason = "Metadata-only workflow recognition; no automated site collection authorized";
      break;
    case "READ_PUBLIC_FACTS":
      decision = policy.factsReuseReviewRequired ? "REVIEW_REQUIRED" : "ALLOW";
      reason = policy.factsReuseReviewRequired
        ? "Factual reuse is distinct from copyright; contract and provenance review required"
        : "Facts-only use under reviewed policy, excluding media and protected expression";
      break;
    case "AUTOMATED_BROWSE":
      decision = policy.automationAuthorized ? "ALLOW" : "REVIEW_REQUIRED";
      reason = policy.automationAuthorized
        ? "Specific automated browsing authorization recorded"
        : "No documented permission for live automated browsing";
      break;
    case "BULK_INGEST":
      decision = policy.automationAuthorized && policy.bulkIngestAuthorized
        ? "ALLOW" : "REVIEW_REQUIRED";
      reason = decision === "ALLOW"
        ? "Specific automated browsing and bulk ingestion authorizations recorded"
        : "No documented permission for bulk automated collection";
      break;
  }
  return { sourceId: policy.sourceId, operation, decision, reason };
}

export const VW_BRAZIL_POLICY: SourcePolicy = {
  sourceId: "vw-br-official",
  officialDomains: ["vw.com.br", "www.vw.com.br"],
  automationAuthorized: false,
  bulkIngestAuthorized: false,
  factsReuseReviewRequired: true,
  notes: "VW Brazil site terms §§2.3, 2.4, 3.1–3.3; does not assert ownership of independent technical facts",
};
