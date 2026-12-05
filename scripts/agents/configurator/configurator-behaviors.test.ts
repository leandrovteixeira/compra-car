import { describe, expect, it } from "vitest";
import { configuratorBehaviorCatalog, recognizeConfiguratorBehaviors } from "./configurator-behaviors";

describe("configurator behavior knowledge", () => {
  it("covers multiple behavioral families, not just Stellantis page steps", () => {
    const catalog = configuratorBehaviorCatalog();
    expect(catalog.length).toBeGreaterThanOrEqual(20);
    expect(new Set(catalog.map((item) => item.group))).toEqual(
      new Set(["IDENTITY", "EQUIPMENT", "OPTIONS", "PRICING", "SESSION"]),
    );
    expect(catalog.find((item) => item.behavior === "APPLY_OPTION_DEPENDENCY")?.requiresStateVerification).toBe(true);
  });
  it("recognizes key behaviors across Portuguese and English", () => {
    const behaviors = recognizeConfiguratorBehaviors([
      "Versão", "Motor", "Itens de série", "Conteúdo do Pacote",
      "Opção incompatível", "Valor do opcional", "Resumo",
    ]);
    expect(behaviors).toContain("SELECT_TRIM");
    expect(behaviors).toContain("SELECT_POWERTRAIN");
    expect(behaviors).toContain("READ_STANDARD_EQUIPMENT");
    expect(behaviors).toContain("EXPAND_PACKAGE_CONTENTS");
    expect(behaviors).toContain("DESELECT_INCOMPATIBLE_OPTION");
    expect(behaviors).toContain("READ_OPTION_PRICE");
    expect(behaviors).toContain("READ_SUMMARY");
  });
  it("returns no assertion on unrelated navigation", () => {
    expect(recognizeConfiguratorBehaviors(["Notícias", "Sobre nós", "Contato"])).toEqual([]);
  });
});
