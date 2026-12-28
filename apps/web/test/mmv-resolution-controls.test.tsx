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
  it('uses live identity with three decisions and keeps sources/proposal collapsed', () => {
    const html = render({ status: 'NONE', matches: [] });
    expect(html).toContain('GWM · Ora 5 · BEV58');
    expect(html).toContain('GWM · Ora 5 · BEV');
    expect(html).not.toContain('O produto mudou após o finding');
    expect(html).toContain('>VINCULAR<');
    expect(html).toContain('>CRIAR<');
    expect(html).toContain('>REJEITAR<');
    expect(html).not.toMatch(/>Adiar<|>Aprovar</u);
    expect(html).toContain(
      '<details class="text-xs"><summary class="cursor-pointer">Ver evidências</summary>',
    );
    expect(html).not.toContain('type="checkbox"');
    expect(html).not.toContain('textarea');
    expect(html).not.toContain('href="/admin/products"');
    expect(html).toContain('role="combobox"');
    expect(html).toContain('aria-autocomplete="list"');
    expect(html).toContain('Sem decisão, permanece AGUARDANDO.');
  });

  it('accepts a model without a version without exposing storage distinctions', () => {
    const html = renderToStaticMarkup(
      <MmvResolutionForm
        context={{ ...context, identityLevel: 'MM', currentIdentity: { ...identity, version: '' } }}
        identityKey={null}
        onRefresh={() => undefined}
        initialSearch={{
          level: 'MM',
          status: 'NONE',
          matches: [],
          productContexts: [
            {
              id: '1173',
              kind: 'PRODUCT_CONTEXT',
              brand: 'GWM',
              model: 'Ora 5',
              version: 'BEV58',
              modelYear: 2027,
              canonical: false,
            },
          ],
        }}
      />,
    );
    expect(html).toContain('>CRIAR<');
    expect(html).not.toContain('type="checkbox"');
    expect(html).not.toMatch(/Produto sem identidade|MMV|mmv_id|canônica|dedupe/u);
  });

  it.each(['EXACT', 'ALIAS'] as const)(
    'keeps one-click CREATE available on %s for transactional reuse',
    (match) => {
      const html = render({
        status: match,
        matches: [{ ...identity, id: 'canonical', match, compatible: true, differences: {} }],
      });
      expect(html).toMatch(/<button[^>]*>CRIAR<\/button>/u);
      expect(html).not.toMatch(/<button[^>]+disabled=""[^>]*>CRIAR<\/button>/u);
      expect(html).not.toContain('Ora 03');
    },
  );

  it('keeps technical comparisons and database explanations out of the compact form', () => {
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
    expect(html).not.toContain('Compare a versão');
    expect(html).not.toMatch(/Possível duplicidade|Identidade inexistente|MMV|powertrain/u);
  });
});
