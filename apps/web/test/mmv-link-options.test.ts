import { describe, expect, it } from 'vitest';
import type { MmvResolutionMatch } from '@compra-car/contracts';
import { mmvLinkOptions } from '../src/application/admin/mmv-link-options';

const my2026: MmvResolutionMatch = {
  id: '34048631-4206-1acf-35d2-742828b47c22',
  kind: 'CATALOG_RECORD',
  brand: 'GWM',
  model: 'Ora 03',
  version: 'EV58',
  powertrain: null,
  propulsion: null,
  bodyStyle: null,
  compatible: true,
  match: 'EXACT',
  differences: {},
  modelYear: 2026,
  selectionToken: 'record-2026',
};
const my2027: MmvResolutionMatch = {
  ...my2026,
  id: '81b5c9a4-c384-76ea-e946-2a3448993cd9',
  modelYear: 2027,
  selectionToken: 'record-2027',
};

describe('commercial options only for MMV LINK', () => {
  it('consolidates Ora 03 EV58 MY2026/MY2027 without a MY label or mutating either association', () => {
    const matches = Object.freeze([Object.freeze(my2026), Object.freeze(my2027)]);
    expect(mmvLinkOptions(matches)).toEqual([
      {
        id: my2026.id,
        displayName: 'GWM · Ora 03 · EV58',
        isActive: true,
        isPublic: true,
      },
    ]);
    expect(matches.map((match) => [match.modelYear, match.selectionToken])).toEqual([
      [2026, 'record-2026'],
      [2027, 'record-2027'],
    ]);
  });
  it('retains a real selectable product handle and its original token when there is no canonical MMV', () => {
    const [option] = mmvLinkOptions([my2027]);
    expect(option!.id).toBe(my2027.id);
    expect([my2027].find((match) => match.id === option!.id)?.selectionToken).toBe('record-2027');
    expect(option!.displayName).not.toMatch(/MY|2026|2027/u);
  });
  it('prefers the compatible canonical identity over its product rows', () => {
    const canonical: MmvResolutionMatch = {
      ...my2026,
      id: 'canonical-mmv',
      kind: 'CANONICAL_MMV',
      modelYear: null,
      selectionToken: undefined,
    };
    expect(mmvLinkOptions([my2027, canonical, my2026])[0]!.id).toBe(canonical.id);
  });
  it('chooses the same representative regardless of the MY row order', () => {
    expect(mmvLinkOptions([my2027, my2026])).toEqual(mmvLinkOptions([my2026, my2027]));
  });
  it('keeps distinct models and commercial versions separate', () => {
    expect(
      mmvLinkOptions([
        my2026,
        my2027,
        { ...my2026, id: 'ev48', version: 'EV48' },
        { ...my2026, id: 'ora5', model: 'Ora 5', version: 'BEV58' },
      ]),
    ).toHaveLength(3);
  });
  it('consolidates only case and spacing variants, without fuzzy identity matching', () => {
    expect(
      mmvLinkOptions([
        my2026,
        { ...my2027, brand: ' gwm ', model: 'Ora  03', version: 'ev58 ' },
        { ...my2026, id: 'different-number', model: 'Ora 3' },
      ]),
    ).toHaveLength(2);
  });
  it('does not replace a compatible product with an incompatible canonical entry', () => {
    expect(
      mmvLinkOptions([
        { ...my2026, id: 'canonical', kind: 'CANONICAL_MMV', compatible: false },
        my2027,
      ])[0]!.id,
    ).toBe(my2027.id);
  });
  it('preserves an empty result', () => expect(mmvLinkOptions([])).toEqual([]));
});
