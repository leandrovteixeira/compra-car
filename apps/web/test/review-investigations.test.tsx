import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import { ReviewInvestigations } from '../src/components/admin/review-investigations';

describe('investigations remain visible without impossible decisions', () => {
  it('links the same Wey finding and uses business wording', () => {
    const html = renderToStaticMarkup(
      <ReviewInvestigations
        total={38}
        items={[
          {
            entity_id: 'wey-original',
            entity_kind: 'FINDING',
            agent: 'PRICE_INTELLIGENCE',
            brand: 'GWM',
            model: 'Wey 07',
            version: 'PHEV AWD',
            title: 'Wey',
            run_id: 'run',
            observed_at: '2026-12-29',
            reason: 'NO_VERIFIED_PRICE_SEGMENT',
            recovery: 'NEW_SOURCE',
          },
        ]}
      />,
    );
    expect(html).toContain('Em investigação (38)');
    expect(html).toContain('/admin/agents/findings/wey-original');
    expect(html).toContain('condições comerciais');
    expect(html).not.toContain('NO_VERIFIED_PRICE_SEGMENT');
    expect(html).not.toContain('disabled');
    expect(html).not.toContain('Aprovar');
  });
  it('does not add an empty step', () => {
    expect(renderToStaticMarkup(<ReviewInvestigations items={[]} total={0} />)).toBe('');
  });
});
