import { describe, expect, it } from 'vitest';
import { suggestEquipmentComponents } from './configurator-equipment-components';

describe('compound manufacturer equipment is proposed, never canonicalized automatically', () => {
  it('preserves source and extracts wheel + tire dimensions conservatively', () => {
    const label = "Rodas em liga aro 18'' e pneus 225/55";
    const hints = suggestEquipmentComponents(label);
    expect(hints.map(h => [h.key, h.value])).toEqual([
      ['WHEEL_MATERIAL', 'alloy'],
      ['WHEEL_DIAMETER', 18],
      ['TIRE_SECTION_WIDTH', 225],
      ['TIRE_ASPECT_RATIO', 55],
    ]);
    expect(hints.every(h => h.originalLabel === label &&
      h.status === 'CANDIDATE_REQUIRES_CANONICAL_MATCH')).toBe(true);
  });
  it('splits six airbags into count and declared types', () => {
    const hints = suggestEquipmentComponents('Seis airbags (Frontais, laterais e de cortina)');
    expect(hints.map(h => h.key)).toEqual([
      'AIRBAG_COUNT', 'FRONT_AIRBAGS', 'SIDE_AIRBAGS', 'CURTAIN_AIRBAGS',
    ]);
  });
  it('identifies media, digital cluster and transmission values with explicit units', () => {
    expect(suggestEquipmentComponents('Central multimídia de 10,1"')[0]?.value).toBe(10.1);
    expect(suggestEquipmentComponents('Painel de instrumentos Full Digital e HD de 10,25"')[0]?.value).toBe(10.25);
    expect(suggestEquipmentComponents('Câmbio automático de 6 marchas')[0]?.value).toBe(6);
  });
  it('does not infer an equivalent canonical field from similar headlight labels', () => {
    expect(suggestEquipmentComponents('Comutação automática dos faróis')).toEqual([]);
    expect(suggestEquipmentComponents('Acendimento automático dos faróis')).toEqual([]);
  });
});
