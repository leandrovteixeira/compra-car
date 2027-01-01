import { renderToStaticMarkup } from 'react-dom/server';
import type * as ReactTypes from 'react';
import { describe, it, expect, vi } from 'vitest';
import { PriceReviewControls } from '../src/components/admin/reconciliation-review-details';
import type { PriceReviewContext } from '@compra-car/core/agent-platform';
vi.mock('next/navigation', () => ({ useRouter: () => ({ refresh: vi.fn() }) }));
vi.mock('@/app/admin/agents/price-decisions', () => ({ reviewPriceFindingAction: vi.fn() }));
vi.mock('@/app/admin/agents/spec-source-validity/actions', () => ({
  decideSourceValidityAction: vi.fn(),
}));
vi.mock('react', async (importOriginal) => ({
  ...(await importOriginal<typeof ReactTypes>()),
  useActionState: () => [{ status: 'idle', message: '' }, () => undefined, false],
}));
const pending: PriceReviewContext = {
  identity: null,
  amount: '225000.00',
  currencyCode: 'BRL',
  startsOn: null,
  canDecide: false,
  canReject: true,
  blockedReason: 'Confirme o MY.',
  latestReviewId: null,
  applicability: {
    status: 'NEEDS_CONFIRMATION',
    revision: 2,
    inputHash: 'h',
    canConfirm: true,
    choices: [
      { productId: '1165', modelYear: 2027 },
      { productId: '2', modelYear: 2026 },
    ],
    sourceUrl: 'https://official.example/model',
    evidenceText: 'Preço oficial R$ 225.000.',
  },
};
const render = (context: PriceReviewContext) =>
  renderToStaticMarkup(
    <PriceReviewControls context={context} findingId="finding" fingerprint="hash" open />,
  );
describe('inline price MY controls', () => {
  it('keeps complete commercial conditions collapsed without dropping content', () => {
    const html = render({
      ...pending,
      commercialTerms: 'Oferta BEV58 válida até 31/12; estoque limitado.',
      endsOn: '2026-12-31',
    });
    expect(html).toContain('<details>');
    expect(html).not.toMatch(/<details[^>]*\bopen/u);
    expect(html).toContain('Condições comerciais completas');
    expect(html).toContain('Oferta BEV58 válida até 31/12; estoque limitado.');
    expect(html).toContain('31/12/2026');
  });
  it('keeps MY, evidence and attestation in the existing drawer', () => {
    const html = render(pending);
    expect(html).toContain('Ano-modelo aplicável');
    expect(html).toContain('MY 2027');
    expect(html).toContain('MY 2026');
    expect(html).toContain('name="confirmApplicability"');
    expect(html).toContain('value="CONFIRM_MY"');
    expect(html).not.toContain('value="ACCEPT"');
    expect(html).not.toMatch(/value="REJECT" disabled/u);
  });
  it('shows the normal publication controls after applicability is established', () => {
    const html = render({
      ...pending,
      canDecide: true,
      applicability: { ...pending.applicability!, canConfirm: false, status: 'VERIFIED' },
    });
    expect(html).not.toContain('name="confirmApplicability"');
    expect(html).not.toMatch(/value="ACCEPT" disabled/u);
  });
});
