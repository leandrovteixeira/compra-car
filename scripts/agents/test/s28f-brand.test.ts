import { expect, it } from 'vitest';
import { matchesFipeBrand } from '../s28f-brand';
it.each(['vw', 'volkswagen'])('resolves %s without broadening the FIPE scope', (brand) => {
  for (const label of ['vw', 'volkswagen', 'vw volkswagen'])
    expect(matchesFipeBrand(brand, label)).toBe(true);
  for (const label of ['vw trucks', 'volkswagen caminhões', 'volvo', 'volkswagen group'])
    expect(matchesFipeBrand(brand, label)).toBe(false);
});
it('retains other brands', () => expect(matchesFipeBrand('ford', 'ford motor')).toBe(true));
