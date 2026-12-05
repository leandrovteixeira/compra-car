import { describe, expect, it } from 'vitest';
import { buildCompleteConfiguratorEquipmentReport } from './configurator-complete-capture';
import { LONGITUDE_MY2027_EQUIPMENT } from './configurator-longitude-full-equipment.test';

const input = {
  identity: {
    brand: 'Jeep', model: 'Compass', version: 'COMPASS LONGITUDE FLEX 2027',
    modelYear: 2027, market: 'BR',
  },
  sourceUrl: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21#versao',
  observedAt: '2026-12-04T12:00:00Z',
  equipmentLabels: LONGITUDE_MY2027_EQUIPMENT,
  selectedTrimConfirmed: true, equipmentRefreshConfirmed: true,
  locationCity: 'São Paulo',
  vehiclePriceText: 'VALOR INDISPONÍVEL NO MOMENTO',
} as const;

describe('complete 53-line configurator evidence capture into Spec Agent input', () => {
  it('keeps all 52 distinct equipment candidates and one MY metadata row', () => {
    const result = buildCompleteConfiguratorEquipmentReport(input);
    expect(result.sourceCount).toBe(53);
    expect(result.metadataCount).toBe(1);
    expect(result.equipmentCount).toBe(52);
    expect(result.duplicateCount).toBe(0);
    expect(result.normalizedObservations).toHaveLength(52);
    expect(result.normalizedObservations.every(x => x.identity.modelYear === 2027)).toBe(true);
    expect(result.normalizedObservations.every(x => x.sourceUrl.includes('jeep.com.br'))).toBe(true);
    expect(result.price).toEqual({ status: 'UNAVAILABLE', value: null });
    expect(result.canonicalWrites).toBe(0);
    expect(result.decompositionHints.some(x => x.label.includes('aro 18'))).toBe(true);
  });
  it('rejects unconfirmed trim/refresh, even if a list exists', () => {
    expect(() => buildCompleteConfiguratorEquipmentReport({
      ...input, selectedTrimConfirmed: false,
    })).toThrow('CONFIGURATOR_CAPTURE_NOT_VERIFIED');
    expect(() => buildCompleteConfiguratorEquipmentReport({
      ...input, equipmentRefreshConfirmed: false,
    })).toThrow('CONFIGURATOR_CAPTURE_NOT_VERIFIED');
  });
  it('does not deduplicate similar headlamp names without a canonical decision', () => {
    const result = buildCompleteConfiguratorEquipmentReport(input);
    const headlights = result.normalizedObservations.map(x => x.itemLabel).filter(x =>
      /(?:comutação|acendimento) automátic[oa] dos faróis/iu.test(x));
    expect(headlights).toHaveLength(2);
  });
  it('does not permit missing city context or invented price values', () => {
    expect(() => buildCompleteConfiguratorEquipmentReport({
      ...input, locationCity: '',
    })).toThrow('CONFIGURATOR_LOCATION_MISSING');
  });
});
