import { describe, expect, it } from 'vitest';
import {
  collectCommercialSources,
  commercialUrl,
  parseCommercialRobots,
} from '../commercial-source-collector';
describe('bounded multibrand commercial collector', () => {
  it('does not report a vehicle-price outcome for installments or bonuses alone', async () => {
    const fetcher: typeof fetch = async (url) =>
      String(url).endsWith('/robots.txt')
        ? new Response('')
        : String(url).endsWith('.xml')
          ? new Response('<urlset/>', { headers: { 'content-type': 'application/xml' } })
          : new Response(
              '<h1>North Auto</h1><p>Parcela mensal R$ 1.999</p><p>Bônus de R$ 25.000</p>',
              { headers: { 'content-type': 'text/html' } },
            );
    const result = await collectCommercialSources({
      brand: 'North Auto',
      domains: ['official.example'],
      seeds: [{ url: 'https://official.example/offers' }],
      targets: [],
      fetcher,
      wait: async () => {},
    });
    expect(result.outcome).toBe('NO_EVIDENCE_AFTER_SUPPORTED_STRATEGIES');
  });
  it('uses controlled rendering only for an empty script shell, preserving both artifacts', async () => {
    let renders = 0;
    const fetcher: typeof fetch = async (url) =>
      String(url).endsWith('/robots.txt')
        ? new Response('User-agent: *\nDisallow: /private')
        : String(url).endsWith('.xml')
          ? new Response('<urlset/>', { headers: { 'content-type': 'application/xml' } })
          : new Response('<div id="app"></div><script>void 0</script>', {
              headers: { 'content-type': 'text/html' },
            });
    const r = await collectCommercialSources({
      brand: 'North Auto',
      domains: ['official.example'],
      seeds: [{ url: 'https://official.example/model' }],
      targets: [],
      fetcher,
      wait: async () => {},
      render: async (url, domains, permitted) => {
        renders++;
        expect(domains).toEqual(['official.example']);
        expect(permitted('https://official.example/private')).toBe(false);
        return '<h1>North Auto Alpha Luxury</h1><p>Preço único R$ 123.450</p>';
      },
    });
    expect(renders).toBe(1);
    expect(r.pages[0]!.evidence[0]!.method).toBe('RENDERED');
    expect(r.pages[0]!.renderedArtifact?.sha256).toMatch(/^[a-f0-9]{64}$/u);
  });
  it('extracts a price from a PDF of another manufacturer', async () => {
    const objects = [
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    ];
    const stream = 'BT /F1 12 Tf 40 700 Td (South Motors Beta Sport Preco unico R$ 234.567) Tj ET';
    objects.push('<< /Length ' + stream.length + ' >>\nstream\n' + stream + '\nendstream');
    let body = '%PDF-1.4\n';
    const offsets = [0];
    for (let i = 0; i < objects.length; i++) {
      offsets.push(Buffer.byteLength(body));
      body += i + 1 + ' 0 obj\n' + objects[i] + '\nendobj\n';
    }
    const xref = Buffer.byteLength(body);
    body +=
      'xref\n0 6\n0000000000 65535 f \n' +
      offsets
        .slice(1)
        .map((v) => String(v).padStart(10, '0') + ' 00000 n \n')
        .join('') +
      'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n' +
      xref +
      '\n%%EOF';
    const fetcher: typeof fetch = async (url) =>
      String(url).endsWith('/robots.txt')
        ? new Response('')
        : String(url).endsWith('.xml')
          ? new Response('<urlset/>', { headers: { 'content-type': 'application/xml' } })
          : new Response(body, { headers: { 'content-type': 'application/pdf' } });
    const r = await collectCommercialSources({
      brand: 'South Motors',
      domains: ['official.example'],
      seeds: [{ url: 'https://official.example/catalog.pdf' }],
      targets: [],
      fetcher,
      wait: async () => {},
    });
    expect(
      r.pages.some((p) => p.evidence.some((e) => e.method === 'PDF' && e.amount === '234567.00')),
    ).toBe(true);
  });
  it('discovers a campaign and its public JSON from a verified index', async () => {
    const calls: string[] = [];
    const fetcher: typeof fetch = async (url) => {
      const u = String(url);
      calls.push(u);
      if (u.endsWith('/robots.txt')) return new Response('User-agent: *\nDisallow: /private');
      if (u.endsWith('/sitemap.xml'))
        return new Response('<urlset/>', { headers: { 'content-type': 'application/xml' } });
      if (u.endsWith('/'))
        return new Response(
          '<a href="/offers/alpha">Oferta Alpha</a><a href="https://evil.example/offers">Ignore</a>',
          { headers: { 'content-type': 'text/html' } },
        );
      if (u.endsWith('/offers/alpha'))
        return new Response(
          '<h1>Example Alpha Luxury</h1><a href="/public/prices.json">Preços</a>',
          { headers: { 'content-type': 'text/html' } },
        );
      return Response.json({ name: 'Example Alpha Luxury', currency: 'BRL', price: 123450 });
    };
    const result = await collectCommercialSources({
      brand: 'Example',
      domains: ['official.example'],
      seeds: [{ url: 'https://official.example/' }],
      targets: [],
      fetcher,
      wait: async () => {},
    });
    expect(
      result.pages.some(
        (p) =>
          p.url.endsWith('/public/prices.json') && p.evidence.some((e) => e.amount === '123450.00'),
      ),
    ).toBe(true);
    expect(calls.some((u) => u.includes('evil.example'))).toBe(false);
    expect(result.costUsd).toBe(0);
  });
  it('respects robots, redirects, removed URLs and unavailable sources', async () => {
    const calls: string[] = [];
    const fetcher: typeof fetch = async (url) => {
      calls.push(String(url));
      if (String(url).endsWith('/robots.txt'))
        return new Response('User-agent: *\nDisallow: /private');
      return new Response('', { status: 302, headers: { location: 'https://evil.example/steal' } });
    };
    const r = await collectCommercialSources({
      brand: 'Example',
      domains: ['official.example'],
      seeds: [
        { url: 'https://official.example/private' },
        { url: 'https://official.example/offers' },
      ],
      targets: [],
      fetcher,
      wait: async () => {},
    });
    expect(calls.some((u) => u.endsWith('/private') || u.includes('evil'))).toBe(false);
    expect(r.receipts.some((x) => x.code === 'ROBOTS_POLICY')).toBe(true);
    expect(r.receipts.some((x) => x.code === 'REDIRECT_POLICY')).toBe(true);
  });
  it('never bypasses an anti-bot block', async () => {
    const fetcher: typeof fetch = async (url) =>
      String(url).endsWith('/robots.txt')
        ? new Response('')
        : new Response('captcha access denied', { status: 403 });
    const r = await collectCommercialSources({
      brand: 'Example',
      domains: ['official.example'],
      seeds: [{ url: 'https://official.example/offers' }],
      targets: [],
      fetcher,
      wait: async () => {},
    });
    expect(r.pages).toHaveLength(0);
    expect(r.receipts.some((x) => x.code === 'ACCESS_RESTRICTED')).toBe(true);
  });
  it('honors specific robot groups and normalizes tracking without discarding meaningful queries', () => {
    const robots = parseCommercialRobots(
      'User-agent: *\nDisallow: /\nUser-agent: CompraCarCommercialSource\nAllow: /models\nCrawl-delay: 2',
    );
    expect(robots.allowed('/models/alpha')).toBe(true);
    expect(robots.delayMs).toBe(2000);
    expect(
      commercialUrl('/offers?trim=Luxury&utm_source=test#x', 'https://official.example/', [
        'official.example',
      ]),
    ).toBe('https://official.example/offers?trim=Luxury');
    expect(
      commercialUrl('https://official.example.evil.example/', 'https://official.example/', [
        'official.example',
      ]),
    ).toBeNull();
  });
});
