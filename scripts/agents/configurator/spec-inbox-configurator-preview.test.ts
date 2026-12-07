import { describe, expect, it } from 'vitest';
import { selectConfiguratorReviewProposals } from './spec-inbox-configurator-review';
import {
  previewInboxSpecWithConfigurator,
  type SpecInboxConfiguratorSnapshot,
} from './spec-inbox-configurator-preview';

const sourceUrl = 'https://fabricante.example/configurador?mvs=SPORT27';
const capture = {
  identity: {
    market: 'BR',
    brand: 'Fabricante',
    model: 'Modelo',
    version: 'MODELO SPORT 2027',
    modelYear: 2027,
  },
  locationCity: 'São Paulo',
  observedAt: '2026-12-04T13:22:37Z',
  selectedTrimConfirmed: true,
  equipmentRefreshConfirmed: true,
  sourceUrl,
  equipmentSourceUrl: 'https://fabricante.example/equipamentos?mvs=SPORT27',
  manufacturerVersionCode: 'SPORT27',
  equipmentLabels: [
    'MODEL YEAR 2027',
    'Câmbio automático de 6 marchas',
    'Motor Turbo Flex com 176 cv de potência',
    'Faróis Full LED com assinatura em LED',
    'Farol de neblina em LED (obrigatório S-Design)',
    'Controle de Tração',
  ],
};
const batch = { schemaVersion: 'configurator-full-capture-v1', captures: [capture] };
const snapshot: SpecInboxConfiguratorSnapshot = {
  target: {
    productId: '1',
    brand: 'Fabricante',
    model: 'Modelo',
    version: 'SPORT 2027',
    modelYear: 2027,
  },
  manufacturerVersionCode: 'SPORT27',
  aliases: [],
  catalog: [
    {
      code: 'PW_0020',
      kind: 'numeric',
      label: 'Número de velocidades',
      category: 'Motor',
      unit: 'unit',
    },
    {
      code: 'PW_1045',
      kind: 'scale',
      label: 'Transmissão',
      category: 'Motor',
      scaleOption: 'Automática (AT)',
    },
    { code: 'PW_0011', kind: 'numeric', label: 'Potência máxima', category: 'Motor', unit: 'cv' },
    { code: 'PW_0006', kind: 'scale', label: 'Turbo', category: 'Motor', scaleOption: 'Turbo' },
    {
      code: 'PW_0007',
      kind: 'scale',
      label: 'Turbo',
      category: 'Motor',
      scaleOption: 'Turbo com injeção direta',
    },
    {
      code: 'PW_FUEL_003',
      kind: 'scale',
      label: 'Tipo de combustível',
      category: 'Motor',
      scaleOption: 'Flex fuel',
    },
    {
      code: 'EX_0009',
      kind: 'scale',
      label: 'Faróis dianteiros em LED',
      category: 'Luzes',
      scaleOption: 'Full LED',
    },
    {
      code: 'SF_0017',
      kind: 'binary',
      label: 'Controle eletrônico de tração',
      category: 'Segurança',
    },
  ],
  pdf: {
    runId: 'run-test',
    sourceUrl: 'https://fabricante.example/ficha.pdf',
    documentSha256: 'a'.repeat(64),
    claims: [
      {
        ordinal: 1,
        page: 1,
        label: 'transmission',
        rawValue: '6',
        kind: 'numeric',
        unit: 'marchas automático',
        sourceExcerpt: 'Câmbio automático de 6 marchas',
      },
    ],
  },
};

describe('Spec Inbox preview with the complete Browser Worker capture', () => {
  it('omits equivalent prior findings and keeps only proven standard proposals', () => {
    const preview = previewInboxSpecWithConfigurator(batch, snapshot);
    const selected = selectConfiguratorReviewProposals(preview, [
      {
        proposal: {
          candidateCodes: ['PW_0020'],
          rawValue: '6,0',
          kind: 'numeric',
          inputUnit: 'marchas',
        },
      },
      {
        proposal: {
          candidateCodes: ['PW_0006', 'PW_FUEL_003'],
          rawValue: 'Turbo Flex',
          kind: 'binary',
        },
      },
    ]);
    expect(selected.map(({ code }) => code)).toEqual([
      'PW_1045',
      'PW_0011',
      'PW_0006',
      'PW_FUEL_003',
      'EX_0009',
      'SF_0017',
    ]);
    expect(selected.every(({ row }) => row.evidence.availability === 'STD')).toBe(true);
  });

  it('preserves source scope, decomposes values and skips conditional equipment', () => {
    const result = previewInboxSpecWithConfigurator({ batch }, snapshot);
    expect(result.canonicalWrites).toBe(0);
    expect(result.summary).toMatchObject({
      capturedEquipment: 5,
      standardEquipment: 4,
      conditionalEquipment: 1,
      integral: 3,
      partial: 1,
      absent: 1,
      configuratorSuggestions: 7,
      combinedUniqueCodes: 7,
      aliasProposals: 1,
    });
    expect(result.pdf[0]?.candidateCodes).toEqual(['PW_0020', 'PW_1045']);
    expect(result.suggestions).toContainEqual(
      expect.objectContaining({
        code: 'PW_1045',
        source: 'CONFIGURATOR',
        proposedValue: 'Automática (AT)',
      }),
    );
    const pdfTransmission = result.suggestions.find(
      (item) => item.code === 'PW_1045' && item.source === 'PDF',
    );
    expect(pdfTransmission).toMatchObject({ sourceValue: '6', sourceKind: 'numeric' });
    expect(pdfTransmission).not.toHaveProperty('proposedValue');
    expect(result.suggestions.some((item) => item.code === 'PW_0007')).toBe(false);
    expect(result.equipment[3]).toMatchObject({
      availabilityCondition: capture.equipmentLabels[4],
      evidence: { availability: 'UNKNOWN', sourceUrl, identity: capture.identity },
      equipmentSourceUrl: capture.equipmentSourceUrl,
      coverage: 'ABSENT',
    });
    expect(result.aliasProposals[0]).toMatchObject({ code: 'SF_0017', decision: 'PENDING_REVIEW' });
  });

  it('refuses a mismatched manufacturer version or an unverified refresh', () => {
    expect(() =>
      previewInboxSpecWithConfigurator(batch, { ...snapshot, manufacturerVersionCode: 'OTHER' }),
    ).toThrow('SPEC_CONFIGURATOR_TARGET_UNVERIFIED');
    expect(() =>
      previewInboxSpecWithConfigurator(
        {
          ...batch,
          captures: [{ ...capture, equipmentRefreshConfirmed: false }],
        },
        snapshot,
      ),
    ).toThrow('SPEC_CONFIGURATOR_TARGET_UNVERIFIED');
  });
});
