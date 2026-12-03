import { describe, expect, it } from "vitest";
import { assessSourceAccess, VW_BRAZIL_POLICY } from "./source-access-policy";

describe("configurator source access policy", () => {
  it("allows metadata discovery without granting extraction permission", () => {
    expect(assessSourceAccess(VW_BRAZIL_POLICY, "DISCOVER").decision).toBe("ALLOW");
    expect(assessSourceAccess(VW_BRAZIL_POLICY, "AUTOMATED_BROWSE").decision).toBe("REVIEW_REQUIRED");
  });
  it("does not classify factual data as inherently copyright protected", () => {
    const result = assessSourceAccess(VW_BRAZIL_POLICY, "READ_PUBLIC_FACTS");
    expect(result.decision).toBe("REVIEW_REQUIRED");
    expect(result.reason).toContain("distinct from copyright");
  });
  it("requires specific bulk authorization separately from browsing", () => {
    const browsingOnly = { ...VW_BRAZIL_POLICY, automationAuthorized: true };
    expect(assessSourceAccess(browsingOnly, "AUTOMATED_BROWSE").decision).toBe("ALLOW");
    expect(assessSourceAccess(browsingOnly, "BULK_INGEST").decision).toBe("REVIEW_REQUIRED");
    expect(assessSourceAccess({ ...browsingOnly, bulkIngestAuthorized: true }, "BULK_INGEST").decision).toBe("ALLOW");
  });
});
