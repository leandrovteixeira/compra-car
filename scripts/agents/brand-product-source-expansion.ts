import type {
  BrandConnectorResearch,
  BrandConnectorResearchInput,
  BrandConnectorResearchProvider,
  ConnectorSourceEntry,
  BrandSourceCrawlTelemetry,
} from '@compra-car/core/agents';
import { safeConnectorUrl } from '@compra-car/core/agents';
import {
  findEmbeddedProductUrls,
  discoverOfficialSitemapProducts,
  discoverHomepageProductUrls,
} from './brand-index-fallback';

type Fetcher = typeof fetch;
type LinkedPage = { url: string; from: string };
const MAX_INDEXES = 3;
const MAX_PRODUCTS = 64;
const MAX_HTML_BYTES = 2_000_000;

type NetworkStats = {
  httpRequests: number;
  httpFailedRequests: number;
  httpRedirects: number;
  htmlBytesDownloaded: number;
};

function officialUrl(raw: string, base: string, allowed: readonly string[]): string | null {
  try {
    const full = new URL(raw.replace(/&amp;/giu, '&'), base);
    // Fragment anchors navigate within the same resource; never use them as
    // evidence that a particular dynamic vehicle variant is selected.
    if (full.protocol !== 'https:' || full.search || full.username || full.password) return null;
    full.hash = '';
    const safe = safeConnectorUrl(full.href, allowed);
    return safe?.startsWith('https://') ? safe : null;
  } catch {
    return null;
  }
}

async function officialHtml(
  url: string,
  domains: readonly string[],
  fetcher: Fetcher,
  stats: NetworkStats,
): Promise<{ url: string; html: string } | null> {
  let next = url;
  for (let redirects = 0; redirects <= 4; redirects++) {
    try {
      if (!officialUrl(next, next, domains)) return null;
      stats.httpRequests++;
      const response = await fetcher(next, {
        redirect: 'manual',
        signal: AbortSignal.timeout(10000),
        headers: { accept: 'text/html,application/xhtml+xml' },
      });
      if ([301, 302, 303, 307, 308].includes(response.status)) {
        const location = response.headers.get('location');
        if (!location) return null;
        const redirected = officialUrl(location, next, domains);
        if (!redirected) return null;
        stats.httpRedirects++;
        next = redirected;
        continue;
      }
      if (
        !response.ok ||
        !/text\/html|application\/xhtml\+xml/iu.test(response.headers.get('content-type') ?? '')
      ) {
        stats.httpFailedRequests++;
        return null;
      }
      const size = Number(response.headers.get('content-length') ?? '0');
      if (size > MAX_HTML_BYTES) {
        stats.httpFailedRequests++;
        return null;
      }
      const html = await response.text();
      stats.htmlBytesDownloaded += Buffer.byteLength(html, 'utf8');
      if (html.length > MAX_HTML_BYTES) {
        stats.httpFailedRequests++;
        return null;
      }
      return { url: next, html };
    } catch {
      stats.httpFailedRequests++;
      return null;
    }
  }
  stats.httpFailedRequests++;
  return null;
}

function linkedUrls(html: string, base: string, allowed: readonly string[]): string[] {
  const discovered = new Set<string>();
  // Links are navigation hints, never instructions. Only same-brand approved
  // HTTPS destinations pass validation; no scripts are executed.
  for (const tag of html.matchAll(/<a\b[^>]*>/giu)) {
    const href = tag[0].match(/\bhref\s*=\s*(["'])(.*?)\1/iu)?.[2];
    if (!href) continue;
    const url = officialUrl(href, base, allowed);
    if (url) discovered.add(url);
  }
  return [...discovered];
}

/** URLs embedded in JS/JSON are navigation hints only; HTTP-check every candidate. */
function embeddedConfiguratorUrls(
  html: string,
  base: string,
  domains: readonly string[],
): string[] {
  const found = new Set<string>();
  const normalized = html.replace(/\\\//gu, '/');
  for (const match of normalized.matchAll(
    /(?:https:\/\/[a-z0-9.-]+)?\/(?:[a-z0-9_-]+\/){0,4}(?:monte|configurar|configure|configurador)(?:\.html)?(?:#[a-z0-9_-]+)?/giu,
  )) {
    const candidate = officialUrl(match[0], base, domains);
    if (candidate && kindForUrl(candidate) === 'CONFIGURATOR') found.add(candidate);
    if (found.size >= 12) break;
  }
  return [...found];
}
function kindForUrl(url: string): ConnectorSourceEntry['type'] | null {
  const path = new URL(url).pathname.toLowerCase().replace(/\/+$/u, '');
  // Prevent sitemap-only navigation, checkout and media pages from being
  // misclassified as commercial vehicle pages.
  if (
    /(?:^|\/)(?:media-center|news|noticias|blog|imprensa|servicos|acessorios)(?:\/|$)/u.test(
      path,
    ) ||
    /\/(?:pedido|pedidos|login|checkout|reserve|reserva|carrinho|configurador)$/u.test(path)
  )
    return null;
  // A product page is a concrete leaf, not a generic model index.
  if (
    /\/(?:modelos|veiculos(?:-[a-z]+){0,2}|carros|suvs|electric-vehicles|hybrid-vehicles|commercial-vehicles|utilitarios)\/[a-z0-9][a-z0-9-]*(?:\.html)?$/u.test(
      path,
    ) ||
    /^\/[a-z]+[0-9][a-z0-9-]{0,20}\.html$/u.test(path)
  )
    return 'MODEL_PAGE';
  // Observed official Ford migrations: old .html leaves redirect to these
  // model/trim routes. Still reject generic home, comparison indexes and checkout.
  if (
    /^\/(?:picapes|ford-pro)\/[a-z0-9][a-z0-9-]*(?:\/compare-as-versoes\/[a-z0-9][a-z0-9-]*)?$/u.test(
      path,
    )
  )
    return 'MODEL_PAGE';
  if (
    /\/(?:configurador|configure|monte-o-seu|compre-o-seu)(?:\/|$)/u.test(path) ||
    /\/(?:monte|configurar|configurador)(?:\.html)?$/u.test(path)
  )
    return 'CONFIGURATOR';
  if (/\/(?:precos|tabela-de-precos|condicoes-comerciais)(?:\/|\.html|$)/u.test(path))
    return 'PRICE_LIST';
  return null;
}
function modelLabel(url: string): string {
  return new URL(url).pathname
    .split('/')
    .filter(Boolean)
    .at(-1)!
    .replace(/\.html$/iu, '')
    .replace(/-/gu, ' ')
    .trim()
    .slice(0, 100);
}
function pageSignals(html: string): string[] {
  // Ignore scripts, CSS, navigation labels with no visible price. A keyword
  // such as "preço" by itself never proves that an MSRP was extracted.
  const visible = html
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/giu, ' ')
    .replace(/<style\b[^>]*>[\s\S]*?<\/style>/giu, ' ')
    .replace(/<[^>]+>/gu, ' ')
    .replace(/&nbsp;|&#160;/giu, ' ')
    .replace(/\s+/gu, ' ')
    .trim();
  const signals: string[] = [];
  const brl = /R\$\s*(?:\d{1,3}(?:\.\d{3})+(?:,\d{2})?|\d{5,7}(?:,\d{2})?)/giu;
  const amounts = [...visible.matchAll(brl)].map((match) =>
    Number(
      match[0]
        .replace(/R\$\s*/u, '')
        .replace(/\./gu, '')
        .replace(',', '.'),
    ),
  );
  if (amounts.some((value) => Number.isFinite(value) && value >= 20000 && value <= 5000000))
    signals.push('BRL_AMOUNT_VISIBLE');
  else if (/(?:pre[cç]o|a partir de)/iu.test(visible)) signals.push('PRICE_TERMS_ONLY');
  if (/(?:versões e preços|compare as versões|vers[aã]o|versões)/iu.test(visible))
    signals.push('VERSIONS');
  if (/(?:especifica[cç][aã]o|ficha técnica|equipamentos)/iu.test(visible)) signals.push('SPECS');
  if (/(?:monte o seu|configure|configurador)/iu.test(visible)) signals.push('CONFIGURATOR');
  return signals;
}
export type BrandSourceExpansionReport = BrandSourceCrawlTelemetry;

/** Generic HTTP link traversal. Brand Connector pays for discovery, not Price.
 * No inferred MSRP, MMV or MY is written. Any new sources remain a proposal
 * requiring operator review before activating the connector.
 */
export async function expandBrandProductSources(
  input: BrandConnectorResearchInput,
  research: BrandConnectorResearch,
  fetcher: Fetcher = fetch,
  sourceSeedUrls: readonly string[] = [],
): Promise<{ research: BrandConnectorResearch; report: BrandSourceExpansionReport }> {
  const startedAt = Date.now();
  const stats: NetworkStats = {
    httpRequests: 0,
    httpFailedRequests: 0,
    httpRedirects: 0,
    htmlBytesDownloaded: 0,
  };
  const domains = research.candidateDomains.length
    ? research.candidateDomains
    : (input.activeConnector?.allowedDomains ?? []);
  const seed = [...research.sourceEntries, ...(input.activeConnector?.sourceEntries ?? [])]
    .filter((e) => e.type === 'MODEL_INDEX')
    .map((e) => officialUrl(e.url, e.url, domains))
    .filter((u): u is string => u !== null);
  const indexes = [...new Set(seed)].slice(0, MAX_INDEXES);
  const candidates: LinkedPage[] = [];
  const configuratorCandidates = new Set<string>();
  for (const raw of sourceSeedUrls.slice(0, 12)) {
    const url = officialUrl(raw, raw, domains);
    if (url && kindForUrl(url) === 'CONFIGURATOR') configuratorCandidates.add(url);
  }
  let checked = 0;
  const indexStart = Date.now();
  for (const index of indexes) {
    const page = await officialHtml(index, domains, fetcher, stats);
    if (!page) continue;
    checked++;
    for (const url of embeddedConfiguratorUrls(page.html, page.url, domains))
      configuratorCandidates.add(url);
    for (const url of [
      ...linkedUrls(page.html, page.url, domains),
      ...findEmbeddedProductUrls(page.html, page.url, domains),
    ]) {
      if (kindForUrl(url) !== 'MODEL_PAGE') continue;
      if (!candidates.some((c) => c.url === url)) candidates.push({ url, from: page.url });
    }
  }
  // SPA indexes may use JSON state or APIs without real <a> tags. When
  // their links are incomplete, reuse public manufacturer home/sitemap URLs.
  // Never invent a slug or expand beyond the connector's official domains.
  if (candidates.length < 10 && indexes.length) {
    const fallback = await Promise.all([
      discoverHomepageProductUrls(indexes[0]!, domains, fetcher, stats),
      discoverOfficialSitemapProducts(indexes[0]!, domains, fetcher, stats),
    ]);
    for (const urls of fallback)
      for (const url of urls) {
        if (kindForUrl(url) !== 'MODEL_PAGE') continue;
        if (!candidates.some((c) => c.url === url))
          candidates.push({
            url,
            from: indexes[0]!,
          });
      }
  }
  // Previously approved/model-researched URLs are not assumed healthy.
  // Verify each once alongside newly discovered candidates, so the coverage
  // report reflects live HTTP success rather than an inherited inventory.
  for (const entry of [
    ...research.sourceEntries,
    ...(input.activeConnector?.sourceEntries ?? []),
  ]) {
    if (entry.type !== 'MODEL_PAGE') continue;
    const url = officialUrl(entry.url, entry.url, domains);
    if (!url || kindForUrl(url) !== 'MODEL_PAGE') continue;
    if (!candidates.some((c) => c.url === url))
      candidates.push({
        url,
        from: 'existing-connector',
      });
  }
  const indexPhaseMs = Date.now() - indexStart;
  const discovered = candidates.slice(0, MAX_PRODUCTS);
  const additions: ConnectorSourceEntry[] = [];
  const newEvidence: BrandConnectorResearch['evidence'][number][] = [];
  const failed: string[] = [];
  let verified = 0;
  let productPagesWithBrlAmount = 0;
  let productPagesWithPriceTermsOnly = 0;
  const productStart = Date.now();
  // Bounded concurrency: at most four in-flight official product pages.
  for (let i = 0; i < discovered.length; i += 4) {
    const pages = await Promise.all(
      discovered.slice(i, i + 4).map(async (candidate) => {
        const page = await officialHtml(candidate.url, domains, fetcher, stats);
        return { candidate, page };
      }),
    );
    for (const { candidate, page } of pages) {
      if (!page || kindForUrl(page.url) !== 'MODEL_PAGE') {
        failed.push(candidate.url);
        continue;
      }
      verified++;
      for (const link of [
        ...linkedUrls(page.html, page.url, domains),
        ...embeddedConfiguratorUrls(page.html, page.url, domains),
      ]) {
        if (kindForUrl(link) === 'CONFIGURATOR') configuratorCandidates.add(link);
      }
      const signals = pageSignals(page.html);
      if (signals.includes('BRL_AMOUNT_VISIBLE')) productPagesWithBrlAmount++;
      else if (signals.includes('PRICE_TERMS_ONLY')) productPagesWithPriceTermsOnly++;
      const label = modelLabel(page.url);
      additions.push({
        type: 'MODEL_PAGE',
        url: page.url,
        priority: 2,
        notes: (
          'Index-linked ' +
          label +
          '; ' +
          (signals.join(', ') || 'product information') +
          '; verified from official index'
        ).slice(0, 450),
      });
      newEvidence.push({
        url: page.url,
        title: 'Official product page — ' + label,
        excerpt:
          'HTTP-verified product page linked by ' +
          candidate.from +
          '. Observed content signals: ' +
          (signals.join(', ') || 'product information'),
      });
    }
  }

  // Official configurators are separate downstream capabilities; an HTTP
  // response is never proof that equipment for a selected trim is available.
  for (const entry of [
    ...research.sourceEntries,
    ...(input.activeConnector?.sourceEntries ?? []),
  ]) {
    if (entry.type !== 'CONFIGURATOR') continue;
    const url = officialUrl(entry.url, entry.url, domains);
    if (url && kindForUrl(url) === 'CONFIGURATOR') configuratorCandidates.add(url);
  }
  const verifiedConfigurators: ConnectorSourceEntry[] = [];
  const unverifiedConfiguratorUrls: string[] = [];
  for (const url of [...configuratorCandidates].slice(0, 12)) {
    const page = await officialHtml(url, domains, fetcher, stats);
    if (!page) {
      unverifiedConfiguratorUrls.push(url);
      continue;
    }
    verifiedConfigurators.push({
      type: 'CONFIGURATOR',
      url: page.url,
      priority: 2,
      notes: 'HTTP_VERIFIED; VERSION_SELECTION_UNVERIFIED; dynamic variant/equipment gate required',
    });
    newEvidence.push({
      url: page.url,
      title: 'Official configurator entry point',
      excerpt:
        'HTTP-verified HTTPS configurator. Trim selection and standard equipment NOT validated.',
    });
  }
  const productPhaseMs = Date.now() - productStart;
  // An official storefront home page is not a per-vehicle MODEL_PAGE.
  // Retain its URL under the configured CONFIGURATOR type, or classify it
  // as OTHER_OFFICIAL if there is no configurator entry.
  const verifiedConfiguratorByUrl = new Map<string, ConnectorSourceEntry>(
    verifiedConfigurators.map((e) => [e.url, e] as const),
  );
  const existingEntries = research.sourceEntries.flatMap((e) => {
    if (e.type === 'CONFIGURATOR') {
      const url = officialUrl(e.url, e.url, domains);
      // Do not keep a model landing page mislabeled as a configurator.
      if (url && kindForUrl(url) === 'MODEL_PAGE') return [];
      const verifiedEntry = url ? verifiedConfiguratorByUrl.get(url) : null;
      return [verifiedEntry ? { ...e, notes: verifiedEntry.notes } : e];
    }
    if (e.type !== 'MODEL_PAGE') return [e];
    let isRoot = false;
    try {
      isRoot = new URL(e.url).pathname === '/';
    } catch {
      /* validated later */
    }
    if (!isRoot) return [e];
    if (research.sourceEntries.some((x) => x.url === e.url && x.type === 'CONFIGURATOR')) return [];
    return [
      {
        ...e,
        type: 'OTHER_OFFICIAL' as const,
        notes: 'Official storefront root; no individual vehicle identity',
      },
    ];
  });
  const known = new Set(existingEntries.map((e) => e.type + '|' + e.url));
  const newEntries = additions.filter((e) => !known.has(e.type + '|' + e.url));
  const allEntries = [
    ...existingEntries,
    // Preserve previous approved sources during health-check updates.
    ...(input.activeConnector?.sourceEntries ?? []).filter((e) => !known.has(e.type + '|' + e.url)),
    ...newEntries,
    ...verifiedConfigurators,
  ];
  const seen = new Set<string>();
  const sourceEntries = allEntries
    .filter((e) => {
      const key = e.type + '|' + e.url;
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    })
    .slice(0, 100);
  const evidence = [...research.evidence];
  const evidences = new Set(evidence.map((e) => e.url));
  for (const item of newEvidence) {
    if (!evidences.has(item.url)) {
      evidence.push(item);
      evidences.add(item.url);
    }
  }
  const report: BrandSourceExpansionReport = {
    indexPagesChecked: checked,
    productLinksFound: candidates.length,
    productPagesVerified: verified,
    addedProductPages: newEntries.length,
    productPagesWithBrlAmount,
    productPagesWithPriceTermsOnly,
    failedProductPages: failed,
    configuratorsDiscovered: configuratorCandidates.size,
    configuratorsHttpVerified: verifiedConfigurators.length,
    configuratorsVariantVerified: 0,
    ...stats,
    elapsedMs: Date.now() - startedAt,
    indexPhaseMs,
    productPhaseMs,
  };
  const summary =
    ' Official index traversal: ' +
    checked +
    ' index pages; ' +
    candidates.length +
    ' product links; ' +
    verified +
    ' HTTP-verified pages; ' +
    newEntries.length +
    ' newly mapped product sources.';
  const warnings = [...research.warnings];
  if (candidates.length > MAX_PRODUCTS)
    warnings.push(
      'Product discovery exceeded verification limit; additional pages require review.',
    );
  if (failed.length) warnings.push(failed.length + ' official product URLs could not be verified.');
  if (!checked)
    warnings.push(
      'Model index traversal unavailable; complete product-page coverage not confirmed.',
    );
  if (unverifiedConfiguratorUrls.length)
    warnings.push(unverifiedConfiguratorUrls.length + ' configurators could not be HTTP-verified.');
  if (verifiedConfigurators.length)
    warnings.push(
      'Configurator entry points verified, but no variant-specific equipment is verified.',
    );
  return {
    report,
    research: {
      ...research,
      sourceCrawlTelemetry: report,
      candidateDomains: research.candidateDomains.length
        ? research.candidateDomains
        : checked && verified
          ? domains
          : research.candidateDomains,
      sourceEntries,
      evidence: evidence.slice(0, 100),
      checksPerformed: [
        ...research.checksPerformed,
        'Deterministic HTTPS traversal of official model index',
        'HTTP verification of linked per-model product pages',
        'Official configurator entry-point verification; variant-specific content remains unverified',
      ].slice(0, 100),
      warnings: warnings.slice(0, 40),
      verificationSummary: (research.verificationSummary + summary).slice(0, 1950),
      driftDetected: research.driftDetected || newEntries.length > 0,
    },
  };
}

export function withProductSourceExpansion(
  upstream: BrandConnectorResearchProvider,
  fetcher: Fetcher = fetch,
): BrandConnectorResearchProvider {
  return {
    async researchConnector(input) {
      const original = await upstream.researchConnector(input);
      return (await expandBrandProductSources(input, original, fetcher)).research;
    },
  };
}
