import { describe, expect, it } from "vitest";
import { detectConfigurator } from "./configurator-detection";

describe("cross-brand configurator detection", () => {
  it("recognizes the publicly described Volkswagen Monte o Seu navigation", () => {
    const result = detectConfigurator({
      url: "https://www.vw.com.br/pt/configurador.html/__app/t-cross--carline-.app",
      title: "Monte seu VW",
      navigationLabels: [
        "Ver modelos", "Versões", "Motor e Transmissão", "Escolha a cor",
        "Acabamento interno", "Escolha as rodas", "Escolha os opcionais",
        "Itens adicionais", "Ir para o resumo",
      ],
      dataKeys: ["modelYear-app", "modelId-app", "trimName-app", "options-app"],
    });
    expect(result.isConfigurator).toBe(true);
    expect(result.confidence).toBe("HIGH");
    expect(result.steps).toContain("TRIM");
    expect(result.steps).toContain("SUMMARY");
    expect(result.matchedSignals).toContain("STRUCTURED_CONFIGURATION_KEYS");
    expect(result.requiresPermissionReview).toBe(true);
  });

  it("detects generic Stellantis-style progression without brand rules", () => {
    const result = detectConfigurator({
      url: "https://www.peugeot.com.br/configurador.html",
      title: "Configure seu carro",
      navigationLabels: ["Versão", "Cor", "Kits opcionais", "Acessórios", "Resumo"],
    });
    expect(result.confidence).toBe("HIGH");
  });

  it("does not confuse a technical brochure or a generic model page with a configurator", () => {
    expect(detectConfigurator({
      url: "https://www.example.com/carros/suv",
      title: "SUV - Ficha técnica e equipamentos",
      navigationLabels: ["Modelos", "Ficha Técnica", "Galeria"],
    }).isConfigurator).toBe(false);
  });

  it("does not permit insecure snapshot origins", () => {
    expect(() => detectConfigurator({
      url: "http://example.com/monte-o-seu",
      title: "Monte o seu",
      navigationLabels: ["Versões", "Opcionais", "Resumo"],
    })).toThrow("CONFIGURATOR_DETECTION_REQUIRES_HTTPS");
  });
});
