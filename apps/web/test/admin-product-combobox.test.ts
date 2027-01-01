import { describe, expect, it } from 'vitest';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { AdminProductCombobox } from '../src/components/admin/admin-product-combobox';
import { fieldClassName } from '@compra-car/ui';

import {
  matchesVehicleSearch,
  normalizeVehicleSearch,
} from '../src/application/catalog/vehicle-search';

describe('admin product combobox search', () => {
  const vehicle = 'BYD Song Plus GS 2025/2026';

  it.each([
    'BYD',
    'song',
    'plus',
    'GS',
    '2026',
    '2025',
    'song plus',
    'BYD song',
    'song 2026',
    'plus 2025',
    '  SONG    2026  ',
  ])('matches all normalized tokens in %s', (query) => {
    expect(matchesVehicleSearch(vehicle, query)).toBe(true);
  });

  it('requires every token and normalizes repeated whitespace', () => {
    expect(matchesVehicleSearch(vehicle, 'song corolla')).toBe(false);
    expect(normalizeVehicleSearch('  BYD   Song  ')).toBe('byd song');
    expect(matchesVehicleSearch('Citroën C4', 'citroen')).toBe(true);
  });

  it('uses the same compact field primitive as adjacent pricing inputs', () => {
    const html = renderToStaticMarkup(
      createElement(AdminProductCombobox, {
        label: 'Buscar MMV',
        options: [],
        value: '',
        onChange: () => undefined,
      }),
    );
    expect(html).toContain(fieldClassName);
    expect(html).toContain('pr-10');
    expect(html).toContain('role="combobox"');
    expect(html).toContain('aria-autocomplete="list"');
    expect(html).not.toContain('min-h-11 w-full rounded-lg');
  });

  it('renders the selected canonical identity and MMV clear affordance with remote results', () => {
    const html = renderToStaticMarkup(
      createElement(AdminProductCombobox, {
        label: 'Buscar MMV',
        remoteResults: true,
        clearLabel: 'Limpar MMV',
        options: [
          {
            id: 'canonical-id',
            displayName: 'GWM · Ora 5 · BEV58',
            isActive: true,
            isPublic: true,
          },
        ],
        value: 'canonical-id',
        onChange: () => undefined,
      }),
    );
    expect(html).toContain('value="GWM · Ora 5 · BEV58"');
    expect(html).toContain('aria-label="Limpar MMV"');
    expect(html).toContain('aria-expanded="false"');
  });
});
