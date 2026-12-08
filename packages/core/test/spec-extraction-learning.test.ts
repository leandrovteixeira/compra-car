import { describe, expect, it } from 'vitest';
import { extractionReviewOptions27 } from '../src/agents/spec-extraction-review';
import {
  replaySpecExtraction27,
  type SpecExtractionRule27,
} from '../src/agents/spec-extraction-learning';

const evidence = (version: string, hash: string, locator = 'página 1') => ({
  url: 'https://www.jeep.com.br/' + version,
  sha256: hash,
  locator,
});
const sport = evidence(
  'content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/sport-flex-my27.pdf',
  'bb67ceda024da034bf779e2b74fa2d9aa4106a8d1db858d06a6e6b96415bacff',
);
const longitude = evidence(
  'content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/longitude-flex-my27.pdf',
  '8a2cfae657ef5304aa18166188bed6866510333a217741a5f9bcb881276220b2',
);
const capture = evidence(
  'compass/monte.html?mvs=675CD21&year=2027',
  'b'.repeat(64),
  'equipamentos de série',
);
const height = {
  decisionId: 'pilot-height',
  evidence: sport,
  method: 'PDF_VERIFIED_TEXT',
  structure: 'technical-table',
  anchor: 'Altura do veículo',
  target: { code: 'DM_0003', kind: 'numeric', unit: 'mm' },
  transform: 'PT_INTEGER',
} as const satisfies SpecExtractionRule27;
const technical = {
  method: height.method,
  structure: height.structure,
  label: height.anchor,
  identityVerified: true,
  availability: 'TECHNICAL_DATA',
} as const;
const equipment = {
  method: 'HTML_CAPTURE',
  structure: 'standard-equipment-list',
  identityVerified: true,
  availability: 'STANDARD',
  evidence: capture,
} as const;

describe('Spec extraction learning replay', () => {
  it.each([
    ['ALTURA DO VEÍCULO (MM): 1.632 / ALTURA DO SOLO (MM): 192,1', '1632'],
    ['ALTURA DO VEÍCULO (MM.): 1.628 / ALTURA DO SOLO (MM.): 205', '1628'],
    ['ALTURA DO SOLO (MM): 205', undefined],
    ['ALTURA DO SOLO (MM): 205 / ALTURA DO VEÍCULO (MM): 1.628', '1628'],
    ['ALTURA DO SOLO (MM): 1.629 / ALTURA DO VEÍCULO (MM): 1.628', '1628'],
    ['ALTURA DO VEÍCULO (MM): 1.628 / ALTURA DO VEÍCULO (MM): 1.629', undefined],
  ])('replays only the exact vehicle-height field in %s', (excerpt, expected) => {
    const option = extractionReviewOptions27('PDF_VERIFIED_TEXT', excerpt)[0];
    const rule = { ...height, anchor: 'ALTURA DO VEÍCULO (MM)' };
    expect(option?.anchor).toBe(expected ? rule.anchor : undefined);
    const result = option && replaySpecExtraction27([rule], {
      ...technical, evidence: longitude, label: option.anchor, literal: option.literal,
    })[0];
    expect(result?.rawValue).toBe(expected);
  });
  it('derives review controls from official source excerpts', () => {
    expect(extractionReviewOptions27('PDF_VERIFIED_TEXT', 'ALTURA DO VEÍCULO (MM.): 1.628 / ALTURA DO SOLO (MM.): 205')[0]?.literal).toBe('1.628');
    expect(extractionReviewOptions27('HTML_CAPTURE', 'Rodas em liga aro 18\'\' e pneus 225/55').map(x=>x.target.code))
      .toEqual(['EX_0002','EX_0004']);
    expect(extractionReviewOptions27('HTML_CAPTURE', 'Faróis Full LED').map(x=>x.target.code)).toEqual(['EX_0009']);
    expect(extractionReviewOptions27('HTML_CAPTURE', 'Câmera de estacionamento traseira').map(x=>x.target.code)).toEqual(['SF_0034']);
    expect(extractionReviewOptions27('HTML_CAPTURE', 'Pacote Full LED')).toEqual([]);
  });
  it.each([
    [sport, '1.637', '1.632'],
    [longitude, '1.629', '1.628'],
  ])(
    'reads the current document independently of the previous transcription',
    (source, previous, literal) => {
      const [row] = replaySpecExtraction27([height], { ...technical, evidence: source, literal });
      expect(row).toMatchObject({
        code: 'DM_0003',
        rawValue: literal.replace('.', ''),
        extractionDecisionId: height.decisionId,
        evidence: source,
        requiresReview: true,
      });
      expect(row?.rawValue).not.toBe(previous.replace('.', ''));
    },
  );

  it('rejects identity, layout, method and evidence mismatches, and does not guess from a composite measurement', () => {
    const source = { ...technical, evidence: longitude, literal: '1.628' };
    for (const invalid of [
      { ...source, identityVerified: false },
      { ...source, structure: 'other-layout' },
      { ...source, method: 'HTML_CAPTURE' as const },
      { ...source, evidence: { ...longitude, sha256: '' } },
      { ...source, literal: '1.628 / altura do solo: 205' },
    ])
      expect(replaySpecExtraction27([height], invalid)).toEqual([]);
  });

  it('recovers omitted equipment only from independent standard evidence', () => {
    const pdfEquipment = {
      ...equipment,
      method: 'PDF_VERIFIED_TEXT',
      evidence: sport,
    } as const;
    const rules = [
      { anchor: 'Faróis Full LED', option: 'Full LED', code: 'EX_0009' },
      { anchor: 'Câmera de estacionamento traseira', option: 'Câmera de ré', code: 'SF_0034' },
    ].map(({ anchor, option, code }) => ({
      ...height,
      ...pdfEquipment,
      decisionId: 'pilot-' + code,
      anchor,
      transform: 'SCALE_OPTION' as const,
      option,
      target: { code, kind: 'scale' as const, unit: null },
    }));
    for (const rule of rules) {
      const source = { ...pdfEquipment, label: rule.anchor, literal: rule.anchor };
      expect(replaySpecExtraction27(rules, source)).toHaveLength(1);
      expect(replaySpecExtraction27(rules, { ...source, availability: 'PACKAGE' })).toEqual([]);
    }
    expect(
      replaySpecExtraction27(rules, { ...pdfEquipment, label: '6 airbags', literal: '6 airbags' }),
    ).toEqual([]);
  });

  it('separates a compound capture and refuses conflicting mappings to the same spec', () => {
    const anchor = 'Rodas em liga aro';
    const source = { ...equipment, label: anchor, literal: "18'' e pneus 225/55" };
    const diameter = {
      ...height,
      ...equipment,
      anchor,
      transform: 'WHEEL_DIAMETER',
      target: { code: 'EX_0002', kind: 'numeric', unit: 'inch' },
    } as const;
    const width = {
      ...diameter,
      transform: 'TIRE_WIDTH',
      target: { code: 'EX_0004', kind: 'numeric', unit: 'mm' },
    } as const;
    expect(
      replaySpecExtraction27([diameter, width], source).map(({ code, rawValue }) => [
        code,
        rawValue,
      ]),
    ).toEqual([
      ['EX_0002', '18'],
      ['EX_0004', '225'],
    ]);
    expect(replaySpecExtraction27([diameter], { ...source, literal: '18/55' })).toEqual([]);
    expect(
      replaySpecExtraction27(
        [diameter, { ...width, target: { ...width.target, code: 'EX_0002' } }],
        source,
      ),
    ).toEqual([]);
  });
});
