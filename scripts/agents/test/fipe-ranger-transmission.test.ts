import { describe, it, expect } from 'vitest';
import { fipeVersionEvidence, fipeDatedVersionMatches } from '../fipe-agent-pilot';

describe('Ranger FIPE chassis transmission aliases', () => {
  const manual = 'Ranger XL 2.0 4x4 Chassi Mec.';
  const automatic = 'Ranger XL 2.0 4x4 Chassi Aut.';
  it.each([
    ['MT', manual, automatic],
    ['AT', automatic, manual],
  ])('keeps %s separate', (transmission, own, other) => {
    const version = 'XL 2.0 CH Diesel 4x4 ' + transmission;
    expect(fipeVersionEvidence(version, own, 'Diesel').strong).toBe(true);
    expect(fipeVersionEvidence(version, other, 'Diesel').partial).toBe(false);
    expect(
      fipeDatedVersionMatches({
        model: 'Ranger',
        version: version + ' 2027',
        label: own,
        fuel: 'Diesel',
        modelYear: 2027,
      }),
    ).toBe(true);
    expect(
      fipeDatedVersionMatches({
        model: 'Ranger',
        version: version + ' 2027',
        label: other,
        fuel: 'Diesel',
        modelYear: 2027,
      }),
    ).toBe(false);
    expect(fipeVersionEvidence(version, own, 'Gasolina').strong).toBe(false);
    expect(fipeVersionEvidence(version, own, 'Gasolina').partial).toBe(false);
    expect(fipeVersionEvidence(version, own.replace('Chassi ', ''), 'Diesel').partial).toBe(false);
  });
  it('does not infer a new Raptor year from a chassis year', () => {
    expect(
      fipeDatedVersionMatches({
        model: 'Ranger Raptor',
        version: 'Raptor 3.0 V6 Bi-turbo 4WD AT 2026',
        label: 'Ranger Raptor 3.0 V6 Bi-Turbo 4WD AUT.',
        fuel: 'Gasolina',
        modelYear: 2027,
      }),
    ).toBe(false);
    expect(
      fipeVersionEvidence('XL 2.0 CH Diesel 4x4 MT', 'Ranger XL 2.0 4x4 Aut.', 'Diesel').partial,
    ).toBe(false);
  });
});
