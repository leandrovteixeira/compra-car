import { describe, expect, it } from 'vitest';
import { fipeDatedVersionMatches, fipeModelPriority } from '../fipe-agent-pilot';

const versions = [
  ['Sport Flex 2027', 'COMPASS SPORT T270 1.3 TB 4x2 Flex Aut.', 'Flex'],
  ['Longitude Flex 2027', 'Compass Longitude T270 1.3 Turbo Flex Aut.', 'Flex'],
  ['Blackhawk Hurricane Flex 2027', 'Compass Blackhawk Hurricane 2.0 TB Flex Aut.', 'Flex'],
  ['Longitude Night Eagle MHEV 2027', 'Compass Longitude Night Eagle MHEV 1.3 TB Aut.', 'Híbrido'],
  ['Série S MHEV 2027', 'Compass Série S MHEV 1.3 TB Aut.', 'Híbrido'],
] as const;

describe('FIPE equivalence with a commercial model-year suffix', () => {
  it.each(versions)('only matches the corresponding version for %s', (version, expected, fuel) => {
    for (const [, label, observedFuel] of versions) {
      expect(
        fipeDatedVersionMatches({
          model: 'Compass',
          version,
          label,
          fuel: observedFuel,
          modelYear: 2027,
        }),
      ).toBe(label === expected);
    }
    expect(
      fipeDatedVersionMatches({
        model: 'Compass',
        version,
        label: expected,
        fuel,
        modelYear: 2026,
      }),
    ).toBe(false);
  });

  it('requires the published fuel even when the FIPE description says Flex', () => {
    const [version, label] = versions[0];
    expect(
      fipeDatedVersionMatches({
        model: 'Compass',
        version,
        label,
        fuel: 'Diesel',
        modelYear: 2027,
      }),
    ).toBe(false);
  });

  it('gives the model listing the same priority with and without the model year suffix', () => {
    const [version, label] = versions[0];
    expect(fipeModelPriority({ model: 'Compass', version }, label)).toBe(
      fipeModelPriority({ model: 'Compass', version: 'Sport Flex' }, label),
    );
  });
});
