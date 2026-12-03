import { describe, expect, it } from "vitest";
import {
  interpretAvailability, normalizeConfiguratorBatch, normalizeConfiguratorObservation,
  type ConfiguratorObservation,
} from "./configurator-evidence";

const identity = { brand: "Jeep", model: "Exemplo", version: "Limited", modelYear: 2027, market: "BR" };
const fixture: ConfiguratorObservation = {
  identity, sourceUrl: "https://example.com/configurador", observedAt: "2026-12-03T12:00:00Z",
  navigationPath: ["Exemplo", "Limited", "Equipamentos"],
  itemLabel: "Freio de estacionamento eletrônico", rawAvailability: "de série",
  evidenceText: "Freio de estacionamento eletrônico incluído",
};

describe("configurator evidence", () => {
  it("interprets labels in Portuguese without inferring unavailable from unknown", () => {
    expect(interpretAvailability("De Série")).toBe("STD");
    expect(interpretAvailability("Opcional")).toBe("OPT");
    expect(interpretAvailability("Não disponível")).toBe("UNAVAILABLE");
    expect(interpretAvailability("")).toBe("UNKNOWN");
    expect(interpretAvailability("consultar concessionária")).toBe("UNKNOWN");
  });
  it("preserves navigation provenance and version identity", () => {
    const evidence = normalizeConfiguratorBatch([fixture], identity)[0];
    expect(evidence.availability).toBe("STD");
    expect(evidence.identityKey).toContain("limited|2027");
    expect(evidence.navigationPath).toEqual(["Exemplo", "Limited", "Equipamentos"]);
    expect(evidence.status).toBe("OBSERVED");
  });
  it("rejects evidence from a different trim or model year", () => {
    expect(() => normalizeConfiguratorBatch([{ ...fixture, identity: { ...identity, version: "Sport" } }], identity))
      .toThrow("CROSS_MMV_EVIDENCE");
    expect(() => normalizeConfiguratorBatch([{ ...fixture, identity: { ...identity, modelYear: 2026 } }], identity))
      .toThrow("CROSS_MMV_EVIDENCE");
  });
  it("retains package and optional cost, but flags an unscoped optional", () => {
    const scoped = normalizeConfiguratorObservation({
      ...fixture, rawAvailability: "opcional", packageLabel: "Pack Tech",
      optionPrice: { amount: 1500, currency: "BRL" },
    });
    expect(scoped.availability).toBe("OPT");
    expect(scoped.packageLabel).toBe("Pack Tech");
    expect(scoped.optionPrice?.amount).toBe(1500);
    expect(scoped.status).toBe("OBSERVED");
    const unscoped = normalizeConfiguratorObservation({ ...fixture, rawAvailability: "opcional" });
    expect(unscoped.status).toBe("NEEDS_REVIEW");
  });
  it("rejects invalid evidence, unsafe URLs and malformed prices", () => {
    expect(() => normalizeConfiguratorObservation({ ...fixture, sourceUrl: "http://example.com" })).toThrow();
    expect(() => normalizeConfiguratorObservation({ ...fixture, evidenceText: " " })).toThrow();
    expect(() => normalizeConfiguratorObservation({
      ...fixture, optionPrice: { amount: -5, currency: "BRL" },
    })).toThrow();
  });
});
