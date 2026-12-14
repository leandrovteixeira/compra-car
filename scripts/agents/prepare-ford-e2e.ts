import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import { FordSpecSupabaseAdapter } from '@compra-car/adapter-supabase/ford-spec';
import {
  fordDocumentManifest,
  fordBuilder,
  fordPriceBody,
  verifyFordDocument,
  makePriceSnapshot,
  DeterministicFirstPriceResearch,
} from '@compra-car/core/agents';

/** Operational preparation only: existing official sources and canonical products. No provider SDK. */
async function main() {
  const envPath = process.argv[2];
  if (!envPath) throw Error('QA_ENV_FILE_REQUIRED');
  const env = new Map(
    (await readFile(envPath, 'utf8')).split(/\r?\n/u).flatMap((line) => {
      const m = /^\s*(SUPABASE_URL|SUPABASE_SERVER_KEY)\s*=\s*(.*?)\s*$/u.exec(line);
      return m ? [[m[1]!, m[2]!.replace(/^['"]|['"]$/gu, '')]] : [];
    }),
  );
  const url = env.get('SUPABASE_URL'),
    serverKey = env.get('SUPABASE_SERVER_KEY');
  if (url !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' || !serverKey)
    throw Error('QA_IDENTITY_REQUIRED');
  const adapter = new FordSpecSupabaseAdapter(createLegacySupabaseClient({ url, serverKey }));
  const cache = new Map<string, Uint8Array>();
  async function bytes(source: string) {
    if (cache.has(source)) return cache.get(source)!;
    const r = await fetch(source, {
      redirect: 'error',
      headers: { 'user-agent': 'CompraCarSourceMonitor/1.0' },
      signal: AbortSignal.timeout(20000),
    });
    if (!r.ok) throw Error('FORD_SOURCE_HTTP_' + r.status);
    const value = new Uint8Array(await r.arrayBuffer());
    if (value.length > 8_000_000) throw Error('FORD_SOURCE_TOO_LARGE');
    cache.set(source, value);
    return value;
  }
  const entries = [];
  const sources = [];
  for (const p of await adapter.priceTargets()) {
    const manifest = fordDocumentManifest(p.model, p.version, p.model_year);
    const priceUrl =
      p.model === 'Ranger'
        ? p.version === 'XLS 3.0 4x4 V6' && p.model_year === 2027
          ? 'https://www.ford.com.br/picapes/ranger/compare-as-versoes/xls-3-0-diesel-4wd-at/'
          : fordBuilder
        : manifest?.htmlUrl;
    if (!priceUrl) continue;
    const priceTarget = {
      productId: String(p.id),
      mmvIdentity: p.mmv_id,
      brand: 'Ford',
      model: p.model,
      version: p.version,
      modelYear: p.model_year,
      currentPrice: null,
    };
    const html = new TextDecoder().decode(await bytes(priceUrl));
    const body = priceUrl === fordBuilder ? fordPriceBody(html, priceTarget) : html;
    if (!body || (manifest && !body.includes(p.version + ' ' + p.model_year))) {
      console.log('NO_EXACT_PRICE', p.id);
      continue;
    }
    const priceSnapshot = makePriceSnapshot({
      target: priceTarget,
      sourceUrl: priceUrl,
      sourceKind: 'OFFICIAL_MODEL_PAGE',
      body,
    });
    const price = await new DeterministicFirstPriceResearch({
      fetch: async () => [priceSnapshot],
    }).researchPrices([priceTarget], {
      id: 'frozen-ford-source',
      targetId: 'Ford',
      version: 1,
      status: 'ACTIVE',
      brand: 'Ford',
      market: 'BR',
      fingerprint: priceSnapshot.contentHash,
      sourceFindingId: null,
      activatedBy: null,
      activatedAt: new Date().toISOString(),
      createdAt: new Date().toISOString(),
      supersededAt: null,
      searchHints: [],
      terminologyHints: [],
      allowedDomains: ['ford.com.br'],
      sourceEntries: [{ type: 'MODEL_PAGE', url: priceUrl, priority: 0 }],
    });
    if (
      price.observations.length !== 1 ||
      price.observations[0]!.ambiguityReasons.length ||
      (price.usage?.length ?? 0) ||
      !price.observations[0]!.msrpAmount
    )
      continue;
    const observation = price.observations[0]!;
    entries.push(
      await adapter.priceEntry(
        {
          productId: String(p.id),
          mmvId: p.mmv_id,
          model: p.model,
          version: p.version,
          modelYear: p.model_year,
        },
        {
          currencyCode: observation.currencyCode,
          msrpAmount: observation.msrpAmount,
          sourceUrl: priceUrl,
          contentHash: priceSnapshot.contentHash,
        },
      ),
    );
  }
  for (const p of await adapter.products()) {
    const m = fordDocumentManifest(p.model, p.version, p.model_year)!;
    const html = new TextDecoder().decode(await bytes(m.htmlUrl)),
      pdfBytes = await bytes(m.pdfUrl);
    verifyFordDocument({
      model: p.model,
      version: p.version,
      modelYear: p.model_year,
      html,
      htmlUrl: m.htmlUrl,
      pdfUrl: m.pdfUrl,
      pdfBytes,
    });
    const source = await adapter.stage(p, m, html);
    entries.push(await adapter.entry(p, source));
    sources.push({
      productId: p.id,
      model: p.model,
      version: p.version,
      ...source,
      documentSha256: m.pdfSha256,
      claims: m.claims.length,
    });
  }
  const root = fileURLToPath(new URL('../../', import.meta.url));
  await writeFile(
    resolve(root, '.local-reports/ford-e2e/prepared-spec-batch.json'),
    JSON.stringify({ entries, sources }, null, 2),
  );
  console.log(
    JSON.stringify({
      qa: true,
      sources,
      entries: entries.length,
      maximumUsd: 0,
      maximumProviderCalls: 0,
    }),
  );
}
main().catch((error) => {
  console.error(
    error instanceof Error && /^[A-Z][A-Z0-9_]+$/u.test(error.message)
      ? error.message
      : 'FORD_PREPARATION_FAILED',
  );
  process.exitCode = 1;
});
