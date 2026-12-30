import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import type { AutonomyCoverage } from '@compra-car/adapter-supabase';
import { AutonomyCoverageTable } from '../src/components/admin/autonomy-coverage-table';

describe('active product coverage visibility', () => {
  it('keeps unlinked products actionable in administration and separates partial specs from completion', () => {
    const data: AutonomyCoverage = {
      revision: 'AUTONOMY_COVERAGE_V1',
      policyVersion: 701,
      observedAt: '2026-12-30T19:00:00Z',
      total: 2,
      truncated: false,
      products: [
        {
          id: 1123,
          brand: 'GWM',
          model: 'Ora 03',
          version: 'EV58',
          model_year: 2027,
          mm: true,
          mmv: false,
          fipe: false,
          my: false,
          published_price: true,
          current_price: false,
          spec_values: 145,
          spec_coverage: null,
          identity_outcome: 'AWAITING_SOURCE',
          identity_retry_at: '2026-12-30T21:00:00Z',
          scheduled_reassessment_at: null,
        },
        {
          id: 1296,
          brand: 'BAIC',
          model: 'Arcfox T1',
          version: 'PRO',
          model_year: 2027,
          mm: true,
          mmv: true,
          fipe: true,
          my: true,
          published_price: true,
          current_price: true,
          spec_values: 33,
          spec_coverage: {
            status: 'CONFIRMED',
            reason: 'PARTIAL_OFFICIAL_VERSION_FEATURES',
            confirmed: 33,
            pending: 0,
            inherited: 0,
          },
          identity_outcome: 'EXACT_MATCH',
          identity_retry_at: 'infinity',
          scheduled_reassessment_at: '2026-12-30T21:00:00Z',
        },
      ],
    };
    const html = renderToStaticMarkup(createElement(AutonomyCoverageTable, { data }));
    expect(html).toContain('Vínculo MMV');
    expect(html).toContain('Preço vigente');
    expect(html).toContain('Cobertura de specs não registrada');
    expect(html).toContain('Specs parciais');
    expect(html).toContain('/admin/products/1123/edit');
    expect(html).not.toMatch(/Invalid Date|100%|Aprovar|Publicar/);
  });
});
