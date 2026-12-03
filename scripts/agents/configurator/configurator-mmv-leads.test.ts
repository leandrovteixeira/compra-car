import { describe, expect, it } from 'vitest';
import {
  projectConfiguratorMmvLeads, assertMmvResolutionBeforeSpecHandoff,
} from './configurator-mmv-leads';

describe('configurator → MMV Agent identity handoff', () => {
  it('creates non-persistable Jeep 2027 leads from discovered trim choices', () => {
    const leads = projectConfiguratorMmvLeads({
      brand: 'Jeep', model: 'Compass', market: 'BR',
      sourceUrl: 'https://www.jeep.com.br/compass/monte.html',
      trims: [
        { label: 'COMPASS SPORT FLEX 2027', selectorId: 'sport', modelYear: 2027 },
        { label: 'COMPASS LONGITUDE FLEX 2027', selectorId: 'longitude', modelYear: 2027 },
      ],
    });
    expect(leads).toHaveLength(2);
    expect(leads.every((lead) => lead.cannotCreateProduct)).toBe(true);
    expect(leads[0]?.identity.officialVersionLabel).toBe('COMPASS SPORT FLEX 2027');
    expect(leads[0]?.identity.discriminator.propulsion).toBeNull();
  });
  it('preserves unresolved Peugeot 26/27 MY rather than synthesizing 2027', () => {
    const [lead] = projectConfiguratorMmvLeads({
      brand: 'Peugeot', model: '208', market: 'BR',
      sourceUrl: 'https://www.peugeot.com.br/gama/peugeot-208/monte.html',
      trims: [{ label: '208 GT T200 MHEV AT 26/27', selectorId: 'gt', modelYear: null }],
    });
    expect(lead?.observedModelYear).toBeNull();
    expect(() => assertMmvResolutionBeforeSpecHandoff({
      candidate: { brand: 'Peugeot', model: '208', version: '208 GT T200 MHEV AT 26/27', modelYear: null, market: 'BR' },
      resolved: { brand: 'Peugeot', model: '208', version: '208 GT T200 MHEV AT 26/27', modelYear: 2027, productId: 'p1' },
    })).toThrow('CONFIGURATOR_MMV_RESOLUTION_REQUIRED');
  });
});
