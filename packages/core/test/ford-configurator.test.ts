import { describe, expect, it } from 'vitest';
import { fordOffers, fordPriceBody } from '../src/agents/ford-configurator';
const row = { key: 'XL_2_0_CH_4x4_MT_FBR', label: 'XL 2.0 CH Diesel 4x4 MT 2027', price: '248600' };
const html = (models: (typeof row)[]) =>
  '<div data-json="' +
  JSON.stringify({ key: 'Ranger_FBR', year: '2026', nameplateStatus: 'Active', models }).replaceAll(
    '"',
    '&#34;',
  ) +
  '"></div>';
describe('Ford Monte o Seu', () => {
  it('uses the trim MY and excludes different transmission and model years', () => {
    const page = html([
      row,
      {
        ...row,
        key: row.key.replace('MT', 'AT'),
        label: row.label.replace('MT', 'AT'),
        price: '258600',
      },
    ]);
    const target = {
      brand: 'Ford',
      model: 'Ranger',
      version: 'XL 2.0 CH Diesel 4x4 MT',
      modelYear: 2027,
    };
    expect(fordOffers(page)).toHaveLength(2);
    expect(fordPriceBody(page, target)).toContain('248.600');
    expect(fordPriceBody(page, { ...target, modelYear: 2026 })).toBeNull();
    expect(fordPriceBody(page, { ...target, version: 'XL 2.0 CD Diesel 4x4 MT' })).toBeNull();
  });
  it('rejects duplicate keys and divergent trims', () => {
    expect(fordOffers(html([row, row]))).toEqual([]);
    expect(fordOffers(html([{ ...row, key: row.key.replace('MT', 'AT') }]))).toEqual([]);
  });
});
