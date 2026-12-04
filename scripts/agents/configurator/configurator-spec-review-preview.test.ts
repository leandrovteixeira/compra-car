import { describe, expect, it } from 'vitest';
import { reconcileSemanticCapture } from './configurator-semantic-reconciliation';
import {
  prepareSemanticReview,
  previewSpecReviewSelection,
  type ReviewQaSnapshot,
} from './configurator-spec-review-preview';
import { renderSemanticReviewPreview } from './configurator-spec-review-cli';

const specs = [
  {
    code: 'SF_0029',
    kind: 'binary',
    label: 'Freio de estacionamento com acionamento eletrônico',
    category: 'Segurança',
  },
  { code: 'CO_0027', kind: 'numeric', label: 'Alto-falantes', category: 'Áudio', unit: 'unit' },
] as const;
const ids = ['Sport', 'Longitude'].map((version) => ({
  market: 'BR',
  brand: 'Jeep',
  model: 'Compass',
  version,
  modelYear: 2027,
}));
const qa: ReviewQaSnapshot = {
  mmvs: ids.map((id, index) => ({
    ...id,
    mmvId: 'mmv' + index,
    productId: 'product' + index,
    status: 'ACTIVE',
    yearStatus: 'ACTIVE',
    productActive: true,
  })),
  identityAliases: [],
  specs: specs.map((spec, index) => ({
    ...spec,
    id: 'field' + index,
    active: true,
    unit: 'unit' in spec ? spec.unit : null,
    categoryKey: spec.label,
    scaleOption: null,
    scaleFamilyId: null,
  })),
  gaps: { catalogCount: 2, activeCount: 2, matches: [] },
};
function report(labels: string[][]) {
  return reconcileSemanticCapture(
    {
      schemaVersion: 'configurator-full-capture-v1',
      captures: labels.map((equipmentLabels, index) => ({
        identity: ids[index],
        equipmentLabels,
        sourceUrl: 'https://www.jeep.com.br/compass/monte.html',
        selectedTrimConfirmed: true,
        equipmentRefreshConfirmed: true,
        locationCity: 'São Paulo',
        observedAt: '2026-12-04T12:00:00Z',
      })),
    },
    specs,
    [],
  );
}
const brake = 'Freio de estacionamento eletrônico';

describe('prévia de revisão Spec Agent', () => {
  it('aprende alias global em separado e vincula somente o MMV selecionado em Ambos', () => {
    const result = prepareSemanticReview(report([[brake], [brake]]), qa);
    const item = result.cases[0]!;
    const first = item.individualLinks[0]!;
    const alias = item.aliasDrafts[0]!;
    expect(item.queueItem.status).toBe('WAITING');
    expect(item.individualLinks.map((link) => link.productId)).toEqual(['product0', 'product1']);
    expect(
      previewSpecReviewSelection(item, { action: 'Aprender', aliasKey: alias.key }),
    ).toMatchObject({
      link: null,
      globalAlias: { scope: { sourceContextKey: 'GLOBAL' } },
      executable: false,
      requiresAuthenticatedOperatorApproval: true,
    });
    expect(
      previewSpecReviewSelection(item, { action: 'Ambos', mmvKey: first.key, aliasKey: alias.key }),
    ).toMatchObject({
      link: { productId: 'product0' },
      globalAlias: { key: alias.key },
      executable: false,
    });
    expect(() =>
      previewSpecReviewSelection(item, {
        action: 'Aprender',
        aliasKey: alias.key,
        mmvKey: first.key,
      }),
    ).toThrow('REVIEW_SELECTION_SCOPE_MISMATCH');
    expect(
      previewSpecReviewSelection(item, { action: 'Vincular', mmvKey: item.individualLinks[1]!.key })
        .globalAlias,
    ).toBeNull();
  });
  it('não propaga a evidência de uma versão que não está no agrupamento', () => {
    const input = report([[brake], ['Equipamento distinto']]);
    const result = prepareSemanticReview(input, qa);
    const item = result.cases.find((entry) => entry.aliasDrafts.length)!;
    expect(item.distinctMmvs).toBe(1);
    expect(() =>
      previewSpecReviewSelection(item, { action: 'Vincular', mmvKey: result.perMmv[1]!.key }),
    ).toThrow('REVIEW_MMV_TARGET_NOT_ELIGIBLE');
    input.review[0]!.evidence[0] = input.perMmv[1]!.rows[0]!.evidence;
    expect(() => prepareSemanticReview(input, qa)).toThrow('SEMANTIC_GROUP_MEMBERSHIP_MISMATCH');
  });
  it('recusa outro ano e bloqueia reutilização do mesmo produto em duas capturas', () => {
    const input = report([[brake], [brake]]);
    const otherYear = prepareSemanticReview(input, {
      ...qa,
      mmvs: qa.mmvs.map((mmv) => ({ ...mmv, modelYear: 2026 })),
    });
    expect(otherYear.totals.resolvedMmvs).toBe(0);
    expect(otherYear.perMmv.every((m) => m.state === 'MY_PRODUCT_NOT_CONFIRMED')).toBe(true);
    expect(() =>
      prepareSemanticReview(input, {
        ...qa,
        mmvs: qa.mmvs.map((mmv) => ({ ...mmv, productId: 'same' })),
      }),
    ).toThrow('CROSS_MMV_PRODUCT_REUSE');
  });
  it('preserva 6 e 8 alto-falantes com valores numéricos, liga compostos pela evidência e bloqueia seleção', () => {
    const result = prepareSemanticReview(
      report([
        [
          'Sistema de áudio com 6 alto falantes , USB e Bluetooth',
          'Sistema de Som Premium de 506w (8 alto falantes + subwoofer)',
        ],
      ]),
      qa,
    );
    const conflicted = result.cases.filter((item) => item.conflict);
    expect(conflicted.map((item) => item.individualLinks[0]!.suggestedValue)).toEqual([
      { kind: 'numeric', value: 6, unit: 'unit', editable: false },
      { kind: 'numeric', value: 8, unit: 'unit', editable: false },
    ]);
    expect(conflicted.map((item) => item.queueItem.businessKey)).toContain(
      result.interpretiveOrder[0]?.businessKey,
    );
    const speaker6 = conflicted[0]!.individualLinks[0]!;
    expect(
      result.cases.filter((item) =>
        item.individualLinks.some((link) =>
          link.evidence.some((e) => e.id === speaker6.evidence[0]!.id),
        ),
      ).length,
    ).toBeGreaterThan(1);
    expect(() =>
      previewSpecReviewSelection(conflicted[0]!, { action: 'Vincular', mmvKey: speaker6.key }),
    ).toThrow('REVIEW_MMV_TARGET_NOT_ELIGIBLE');
  });
  it('bloqueia CREATE e escapa evidência na prévia HTML', () => {
    const result = prepareSemanticReview(
      report([['Reconhecimento de placas de trânsito', 'Texto <script>alert(1)</script>']]),
      qa,
    );
    expect(result.cases[0]?.catalogGap).toEqual({
      status: 'NO_EQUIVALENT_IN_QA_SEARCH',
      creationAllowed: false,
    });
    expect(renderSemanticReviewPreview(result)).toContain('&lt;script&gt;');
    expect(renderSemanticReviewPreview(result)).not.toContain('<script>');
  });
});
