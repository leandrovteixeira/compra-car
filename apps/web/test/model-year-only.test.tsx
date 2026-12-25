import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { AdminProductForm } from '../src/components/admin/admin-product-form';
import { catalogJsonReplacer } from '../src/application/catalog/catalog-json';
import {
  readAdministrativeVehicleForm,
  toAdministrativeVehicleInput,
  toAdministrativeVehicleFormValues,
} from '../src/application/admin/administrative-vehicle-form';

describe('MY-only forms and technical presentation', () => {
  it.each(['create', 'edit', 'duplicate'] as const)(
    'renders %s with an independent MY selector',
    (mode) => {
      const html = renderToStaticMarkup(
        <AdminProductForm
          mode={mode}
          currentYear={2026}
          action={async (state) => state}
          initialValues={{
            brand: 'BAIC',
            model: 'Arcfox T1',
            version: 'PRO',
            modelYear: '2027',
            isActive: true,
            isPublic: false,
          }}
        />,
      );
      expect(html).toContain('name="modelYear"');
      expect(html).toContain('value="2027" selected');
      expect(html).not.toMatch(/productionYear|production_year|Ano produ|pendente/iu);
    },
  );
  it.each([null, 2026])(
    'does not copy historical metadata %s into editing or duplication',
    (productionYear) => {
      const historical = {
        brand: 'BAIC',
        model: 'Arcfox T1',
        version: 'MAX',
        modelYear: 2027,
        isActive: true,
        isPublic: false,
        productionYear,
      };
      const values = toAdministrativeVehicleFormValues(historical);
      expect(values).not.toHaveProperty('productionYear');
      const form = new FormData();
      for (const [key, value] of Object.entries(values)) form.set(key, String(value));
      form.set('productionYear', '2027');
      expect(toAdministrativeVehicleInput(readAdministrativeVehicleForm(form))).toEqual({
        ...historical,
        productionYear: undefined,
      });
      expect(toAdministrativeVehicleInput(readAdministrativeVehicleForm(form))).not.toHaveProperty(
        'productionYear',
      );
    },
  );
  it('hides historical fields in nested review JSON without changing the record', () => {
    const stored = {
      subject: { modelYear: 2027, productionYear: 2026 },
      payload: { production_year: null },
      proposal: { productionYearStatus: 'UNKNOWN' },
    };
    expect(JSON.stringify(stored, catalogJsonReplacer)).toBe(
      '{"subject":{"modelYear":2027},"payload":{},"proposal":{}}',
    );
    expect(stored.subject.productionYear).toBe(2026);
  });
});
