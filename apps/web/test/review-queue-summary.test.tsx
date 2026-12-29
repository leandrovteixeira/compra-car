import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { ReviewQueueSummary } from '../src/components/admin/review-queue-summary';
import type { ReviewInboxRow } from '../src/application/admin/agent-review-inbox';

describe('compact current review evidence', () => {
  it('shows identity, amount, validity, source and action without original diagnostics or full conditions', () => {
    const row = {
      brand: 'GWM',
      model: 'Haval H6',
      version: 'HEV',
      specDisplayValue: 'R$ 225.000,00',
      primaryEvidenceUrl: 'https://www.gwmmotors.com.br/conditions',
      title: 'MY original ausente',
      reasonCode: 'INVALID_OLD_EVIDENCE',
      confidence: 0.5,
      priceReview: {
        identity: { modelYear: 2027 },
        startsOn: '2026-12-01',
        endsOn: '2026-12-31',
        commercialTerms: 'COMPLETE_TERMS_ONLY_IN_DETAILS',
      },
    } as ReviewInboxRow;
    const html = renderToStaticMarkup(
      <ReviewQueueSummary row={row} expanded={false} onReview={() => undefined} />,
    );
    for (const text of [
      'GWM',
      'Haval H6',
      'HEV',
      'MY 2027',
      '225.000',
      '01/12/2026 a 31/12/2026',
      'Fonte',
      'Revisar',
    ])
      expect(html).toContain(text);
    for (const text of [
      'INVALID_OLD_EVIDENCE',
      'MY original ausente',
      'Confiança',
      'COMPLETE_TERMS_ONLY_IN_DETAILS',
    ])
      expect(html).not.toContain(text);
  });
  it('does not turn observation date into proven campaign validity', () => {
    const row = {
      brand: 'KIA',
      model: 'Niro',
      version: 'HEV',
      priceReview: { startsOn: null, endsOn: null, effectiveStartsOn: '2026-12-29' },
    } as ReviewInboxRow;
    expect(
      renderToStaticMarkup(
        <ReviewQueueSummary row={row} expanded={false} onReview={() => undefined} />,
      ),
    ).not.toContain('29/12/2026');
  });
});
