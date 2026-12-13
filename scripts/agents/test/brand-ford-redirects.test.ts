import { describe, expect, it } from 'vitest';
import type { BrandConnectorResearch } from '@compra-car/core/agents';
import { expandBrandProductSources } from '../brand-product-source-expansion';

const root = 'https://www.ford.com.br';
const source: BrandConnectorResearch = {
  brand: 'Ford',
  observedBrandLabel: 'Ford',
  canonicalBrand: 'Ford',
  aliases: [],
  market: 'BR',
  candidateDomains: ['ford.com.br'],
  sourceEntries: [
    { type: 'MODEL_INDEX', url: root + '/todos-os-veiculos/', priority: 1 },
    { type: 'CONFIGURATOR', url: root + '/compre-o-seu/', priority: 2 },
  ],
  searchHints: [],
  terminologyHints: [],
  confidence: 1,
  warnings: [],
  driftDetected: false,
  verificationSummary: 'Official source',
  checksPerformed: [],
  evidence: [],
};
describe('Ford official migrated routes', () => {
  it('follows the observed three redirects, verifies the trim leaf and configurator', async () => {
    const old = '/veiculos-comerciais/xl-ch-at.html';
    const canonical = '/picapes/ranger/compare-as-versoes/xl-20-ch-4x4-at/';
    const redirects: Record<string, string> = {
      [old]: '/veiculos-comerciais/xl-ch-at/',
      '/veiculos-comerciais/xl-ch-at/': canonical.slice(0, -1),
      [canonical.slice(0, -1)]: canonical,
    };
    const fetcher = (async (u: string | URL | Request) => {
      const path = new URL(String(u)).pathname;
      if (redirects[path])
        return new Response(null, { status: 301, headers: { location: redirects[path]! } });
      if (path === '/todos-os-veiculos/')
        return new Response(`<a href="${old}">Ranger XL</a>`, {
          headers: { 'content-type': 'text/html' },
        });
      if (path === canonical || path === '/compre-o-seu/')
        return new Response('Ranger XL AT, equipamentos e R$ 200.000', {
          headers: { 'content-type': 'text/html' },
        });
      return new Response(null, { status: 404 });
    }) as typeof fetch;
    const result = await expandBrandProductSources(
      { brand: 'Ford', market: 'BR', mode: 'health-check' },
      source,
      fetcher,
    );
    expect(result.report.productPagesVerified).toBe(1);
    expect(result.report.configuratorsHttpVerified).toBe(1);
    expect(result.research.sourceEntries).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ url: root + canonical, type: 'MODEL_PAGE' }),
      ]),
    );
    expect(result.research.evidence.find((e) => e.url === root + canonical)?.title).toContain(
      'xl 20 ch 4x4 at',
    );
  });
  it('still rejects redirects outside approved domains', async () => {
    const fetcher = (async (u: string | URL | Request) =>
      String(u).endsWith('/todos-os-veiculos/')
        ? new Response('<a href="/veiculos-comerciais/xl-ch-at.html">XL AT</a>', {
            headers: { 'content-type': 'text/html' },
          })
        : new Response(null, {
            status: 301,
            headers: { location: 'https://outside.example/picapes/ranger/' },
          })) as typeof fetch;
    const result = await expandBrandProductSources(
      { brand: 'Ford', market: 'BR', mode: 'health-check' },
      source,
      fetcher,
    );
    expect(result.report.productPagesVerified).toBe(0);
  });
});
