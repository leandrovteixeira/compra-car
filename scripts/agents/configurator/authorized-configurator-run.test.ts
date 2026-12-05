import { describe, expect, it, vi } from "vitest";
import { runAuthorizedConfiguratorDiscovery } from "./authorized-configurator-run";
import { VW_BRAZIL_POLICY, type SourcePolicy } from "./source-access-policy";
import type { ConfiguratorBrowserPort } from "./configurator-driver";

const sourceUrl = "https://www.jeep.com.br/configurador";
const input = { sourceUrl, brand: "Jeep" as const, market: "BR" as const, model: "Compass", expectedModelYear: 2027 };
const jeepPolicy: SourcePolicy = {
  sourceId: "jeep-qa-approved-fixture",
  officialDomains: ["www.jeep.com.br"],
  automationAuthorized: true,
  bulkIngestAuthorized: false,
  factsReuseReviewRequired: false,
  notes: "Synthetic test permission; not authorization for the live Jeep site",
};
function makeBrowser(): ConfiguratorBrowserPort {
  return {
    open: vi.fn(async () => {}),
    availableTrims: vi.fn(async () => [{ label: "Sport", modelYear: 2027, selectorId: "sport" }]),
    selectTrim: vi.fn(async () => {}),
    snapshot: vi.fn(async (kind) => ({
      selectedTrimId: "sport",
      pageUrl: sourceUrl,
      observations: [{
        identity: { brand: "Jeep", model: "Compass", version: "Sport", modelYear: 2027, market: "BR" },
        sourceUrl, observedAt: "2026-12-03T15:00:00Z",
        navigationPath: ["Sport", kind],
        itemLabel: kind, rawAvailability: "de série", evidenceText: "Synthetic fixture",
      }],
    })),
    close: vi.fn(async () => {}),
  };
}
describe("authorized configurator discovery", () => {
  it("blocks VW without starting browser", async () => {
    const browser = makeBrowser();
    await expect(runAuthorizedConfiguratorDiscovery(browser, {
      ...input, sourceUrl: "https://www.vw.com.br/pt/configurador.html",
    }, VW_BRAZIL_POLICY)).rejects.toThrow("CONFIGURATOR_AUTOMATION_NOT_AUTHORIZED");
    expect(browser.open).not.toHaveBeenCalled();
  });
  it("rejects mismatched policy domain before browser startup", async () => {
    const browser = makeBrowser();
    await expect(runAuthorizedConfiguratorDiscovery(browser, input, VW_BRAZIL_POLICY))
      .rejects.toThrow("CONFIGURATOR_POLICY_HOST_MISMATCH");
    expect(browser.open).not.toHaveBeenCalled();
  });
  it("allows a synthetic, explicitly authorized fixture", async () => {
    const browser = makeBrowser();
    const result = await runAuthorizedConfiguratorDiscovery(browser, input, jeepPolicy);
    expect(result.coveredTrims).toBe(1);
    expect(result.evidences).toHaveLength(3);
    expect(browser.open).toHaveBeenCalledOnce();
  });
  it("rejects insecure URL and empty policy even if automation flag is true", async () => {
    const browser = makeBrowser();
    await expect(runAuthorizedConfiguratorDiscovery(browser, { ...input, sourceUrl: "http://www.jeep.com.br" }, jeepPolicy))
      .rejects.toThrow("CONFIGURATOR_SOURCE_NOT_ALLOWED");
    await expect(runAuthorizedConfiguratorDiscovery(browser, input, { ...jeepPolicy, officialDomains: [] }))
      .rejects.toThrow("CONFIGURATOR_POLICY_UNREGISTERED");
    expect(browser.open).not.toHaveBeenCalled();
  });
});
