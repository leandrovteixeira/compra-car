import { describe, expect, it } from 'vitest';
import { mergeVerifiedInboxClaims } from '../spec-document-inbox-job';

describe('Spec Inbox source verification', () => {
  it('keeps the original extract and uses the verified PDF height and corroborated equipment', () => {
    const height = {
      ordinal: 1,
      page: 1,
      label: 'altura do veículo',
      rawLabel: 'altura do veículo',
      kind: 'numeric' as const,
      rawValue: '1637',
      unit: 'mm',
      sourceExcerpt: 'ALTURA DO VEÍCULO (MM): 1.637',
    };
    const validation = mergeVerifiedInboxClaims([height], {
      corrections: [
        { ...height, rawValue: '1632', sourceExcerpt: 'ALTURA DO VEÍCULO (MM): 1.632' },
      ],
      additions: [
        {
          page: 1,
          label: 'airbags',
          kind: 'numeric',
          rawValue: '6',
          unit: null,
          sourceExcerpt: '6 airbags',
          corroboration: 'Seis airbags (Frontais, laterais e de cortina)',
        },
      ],
    });
    expect(height.rawValue).toBe('1637');
    expect(validation.claims.map(({ rawValue }) => rawValue)).toEqual(['1632', '6']);
    expect(validation.corrected.size).toBe(1);
    expect(validation.added.size).toBe(1);
  });
});
