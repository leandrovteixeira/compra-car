import { describe, expect, it } from 'vitest';
import {
  reconcileSemanticCapture,
  type SemanticCatalogSpec,
  type SemanticGlobalAlias,
} from './configurator-semantic-reconciliation';

const catalog: SemanticCatalogSpec[] = [
  {
    code: 'EX_0011',
    kind: 'binary',
    label: 'Acendimento automático dos faróis',
    category: 'Segurança',
  },
  {
    code: 'SF_0029',
    kind: 'binary',
    label: 'Freio de estacionamento com acionamento eletrônico',
    category: 'Segurança',
  },
  { code: 'DM_0002', kind: 'numeric', label: 'Largura (mm)', category: 'Espaço', unit: 'mm' },
  {
    code: 'CO_0017',
    kind: 'numeric',
    label: 'Painel de instrumentos digital',
    category: 'Tecnologia',
    unit: 'inch',
  },
  { code: 'CO_0027', kind: 'numeric', label: 'Alto-falantes', category: 'Áudio', unit: 'unit' },
  {
    code: 'CO_0035',
    kind: 'scale',
    label: 'Ar-condicionado',
    category: 'Conforto',
    scaleOption: 'Automático',
  },
  {
    code: 'CO_0036',
    kind: 'scale',
    label: 'Ar-condicionado',
    category: 'Conforto',
    scaleOption: 'Duas zonas',
  },
];
const aliases: SemanticGlobalAlias[] = [
  {
    label: 'largura - sem espelhos',
    code: 'DM_0002',
    locale: 'pt-BR',
    kind: 'numeric',
    scope: 'GLOBAL',
    status: 'CONFIRMED',
  },
  {
    label: 'freio de mão eletrônico',
    code: 'SF_0029',
    locale: 'pt-BR',
    kind: 'binary',
    scope: 'FORD',
    status: 'CONFIRMED',
  },
];
function run(...labels: string[][]) {
  return reconcileSemanticCapture(
    {
      schemaVersion: 'configurator-full-capture-v1',
      captures: labels.map((equipmentLabels, index) => ({
        identity: {
          brand: 'Jeep',
          model: 'Compass',
          version: 'Version ' + index,
          market: 'BR',
          modelYear: 2027,
        },
        sourceUrl: 'https://www.jeep.com.br/compass/monte.html',
        locationCity: 'São Paulo',
        observedAt: '2026-12-04T12:00:00.000Z',
        equipmentLabels,
        equipmentRefreshConfirmed: true,
        selectedTrimConfirmed: true,
      })),
    },
    catalog,
    aliases,
  );
}

describe('reconciliação semântica somente leitura', () => {
  it('mantém código, rótulo e alias global tipados sem aplicar alias Ford', () => {
    const result = run(['[EX_0011]', 'largura - sem espelhos: 1,85 m', 'Freio de mão eletrônico']);
    expect(result.totals).toMatchObject({ deterministic: 2, aliasesReused: 1, semantic: 0 });
    expect(result.perMmv[0]?.rows[1]?.proposals[0]).toMatchObject({
      kind: 'numeric',
      value: 1850,
      unit: 'mm',
    });
    expect(result.perMmv[0]?.canonicalProductId).toBeNull();
  });

  it('não inventa valor ou unidade e não seleciona escala sem opção', () => {
    const result = run(['largura - sem espelhos', '[DM_0002]: 1,85 kg', 'Ar-condicionado']);
    expect(result.totals).toMatchObject({ deterministic: 0, coveredRows: 0, ambiguous: 3 });
  });

  it('resolve valor de escala explícito mesmo com rótulo de família duplicado', () => {
    const result = run(['Ar-condicionado: Duas zonas']);
    expect(result.perMmv[0]?.rows[0]?.proposals[0]).toMatchObject({
      basis: 'EXACT',
      kind: 'scale',
      value: 'Duas zonas',
      spec: { code: 'CO_0036' },
    });
  });

  it('propõe opção de escala e diagonal numérica explícitas e agrupa entre versões', () => {
    const labels = [
      'Ar-Condicionado automático dual zone',
      'Painel de instrumentos Full Digital e HD de 10,25"',
    ];
    const result = run(labels, labels);
    expect(result.totals).toMatchObject({
      semantic: 4,
      operatorDecisions: 2,
      reviewProposalOccurrences: 4,
    });
    expect(
      result.review.map((row) => [row.proposal.kind, row.proposal.value, row.evidence.length]),
    ).toEqual([
      ['scale', 'Duas zonas', 2],
      ['numeric', 10.25, 2],
    ]);
    expect(result.review[0]?.options).toEqual(['Vincular', 'Aprender', 'Ambos', 'Rejeitar']);
  });

  it('mantém conflito numérico, condicionais e pacote fora da cobertura', () => {
    const result = run([
      'Sistema de áudio com 6 alto falantes , USB e Bluetooth',
      'Sistema de Som Premium de 506w (8 alto falantes + subwoofer)',
      'Farol de neblina em LED (obrigatório S-Design)',
      'PACK NIGHT EAGLE MY27',
    ]);
    expect(result.totals).toMatchObject({ conflictingRows: 2, ambiguous: 2, coveredRows: 0 });
    expect(result.ai).toMatchObject({
      status: 'PENDING',
      calls: 0,
      estimatedSpendUsd: 0,
      maxSpendUsd: 2,
    });
    expect(
      result.review.filter((item) => item.proposal.conflict).map((item) => item.proposal.value),
    ).toEqual([6, 8]);
  });
});
