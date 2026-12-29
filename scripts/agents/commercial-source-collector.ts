import { createHash } from 'node:crypto';
import {
  commercialText,
  extractSourceDocument,
  extractCommercialEvidence,
  reconcileCommercialPage,
  type CommercialEvidence,
  type CommercialTarget,
  type CommercialMatch,
  type SourceDocument,
} from '@compra-car/core/agents';

type Strategy =
  'ROBOTS' | 'SITEMAP' | 'HTML' | 'JSON_LD' | 'EMBEDDED_JSON' | 'PUBLIC_JSON' | 'PDF' | 'RENDERED';
export type CommercialStrategyReceipt = {
  url: string;
  strategy: Strategy;
  status: 'OK' | 'EMPTY' | 'BLOCKED' | 'FAILED' | 'UNAVAILABLE';
  code: string | null;
  durationMs: number;
  costUsd: 0;
  httpStatus: number | null;
  sha256: string | null;
  bytes: number;
  evidenceCount: number;
  fields: readonly string[];
};
export type CommercialPageCapture = {
  url: string;
  discoveredFrom: string | null;
  category: string;
  contentType: string;
  bytes: Uint8Array;
  sha256: string;
  text: string;
  evidence: readonly CommercialEvidence[];
  matches: readonly CommercialMatch[];
  receipts: readonly CommercialStrategyReceipt[];
  sourceDocument?: SourceDocument | null;
  renderedArtifact?: { bytes: Uint8Array; sha256: string };
};
const digest = (v: string | Uint8Array) => createHash('sha256').update(v).digest('hex');
export function commercialUrl(
  raw: string,
  base: string,
  domains: readonly string[],
): string | null {
  try {
    const u = new URL(raw.replace(/&amp;/giu, '&'), base);
    if (
      u.protocol !== 'https:' ||
      u.username ||
      u.password ||
      u.port ||
      !domains.some((d) => u.hostname === d || u.hostname.endsWith('.' + d)) ||
      /(?:^|\/)(?:login|logout|checkout|carrinho|pedido|conta|admin)(?:\/|$)/iu.test(u.pathname)
    )
      return null;
    u.hash = '';
    for (const key of [...u.searchParams.keys()])
      if (/^(?:utm_|fbclid|gclid|trk)/iu.test(key)) u.searchParams.delete(key);
    if ([...u.searchParams.keys()].some((k) => /token|secret|auth|session|password/iu.test(k)))
      return null;
    u.searchParams.sort();
    return u.href;
  } catch {
    return null;
  }
}
export function commercialCategory(url: string, label = ''): string | null {
  const value = decodeURI(url).toLowerCase() + ' ' + label.toLowerCase();
  if (/\.(?:png|jpe?g|webp|svg|mp4|woff2?|css|js)(?:\?|$)/u.test(url)) return null;
  if (/\.pdf(?:\?|$)|ficha|catalogo|catálogo|technical/u.test(value)) return 'TECHNICAL_DOCUMENT';
  if (/condi[cç][oõ]es|disclaimer|regulamento|terms/u.test(value)) return 'COMMERCIAL_CONDITIONS';
  if (/oferta|offers|promo[cç]|campanha|pre[cç]o|pricing|lan[cç]amento/u.test(value))
    return 'COMMERCIAL_OFFER';
  if (/modelos|veiculos|veículos|carros|suv|model|vehicles/u.test(value)) return 'MODEL_PAGE';
  if (/media-center|imprensa|news|press|noticia|notícia/u.test(value)) return 'PUBLIC_CAMPAIGN';
  if (/\.json(?:\?|$)/u.test(url)) return 'PUBLIC_ENDPOINT';
  return null;
}
export function commercialLinks(
  body: string,
  base: string,
  domains: readonly string[],
  models: readonly string[] = [],
) {
  const found = new Map<string, { url: string; category: string }>();
  const put = (raw: string, label = '') => {
    const url = commercialUrl(raw, base, domains),
      category =
        url &&
        (commercialCategory(url, label) ??
          (models.some((m) => commercialText(label).toLowerCase().includes(m.toLowerCase()))
            ? 'MODEL_PAGE'
            : null));
    if (url && category) found.set(url, { url, category });
  };
  for (const m of body.matchAll(/<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/giu))
    put(m[1]!, commercialText(m[2]!));
  for (const m of body.matchAll(/<loc[^>]*>([^<]+)<\/loc>/giu)) put(m[1]!);
  const decoded = body
    .replace(/\\\//gu, '/')
    .replace(/\\u002[fF]/gu, '/')
    .replace(/&quot;/giu, '"');
  for (const m of decoded.matchAll(/["']((?:https:\/\/[^\s"'<>]+|\/[^\s"'<>]+))["']/giu))
    put(m[1]!);
  return [...found.values()].slice(0, 150);
}
export function parseCommercialRobots(text: string) {
  const groups: { agents: string[]; rules: { path: string; allow: boolean }[]; delay: number }[] =
    [];
  let group = {
    agents: [] as string[],
    rules: [] as { path: string; allow: boolean }[],
    delay: 500,
  };
  const sitemaps: string[] = [];
  let rulesStarted = false;
  for (const raw of text.split(/\r?\n/u)) {
    const line = raw.replace(/#.*$/u, '').trim(),
      split = line.indexOf(':');
    if (split < 0) continue;
    const key = line.slice(0, split).trim().toLowerCase(),
      value = line.slice(split + 1).trim();
    if (key === 'sitemap') {
      sitemaps.push(value);
      continue;
    }
    if (key === 'user-agent') {
      if (rulesStarted) {
        groups.push(group);
        group = { agents: [], rules: [], delay: 500 };
        rulesStarted = false;
      }
      group.agents.push(value.toLowerCase());
    } else if (key === 'allow' || key === 'disallow') {
      rulesStarted = true;
      if (value) group.rules.push({ path: value, allow: key === 'allow' });
    } else if (key === 'crawl-delay') {
      rulesStarted = true;
      if (/^\d+(?:\.\d+)?$/u.test(value)) group.delay = Math.max(500, Number(value) * 1000);
    }
  }
  groups.push(group);
  const specific = groups.filter((g) =>
    g.agents.some((a) => a !== '*' && 'compracarcommercialsource'.includes(a)),
  );
  const selected = specific.length ? specific : groups.filter((g) => g.agents.includes('*'));
  return {
    sitemaps,
    delayMs: Math.max(500, ...selected.map((g) => g.delay)),
    allowed(path: string) {
      const rules = selected
        .flatMap((g) => g.rules)
        .filter((r) => {
          const pattern = r.path.replace(/[.+?^{}()|[\]\\]/gu, '\\$&').replace(/\*/gu, '.*');
          try {
            return new RegExp('^' + pattern).test(path);
          } catch {
            return false;
          }
        })
        .sort((a, b) => b.path.length - a.path.length || Number(b.allow) - Number(a.allow));
      return rules[0]?.allow ?? true;
    },
  };
}
export async function collectCommercialSources(input: {
  brand: string;
  domains: readonly string[];
  seeds: readonly { url: string; category?: string }[];
  targets: readonly CommercialTarget[];
  fetcher?: typeof fetch;
  maxPages?: number;
  wait?: (ms: number) => Promise<void>;
  render?: (
    url: string,
    allowedDomains: readonly string[],
    permitted: (url: string) => boolean,
  ) => Promise<string>;
  onPage?: (page: CommercialPageCapture) => Promise<void>;
}) {
  const fetcher = input.fetcher ?? fetch,
    wait = input.wait ?? ((ms) => new Promise((r) => setTimeout(r, ms)));
  const started = Date.now(),
    receipts: CommercialStrategyReceipt[] = [],
    pages: CommercialPageCapture[] = [];
  const queue = input.seeds.map((s) => ({
    url: s.url,
    from: null as string | null,
    category: s.category ?? 'KNOWN_SOURCE',
    depth: 0,
  }));
  const seen = new Set<string>(),
    hashes = new Set<string>(),
    robots = new Map<string, ReturnType<typeof parseCommercialRobots> | null>();
  const last = new Map<string, number>();
  let requests = 0;
  let downloadedBytes = 0;
  const maxPages = Math.min(input.maxPages ?? 16, 24);
  const priority = (item: (typeof queue)[number]) => {
    const path = new URL(item.url).pathname;
    const model = input.targets.some((t) =>
      path
        .toLowerCase()
        .replace(/[^a-z0-9]/gu, '')
        .includes(t.model.toLowerCase().replace(/[^a-z0-9]/gu, '')),
    );
    return item.category === 'MODEL_INDEX'
      ? 120
      : item.category === 'COMMERCIAL_CONDITIONS'
        ? 110
        : item.category === 'PUBLIC_ENDPOINT'
          ? 105
          : model
            ? 100
            : item.category === 'COMMERCIAL_OFFER'
              ? 95
              : item.category === 'SITEMAP'
                ? 90
                : item.category === 'TECHNICAL_DOCUMENT'
                  ? 80
                  : item.category === 'PUBLIC_CAMPAIGN'
                    ? 40
                    : 70;
  };
  const receipt = (
    url: string,
    strategy: Strategy,
    status: CommercialStrategyReceipt['status'],
    code: string | null,
    t: number,
    httpStatus: number | null = null,
    bytes?: Uint8Array,
    evidence: readonly CommercialEvidence[] = [],
  ) => {
    const r: CommercialStrategyReceipt = {
      url,
      strategy,
      status,
      code,
      durationMs: Date.now() - t,
      costUsd: 0,
      httpStatus,
      sha256: bytes ? digest(bytes) : null,
      bytes: bytes?.length ?? 0,
      evidenceCount: evidence.length,
      fields: evidence.length
        ? [
            'amount',
            'currency',
            'source',
            'locator',
            'identityHints',
            'conditions',
            'validity',
            'conflicts',
          ]
        : [],
    };
    receipts.push(r);
    return r;
  };
  const request = async (url: string, limit: number) => {
    if (++requests > 40 || Date.now() - started > 110_000) throw Error('CRAWL_LIMIT');
    const origin = new URL(url).origin,
      rules = robots.get(origin);
    await wait(Math.max(0, (last.get(origin) ?? 0) + (rules?.delayMs ?? 500) - Date.now()));
    last.set(origin, Date.now());
    const r = await fetcher(url, {
      redirect: 'manual',
      signal: AbortSignal.timeout(12000),
      headers: {
        'user-agent': 'CompraCarCommercialSource/1.0',
        accept: 'text/html,application/json,application/pdf,application/xml,text/plain',
      },
    });
    if (Number(r.headers.get('content-length')) > limit) throw Error('BODY_LIMIT');
    const reader = r.body?.getReader();
    const chunks: Uint8Array[] = [];
    let total = 0;
    if (reader) {
      for (;;) {
        const part = await reader.read();
        if (part.done) break;
        total += part.value.length;
        downloadedBytes += part.value.length;
        if (total > limit || downloadedBytes > 24_000_000) {
          await reader.cancel();
          throw Error('BODY_LIMIT');
        }
        chunks.push(part.value);
      }
    }
    const bytes = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.length;
    }
    return { r, bytes };
  };
  while (queue.length && seen.size < maxPages && Date.now() - started < 110_000) {
    queue.sort((a, b) => priority(b) - priority(a) || a.depth - b.depth);
    const item = queue.shift()!,
      safe = commercialUrl(item.url, item.url, input.domains);
    if (!safe || seen.has(safe)) continue;
    seen.add(safe);
    const origin = new URL(safe).origin;
    if (!robots.has(origin)) {
      const t = Date.now();
      try {
        const { r, bytes } = await request(origin + '/robots.txt', 200000);
        if (r.ok || r.status === 404) {
          const rules = parseCommercialRobots(
            r.status === 404 ? '' : new TextDecoder().decode(bytes),
          );
          robots.set(origin, rules);
          receipt(origin + '/robots.txt', 'ROBOTS', 'OK', null, t, r.status, bytes);
          for (const sitemap of [...rules.sitemaps, origin + '/sitemap.xml'].slice(0, 2))
            if (commercialUrl(sitemap, origin, input.domains))
              queue.push({ url: sitemap, from: origin, category: 'SITEMAP', depth: 0 });
        } else {
          robots.set(origin, null);
          receipt(
            origin + '/robots.txt',
            'ROBOTS',
            'BLOCKED',
            'ROBOTS_UNAVAILABLE',
            t,
            r.status,
            bytes,
          );
        }
      } catch {
        robots.set(origin, null);
        receipt(origin + '/robots.txt', 'ROBOTS', 'BLOCKED', 'ROBOTS_UNAVAILABLE', t);
      }
    }
    const rules = robots.get(origin);
    if (
      !rules ||
      !rules.allowed(new URL(safe).pathname + new URL(safe).search) ||
      rules.delayMs > 15000
    ) {
      receipt(safe, 'HTML', 'BLOCKED', 'ROBOTS_POLICY', Date.now());
      continue;
    }
    const t = Date.now();
    let final = safe;
    try {
      let loaded = await request(final, 8_000_000);
      for (let hop = 0; [301, 302, 303, 307, 308].includes(loaded.r.status) && hop < 3; hop++) {
        const next = commercialUrl(loaded.r.headers.get('location') ?? '', final, input.domains);
        if (!next || new URL(next).origin !== origin || !rules.allowed(new URL(next).pathname))
          throw Error('REDIRECT_POLICY');
        final = next;
        loaded = await request(final, 8_000_000);
      }
      const { r, bytes } = loaded;
      const type = r.headers.get('content-type') ?? '';
      const strategy: Strategy = /pdf/iu.test(type)
        ? 'PDF'
        : /json/iu.test(type)
          ? 'PUBLIC_JSON'
          : /xml/iu.test(type) || item.category === 'SITEMAP'
            ? 'SITEMAP'
            : 'HTML';
      if (!r.ok) {
        receipt(
          final,
          strategy,
          'FAILED',
          r.status === 403 || r.status === 429 ? 'ACCESS_RESTRICTED' : 'HTTP_ERROR',
          t,
          r.status,
          bytes,
        );
        continue;
      }
      if (
        /captcha|access denied|just a moment/iu.test(new TextDecoder().decode(bytes.slice(0, 2000)))
      ) {
        receipt(final, strategy, 'BLOCKED', 'ANTI_BOT_NO_BYPASS', t, r.status, bytes);
        continue;
      }
      if (hashes.has(digest(bytes))) {
        receipt(final, strategy, 'EMPTY', 'DUPLICATE_CONTENT', t, r.status, bytes);
        continue;
      }
      hashes.add(digest(bytes));
      let body = new TextDecoder().decode(bytes),
        text = commercialText(body);
      let renderedArtifact: CommercialPageCapture['renderedArtifact'];
      let extractionCode: string | null = null;
      if (
        /(?:proibid[ao]|vedad[ao])[^.]{0,180}(?:scraping|raspagem|coleta automatizada|robôs)|(?:automated scraping|automated access)[^.]{0,100}(?:prohibited|not permitted)/iu.test(
          text,
        )
      ) {
        receipt(final, strategy, 'BLOCKED', 'ACCESS_TERMS_RESTRICT_AUTOMATION', t, r.status, bytes);
        robots.set(origin, null);
        continue;
      }
      if (strategy === 'PDF') {
        try {
          const { getDocumentProxy } = await import('unpdf');
          const pdf = await getDocumentProxy(bytes.slice());
          try {
            if (pdf.numPages > 80) throw Error('PDF_PAGE_LIMIT');
            body = '';
            for (let page = 1; page <= pdf.numPages; page++) {
              const sheet = await pdf.getPage(page),
                content = await sheet.getTextContent();
              body += content.items.map((item) => ('str' in item ? item.str : '')).join(' ') + '\n';
              sheet.cleanup();
              if (body.length > 300000) throw Error('PDF_TEXT_LIMIT');
            }
            text = body.trim();
            if (!text) extractionCode = 'PDF_TEXT_LAYER_EMPTY';
          } finally {
            await pdf.loadingTask.destroy();
          }
        } catch {
          body = '';
          text = '';
          extractionCode = 'PDF_EXTRACTION_FAILED';
        }
      }
      if (strategy === 'SITEMAP') {
        receipt(final, strategy, 'OK', null, t, r.status, bytes);
        if (item.depth < 2)
          for (const link of commercialLinks(body, final, input.domains))
            queue.push({ ...link, from: final, depth: item.depth + 1 });
        continue;
      }
      const capturedAt = new Date().toISOString();
      let evidence = extractCommercialEvidence({
        body,
        sourceUrl: final,
        capturedAt,
        method: strategy === 'HTML' ? undefined : strategy,
      });
      const pageReceipts = [
        receipt(
          final,
          strategy,
          evidence.length ? 'OK' : extractionCode === 'PDF_EXTRACTION_FAILED' ? 'FAILED' : 'EMPTY',
          extractionCode,
          t,
          r.status,
          bytes,
          evidence,
        ),
      ];
      if (strategy === 'HTML') {
        for (const method of ['JSON_LD', 'EMBEDDED_JSON'] as const) {
          const found = evidence.filter((e) => e.method === method);
          if (found.length || /<script/iu.test(body))
            pageReceipts.push(
              receipt(
                final,
                method,
                found.length ? 'OK' : 'EMPTY',
                null,
                Date.now(),
                r.status,
                undefined,
                found,
              ),
            );
        }
        if (item.depth < 2) {
          const links = commercialLinks(
            body,
            final,
            input.domains,
            input.targets.map((t) => t.model),
          ).sort(
            (a, b) =>
              Number(b.category === 'COMMERCIAL_CONDITIONS' || b.category === 'COMMERCIAL_OFFER') -
              Number(a.category === 'COMMERCIAL_CONDITIONS' || a.category === 'COMMERCIAL_OFFER'),
          );
          for (const link of links)
            if (!seen.has(link.url)) {
              const pending = queue.find((q) => q.url === link.url);
              if (pending) pending.from ??= final;
              else queue.push({ ...link, from: final, depth: item.depth + 1 });
            }
        }
        if (
          !evidence.some((e) => Number(e.amount) >= 20000) &&
          text.length < 300 &&
          /<script/iu.test(body)
        ) {
          if (!input.render)
            pageReceipts.push(
              receipt(
                final,
                'RENDERED',
                'UNAVAILABLE',
                'CONTROLLED_BROWSER_UNAVAILABLE',
                Date.now(),
              ),
            );
          else {
            const renderStart = Date.now();
            try {
              const rendered = await input.render(final, input.domains, (target) => {
                const u = new URL(target),
                  policy = robots.get(u.origin);
                return Boolean(policy && policy.allowed(u.pathname + u.search));
              });
              evidence = extractCommercialEvidence({
                body: rendered,
                sourceUrl: final,
                capturedAt,
                method: 'RENDERED',
              });
              text = commercialText(rendered);
              const renderedBytes = new TextEncoder().encode(rendered);
              renderedArtifact = { bytes: renderedBytes, sha256: digest(renderedBytes) };
              pageReceipts.push(
                receipt(
                  final,
                  'RENDERED',
                  evidence.length ? 'OK' : 'EMPTY',
                  null,
                  renderStart,
                  null,
                  renderedBytes,
                  evidence,
                ),
              );
            } catch (error) {
              const code =
                error instanceof Error &&
                /^(?:CONTROLLED_BROWSER_UNAVAILABLE|BROWSER_POLICY_DENIED|ANTI_BOT_NO_BYPASS|BROWSER_BODY_LIMIT)$/u.test(
                  error.message,
                )
                  ? error.message
                  : 'CONTROLLED_BROWSER_FAILED';
              pageReceipts.push(
                receipt(
                  final,
                  'RENDERED',
                  code === 'CONTROLLED_BROWSER_UNAVAILABLE' ? 'UNAVAILABLE' : 'FAILED',
                  code,
                  renderStart,
                ),
              );
            }
          }
        }
      }
      const page: CommercialPageCapture = {
        url: final,
        discoveredFrom: item.from,
        category: item.category,
        contentType: type,
        bytes,
        sha256: digest(bytes),
        text: text.slice(0, 300000),
        evidence,
        matches: reconcileCommercialPage(evidence, input.targets),
        receipts: pageReceipts,
        sourceDocument: extractSourceDocument({
          html: body,
          brand: input.brand,
          url: final,
          sourceType:
            strategy === 'PDF'
              ? 'TECHNICAL_SHEET'
              : item.category === 'MODEL_PAGE'
                ? 'MODEL_PAGE'
                : item.category,
          knownModels: [...new Set(input.targets.map((t) => t.model))],
        }),
        renderedArtifact,
      };
      pages.push(page);
      try {
        await input.onPage?.(page);
      } catch {
        throw Error('COMMERCIAL_PERSISTENCE_FAILED');
      }
    } catch (error) {
      if (error instanceof Error && error.message === 'COMMERCIAL_PERSISTENCE_FAILED') throw error;
      const code =
        error instanceof Error &&
        /^(?:CRAWL_LIMIT|BODY_LIMIT|REDIRECT_POLICY)$/u.test(error.message)
          ? error.message
          : 'SOURCE_OR_EXTRACTION_FAILED';
      receipt(final, 'HTML', 'FAILED', code, t);
    }
  }
  return {
    pages,
    receipts,
    requestCount: requests,
    durationMs: Date.now() - started,
    costUsd: 0,
    outcome: pages.some((p) =>
      p.evidence.some(
        (e) =>
          Number(e.amount) >= 20000 &&
          ['MSRP', 'PROMOTIONAL', 'STARTING_AT', 'UNCLASSIFIED'].includes(e.kind),
      ),
    )
      ? 'PRICE_CANDIDATE'
      : receipts.some((r) => r.code === 'PDF_EXTRACTION_FAILED')
        ? 'EXTRACTION_FAILED'
        : pages.length
          ? 'NO_EVIDENCE_AFTER_SUPPORTED_STRATEGIES'
          : 'SOURCE_UNAVAILABLE',
    coverage: {
      visited: seen.size,
      pendingUrls: queue.length,
      bounded: queue.length > 0,
      strategies: [...new Set(receipts.map((r) => r.strategy))],
      retry: 'NEW_URL_CONTENT_IDENTITY_OR_SCHEDULED_REFRESH',
    },
  };
}
