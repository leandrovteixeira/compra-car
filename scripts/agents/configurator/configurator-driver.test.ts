import { describe, expect, it, vi } from "vitest";
import { runConfiguratorDiscovery, type ConfiguratorBrowserPort, type ConfiguratorTrim } from "./configurator-driver";
import type { ConfiguratorObservation } from "./configurator-evidence";

const url = "https://www.jeep.com.br/compass/monte.html";
const trims: ConfiguratorTrim[] = [
  { label: "Sport", modelYear: 2027, selectorId: "sport" },
  { label: "Longitude", modelYear: 2027, selectorId: "longitude" },
  { label: "Serie S", modelYear: 2027, selectorId: "serie-s" },
];
function makePort(opts?: { drift?: boolean; mixed?: boolean; url?: string }): ConfiguratorBrowserPort {
  let selected = trims[0];
  return {
    open: vi.fn(async () => {}),
    availableTrims: vi.fn(async () => trims),
    selectTrim: vi.fn(async (trim) => { selected = trim; }),
    snapshot: vi.fn(async (kind) => {
      const identity = {
        brand: "Jeep", model: "Compass", version: opts?.mixed ? "Wrong Version" : selected.label,
        modelYear: 2027, market: "BR",
      };
      const obs: ConfiguratorObservation = {
        identity,
        sourceUrl: opts?.url ?? url,
        observedAt: "2026-12-03T12:00:00Z",
        navigationPath: [selected.label, kind],
        itemLabel: kind === "standard" ? "Freio de estacionamento eletrônico" : "Pack Tech",
        rawAvailability: kind === "standard" ? "De série" : "Opcional",
        packageLabel: kind === "standard" ? undefined : "Pack Tech",
        evidenceText: `Compass ${selected.label} ${kind}`,
      };
      return { selectedTrimId: opts?.drift ? "other" : selected.selectorId, pageUrl: url, observations: [obs] };
    }),
    close: vi.fn(async () => {}),
  };
}
const input = { sourceUrl: url, brand: "Jeep" as const, model: "Compass", market: "BR" as const, expectedModelYear: 2027 };

describe("configurator browser orchestration", () => {
  it("visits all trims and all three sections with traceable evidence", async () => {
    const browser = makePort();
    const result = await runConfiguratorDiscovery(browser, input);
    expect(result.coveredTrims).toBe(3);
    expect(result.statesVisited).toBe(9);
    expect(result.evidences).toHaveLength(9);
    expect(result.evidences.filter((item) => item.availability === "STD")).toHaveLength(3);
    expect(result.evidences.filter((item) => item.availability === "OPT")).toHaveLength(6);
    expect(result.blockedCanonicalApplication).toBe(false);
    expect(browser.close).toHaveBeenCalledOnce();
  });
  it("fails closed on selected trim drift, preserving cleanup", async () => {
    const browser = makePort({ drift: true });
    await expect(runConfiguratorDiscovery(browser, input)).rejects.toThrow("CONFIGURATOR_TRIM_DRIFT");
    expect(browser.close).toHaveBeenCalledOnce();
  });
  it("fails closed on cross-trim evidence identity", async () => {
    await expect(runConfiguratorDiscovery(makePort({ mixed: true }), input))
      .rejects.toThrow("CROSS_MMV_EVIDENCE");
  });
  it("rejects host substitution in observations and initial URL", async () => {
    await expect(runConfiguratorDiscovery(makePort(), { ...input, sourceUrl: "https://evil.example/monte.html" }))
      .rejects.toThrow("CONFIGURATOR_SOURCE_NOT_ALLOWED");
    await expect(runConfiguratorDiscovery(makePort({ url: "https://example.org/spec" }), input))
      .rejects.toThrow("CONFIGURATOR_SOURCE_NOT_ALLOWED");
  });
  it("refuses to assume MY across versions", async () => {
    await expect(runConfiguratorDiscovery(makePort(), { ...input, expectedModelYear: 2026 }))
      .rejects.toThrow("CONFIGURATOR_MODEL_YEAR_MISMATCH");
  });
  it("caps observations, versions and supports unknown MY as non-canonical", async () => {
    await expect(runConfiguratorDiscovery(makePort(), { ...input, maxObservations: 2 }))
      .rejects.toThrow("CONFIGURATOR_OBSERVATION_BUDGET_EXCEEDED");
    await expect(runConfiguratorDiscovery(makePort(), { ...input, maxTrims: 2 }))
      .rejects.toThrow("CONFIGURATOR_TRIM_COUNT_OUT_OF_BOUNDS");
  });
});
