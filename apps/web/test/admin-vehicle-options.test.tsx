import { describe, expect, it } from 'vitest';
import { renderToStaticMarkup } from 'react-dom/server';
import { adminVehicleOptions } from '../src/application/admin/admin-vehicle-options';
import { AdminProductCombobox } from '../src/components/admin/admin-product-combobox';
const products = [
  { id: '1296', displayName: 'BAIC Arcfox T1 PRO 2027', isActive: true, isPublic: false },
  { id: '1297', displayName: 'BAIC Arcfox T1 MAX 2027', isActive: true, isPublic: false },
  { id: '2', displayName: 'KIA Niro SX 2027', isActive: true, isPublic: true },
  { id: '3', displayName: 'GWM Ora 5 BEV58 2027', isActive: true, isPublic: false },
  { id: '4', displayName: 'BAIC BJ40 2026', isActive: false, isPublic: false },
];
describe('administrative vehicle scope', () => {
  it('loads active private Arcfox versions without changing their public flag', () => {
    const before = structuredClone(products);
    expect(adminVehicleOptions(products, 'BAIC', true).map((p) => p.id)).toEqual(['1296', '1297']);
    expect(products).toEqual(before);
  });
  it.each(['BAIC', 'KIA', 'GWM'])('restricts options to selected brand %s', (brand) => {
    expect(
      adminVehicleOptions(products, brand).every((p) => p.displayName.startsWith(brand + ' ')),
    ).toBe(true);
  });
  it('never retains a vehicle from another brand as the selected value', () => {
    const html = renderToStaticMarkup(
      <AdminProductCombobox
        label="Veículo"
        brand="BAIC"
        options={products}
        value="2"
        onChange={() => undefined}
      />,
    );
    expect(html).not.toContain('KIA Niro');
    expect(html).not.toContain('value="KIA');
  });
  it('leaves existing unscoped selectors unchanged', () => {
    expect(adminVehicleOptions(products)).toHaveLength(5);
  });
});
