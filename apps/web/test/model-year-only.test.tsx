import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { AdminProductForm } from '../src/components/admin/admin-product-form';
import { catalogFindingTitle, catalogJsonReplacer } from '../src/application/catalog/catalog-json';
import { agentPlatformFixture } from '@compra-car/core/agent-platform/testing';
import { ModelYearFindingReviewView } from '../src/components/admin/model-year-finding-review-view';
import {
  readAdministrativeVehicleForm,
  toAdministrativeVehicleInput,
  toAdministrativeVehicleFormValues,
} from '../src/application/admin/administrative-vehicle-form';

describe('MY-only forms and technical presentation', () => {
  it('renders historical MY reviews without obsolete metadata or repair instructions', () => {
    const { bundle } = agentPlatformFixture();
    const item = bundle.findings[0]!;
    const finding = {
      ...item.finding,
      subject: {
        brand: 'BAIC',
        model: 'Arcfox T1',
        officialVersionLabel: 'PRO',
        modelYear: 2027,
        productionYear: 2026,
      },
      proposal: { modelYear: 2027, productionYear: 2026 },
      payload: {
        productionYearStatus: 'UNKNOWN',
        operatorMessage: 'Ano de produção pendente; corrigir PY',
      },
    };
    const html = renderToStaticMarkup(
      <ModelYearFindingReviewView
        detail={{ ...item, finding, run: bundle.run, reviews: [], latestReview: null }}
      />,
    );
    expect(html).toContain('2027');
    expect(html).not.toMatch(/production.?year|ano de produção|\bPY\b/iu);
    expect(finding.subject.productionYear).toBe(2026);
  });
  it('normalizes historic finding titles at presentation without changing stored identities', () => {
    const subject = {
      brand: 'BAIC',
      model: 'Arcfox T1',
      officialVersionLabel: 'MAX',
      modelYear: 2027,
    };
    expect(catalogFindingTitle('BAIC T1 2026/2027', subject, 'PRODUCT_YEAR')).toBe(
      'BAIC Arcfox T1 MAX MY2027',
    );
    expect(catalogFindingTitle('Fonte oficial', subject, 'BRAND_CONNECTOR')).toBe('Fonte oficial');
  });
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
