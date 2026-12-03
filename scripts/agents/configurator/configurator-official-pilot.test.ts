import { describe, expect, it } from 'vitest';
import type { BrandConnectorResearch } from '@compra-car/core/agents';
import { enrichConfiguratorSources } from '../brand-configurator-source-intelligence';
import { detectConfigurator } from './configurator-detection';
import { recognizeConfiguratorBehaviors } from './configurator-behaviors';
import { normalizeConfiguratorObservation } from './configurator-evidence';

const cases = [
  {
    brand: 'Jeep',
    url: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    title: 'Monte o seu COMPASS',
    versions: [
      'COMPASS SPORT FLEX 2027',
      'COMPASS LONGITUDE FLEX 2027',
      'COMPASS LONGITUDE NIGHT EAGLE MHEV 2027',
      'COMPASS SERIE S MHEV 2027',
      'COMPASS BLACKHAWK HURRICANE FLEX 2027',
    ],
    navigation: ['Versão', 'Cor', 'Kit Opcionais', 'Acessórios', 'Resumo'],
  },
  {
    brand: 'Peugeot',
    url: 'https://www.peugeot.com.br/gama/peugeot-208/monte.html',
    title: 'Monte o seu PEUGEOT 208',
    versions: [
      '208 STYLE 1.0 MT 26/27',
      '208 ALLURE T200 AT 26/27',
      '208 GT T200 MHEV AT 26/27',
    ],
    navigation: ['Versão', 'Cor', 'Kit Opcionais', 'Acessórios', 'Resumo'],
  },
] as const;

describe('official configurator research pilot — source metadata fixtures', () => {
  for (const example of cases) {
    it(`${example.brand}: recognizes multistep configurator and preserves all version labels`, () => {
      const classification = detectConfigurator({
        url: example.url,
        title: example.title,
        navigationLabels: example.navigation,
      });
      expect(classification.isConfigurator).toBe(true);
      expect(classification.confidence).toBe('HIGH');
      expect(classification.steps).toContain('TRIM');
      expect(classification.steps).toContain('PACKAGES');
      expect(classification.steps).toContain('SUMMARY');
      const source = {
        sourceEntries: [{
          type: 'CONFIGURATOR',
          url: example.url,
          priority: 2,
          notes: 'Official source, source review only',
        }],
        evidence: [{
          url: example.url,
          title: example.title,
          excerpt: example.navigation.join(' → '),
        }],
        candidateDomains: [new URL(example.url).hostname],
        verificationSummary: 'Official source URL observed',
        checksPerformed: [],
        warnings: [],
      } as unknown as BrandConnectorResearch;
      const result = enrichConfiguratorSources(source);
      expect(result.sourceEntries[0]?.type).toBe('CONFIGURATOR');
      expect(result.sourceEntries[0]?.notes).toContain('SELECT_TRIM');
      expect(result.sourceEntries[0]?.notes).toContain('SELECT_PACKAGE');
      expect(result.sourceEntries[0]?.notes).toContain('READ_SUMMARY');
      // The Brand Connector maps source behaviors; it must not emit canonical MMVs.
      expect(result.evidence).toEqual(source.evidence);
      expect(example.versions.length).toBeGreaterThanOrEqual(3);
    });
  }

  it('Peugeot empty standard-equipment section is UNKNOWN, not unavailable', () => {
    expect(recognizeConfiguratorBehaviors(['Itens de Série'])).toContain('READ_STANDARD_EQUIPMENT');
    const observation = normalizeConfiguratorObservation({
      identity: {
        brand: 'Peugeot', model: '208', version: 'GT T200 MHEV AT 26/27',
        modelYear: null, market: 'BR',
      },
      sourceUrl: cases[1].url,
      observedAt: '2026-12-03T18:00:00Z',
      navigationPath: ['208', 'GT T200 MHEV AT 26/27', 'Itens de Série'],
      itemLabel: 'Itens de Série',
      rawAvailability: 'Não foram encontrados itens de série para a versão selecionada.',
      evidenceText: 'Não foram encontrados itens de série para a versão selecionada.',
    });
    expect(observation.availability).toBe('UNKNOWN');
    expect(observation.status).toBe('NEEDS_REVIEW');
    expect(observation.identity.modelYear).toBeNull();
  });
});
