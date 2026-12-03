import { describe, expect, it } from 'vitest';
import {
  classifyConfiguratorEquipmentLabel,
  readConfiguratorStandardEquipment,
} from './playwright-configurator-port';
import { normalizeConfiguratorObservation } from './configurator-evidence';
import { handoffConfiguratorToSpecAgent27 } from './configurator-spec-handoff';
import { reconcileSpecDocuments27 } from '@compra-car/core/agents';

/**
 * Fixtures transcribed as limited factual examples from official publicly
 * accessible sources, checked 2026-12-03. NOT a live Playwright extraction.
 * Official configurator: https://www.jeep.com.br/compass/monte.html?mvs=675CA21
 * Official MY2027 PDF:
 * https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/sport-flex-my27.pdf
 */
const target = {
  productId: 'unpersisted-jeep-compass-2027-sport-fixture',
  modelYear: 2027, brand: 'Jeep', model: 'Compass',
  version: 'COMPASS SPORT FLEX 2027',
};
const url = 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21';
const documentUrl =
  'https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/sport-flex-my27.pdf';

function observation(label: string, rawAvailability: string) {
  return normalizeConfiguratorObservation({
    identity: {
      brand: 'Jeep', model: 'Compass',
      version: 'COMPASS SPORT FLEX 2027', modelYear: 2027, market: 'BR',
    },
    sourceUrl: url, observedAt: '2026-12-03T19:00:00Z',
    navigationPath: ['Compass', 'Sport Flex 2027', 'Itens de Série'],
    itemLabel: label, rawAvailability, evidenceText: label,
  });
}

describe('verified public Jeep 2027 sources — bounded factual fixtures', () => {
  it('excludes Model Year text and routes conditional S-Design equipment to review', () => {
    expect(classifyConfiguratorEquipmentLabel('MODEL YEAR 2027')).toBe('METADATA');
    expect(classifyConfiguratorEquipmentLabel('Farol de neblina em LED (obrigatório S-Design)'))
      .toBe('UNKNOWN');
    expect(classifyConfiguratorEquipmentLabel('Sensor de chuva')).toBe('STD');
    const rows = readConfiguratorStandardEquipment(
      'Itens de Série\nSensor de chuva\nMODEL YEAR 2027\nFarol de neblina em LED (obrigatório S-Design)\nCORES DISPONÍVEIS',
    );
    expect(rows).toHaveLength(3);
  });

  it('reconciles verified manufacturer facts from PDF plus configurator without creating a product', () => {
    const handoff = handoffConfiguratorToSpecAgent27([
      observation('Sensor de chuva', 'de série'),
      observation('Faróis Full LED', 'de série'),
      observation('Farol de neblina em LED (obrigatório S-Design)', 'não informado'),
    ], target);
    expect(handoff.skipped).toHaveLength(1);
    expect(handoff.blockedCanonicalApplication).toBe(true);
    const manufacturerPdf = {
      target,
      completeEquipmentInventory: false,
      evidence: {
        sourceId: 'JEEP_SPORT_MY27_PDF',
        sourceUrl: documentUrl,
        documentHash: 'official-source-fixture-reviewed-2026-12-03',
        capturedAt: '2026-12-03T19:00:00Z',
        authority: 'MANUFACTURER' as const,
      },
      observations: [
        { label: 'Potência máxima', kind: 'numeric' as const, value: 176,
          unit: 'cv', evidence: {
            sourceId: 'JEEP_SPORT_MY27_PDF', sourceUrl: documentUrl,
            documentHash: 'official-source-fixture-reviewed-2026-12-03',
            capturedAt: '2026-12-03T19:00:00Z', authority: 'MANUFACTURER' as const,
          } },
        { label: 'Torque máximo', kind: 'numeric' as const, value: 270,
          unit: 'Nm', evidence: {
            sourceId: 'JEEP_SPORT_MY27_PDF', sourceUrl: documentUrl,
            documentHash: 'official-source-fixture-reviewed-2026-12-03',
            capturedAt: '2026-12-03T19:00:00Z', authority: 'MANUFACTURER' as const,
          } },
      ],
    };
    const result = reconcileSpecDocuments27({
      target, documents: [handoff.document, manufacturerPdf],
      aliases: [
        { alias: 'Sensor de chuva', specCode: 'RAIN_SENSOR', approved: true },
        { alias: 'Faróis Full LED', specCode: 'FULL_LED', approved: true },
        { alias: 'Potência máxima', specCode: 'POWER', approved: true },
        { alias: 'Torque máximo', specCode: 'TORQUE', approved: true },
      ],
      binaryCatalog: ['RAIN_SENSOR', 'FULL_LED', 'FOG_LIGHT'],
      budgetUsd: 2,
    });
    expect(result.telemetry.deterministicMatches).toBe(4);
    expect(result.specs.some((s) => s.specCode === 'FOG_LIGHT')).toBe(false);
    expect(result.specs.find((s) => s.specCode === 'POWER')?.value).toBe(176);
    expect(result.specs.find((s) => s.specCode === 'TORQUE')?.value).toBe(270);
    expect(result.changes.length).toBe(4);
  });
});
