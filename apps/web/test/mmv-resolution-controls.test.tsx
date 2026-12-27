import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';
import type { MmvResolutionContext, MmvResolutionSearch } from '@compra-car/contracts';
import { MmvResolutionForm } from '../src/components/admin/mmv-resolution-controls';

vi.mock('next/navigation', () => ({ useRouter: () => ({ refresh: vi.fn() }) }));
const identity = {
  brand: 'GWM',
  model: 'Ora 5',
  version: 'BEV58',
  powertrain: null,
  propulsion: null,
  bodyStyle: null,
};
const context: MmvResolutionContext = {
  findingId: '43003708-0fac-45e5-8402-6c43d9d916aa',
  findingFingerprint: 'finding-proof',
  contextToken: 'current-product-proof',
  scopeKey: 'product:1173',
  staleFinding: true,
  product: {
    id: '1173',
    brand: 'GWM',
    model: 'Ora 5',
    version: 'BEV58',
    modelYear: 2027,
    updatedAt: '2026-12-27T17:51:36Z',
  },
  currentIdentity: identity,
  agentIdentity: { ...identity, version: 'BEV' },
  evidence: [],
};
const render = (search: MmvResolutionSearch) =>
  renderToStaticMarkup(
    <MmvResolutionForm
      context={context}
      identityKey={null}
      onRefresh={() => undefined}
      initialSearch={search}
    />,
  );

describe('MMV resolution drawer', () => {
  it('shows live BEV58 independently of the stale BEV proposal and exactly two decision intents', () => {
    const html = render({ status: 'NONE', matches: [] });
    expect(html).toContain('GWM · Ora 5 · BEV58');
    expect(html).toContain('GWM · Ora 5 · BEV');
    expect(html).toContain('Identidade atual do produto');
    expect(html).toContain('Identidade proposta pelo agente');
    expect(html).toContain('O produto mudou após o finding');
    expect(html).toContain('VINCULAR MMV');
    expect(html).toContain('CRIAR MMV');
    expect(html).not.toMatch(/>Adiar<|>Rejeitar<|>Aprovar</u);
    expect(html).not.toContain('href="/admin/products"');
    expect(html).toContain('role="combobox"');
    expect(html).toContain('aria-autocomplete="list"');
    expect(html).toContain('Sem decisão, a revisão permanece aguardando');
  });

  it.each(['EXACT', 'ALIAS'] as const)(
    'blocks CREATE on %s, leaving explicit LINK selection',
    (match) => {
      const html = render({
        status: match,
        matches: [{ ...identity, id: 'canonical', match, compatible: true, differences: {} }],
      });
      expect(html).toMatch(/<button[^>]+disabled=""[^>]*>CRIAR MMV<\/button>/u);
      expect(html).toContain('Não é possível criar outro MMV equivalente');
      expect(html).not.toContain('Ora 03');
    },
  );

  it('shows concrete trim and technical differences without exposing incompatible direct links', () => {
    const html = render({
      status: 'POSSIBLE_DUPLICATE',
      matches: [
        {
          ...identity,
          id: 'other',
          version: 'BEV44',
          propulsion: 'BEV',
          match: 'POSSIBLE_DUPLICATE',
          compatible: false,
          differences: { version: 'BEV44' },
        },
      ],
    });
    expect(html).toContain('BEV44');
    expect(html).toContain('Versão comercial diferente; vínculo direto indisponível');
    expect(html).toContain('esta identidade comercial é distinta');
  });
});
