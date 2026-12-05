import { launchRestrictedPlaywright } from './configurator-live-runner';
import { PlaywrightConfiguratorPort } from './playwright-configurator-port';
import { runAuthorizedConfiguratorDiscovery } from './authorized-configurator-run';

/**
 * One-time, bounded read-only acceptance exercise explicitly requested by owner.
 * Does not change the disabled production source policies.
 * No CAPTCHA circumvention, lead forms, quote submission, local DB, or bulk crawl.
 */
const sourceKey = process.env.CONFIGURATOR_REAL_PILOT;
const SOURCES = {
  jeep: {
    brand: 'Jeep', model: 'Compass', market: 'BR',
    expectedModelYear: 2027,
    url: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    host: 'www.jeep.com.br',
  },
  peugeot: {
    brand: 'Peugeot', model: '208', market: 'BR',
    expectedModelYear: null,
    url: 'https://www.peugeot.com.br/gama/peugeot-208/monte.html',
    host: 'www.peugeot.com.br',
  },
};
const source = SOURCES[sourceKey];
if (!source) throw new Error('ONE_TIME_PILOT_SOURCE_REQUIRED');
if (process.env.CONFIGURATOR_REAL_PILOT_CONSENT !== 'read-only-2026-12-03') {
  throw new Error('ONE_TIME_PILOT_SCOPE_NOT_APPROVED');
}
const moduleUrl = process.env.PLAYWRIGHT_MODULE_URL;
if (!moduleUrl) throw new Error('PLAYWRIGHT_MODULE_URL_REQUIRED');

const session = await launchRestrictedPlaywright(moduleUrl, [source.host]);
let documentStatus = null;
let documentUrl = null;
let requestFailures = 0;
let blockedAssets = 0;
session.page.on('response', (response) => {
  if (response.request().isNavigationRequest() && response.request().frame() === session.page.mainFrame()) {
    documentStatus = response.status();
    documentUrl = response.url().slice(0, 160);
  }
});
session.page.on('requestfailed', (request) => {
  requestFailures++;
  if ((request.failure()?.errorText ?? '').includes('BLOCKED_BY_CLIENT')) blockedAssets++;
});
let failed = false;
try {
  const config = {
    sourceUrl: source.url, brand: source.brand, model: source.model,
    market: 'BR', expectedModelYear: source.expectedModelYear,
    maxTrims: 6, maxObservations: 300,
  };
  const port = new PlaywrightConfiguratorPort(session.page, {
    brand: source.brand, model: source.model, market: 'BR',
    expectedModelYear: source.expectedModelYear, actionTimeoutMs: 12000,
    maxTrimCandidates: 6,
  });
  const policy = {
    sourceId: 'owner-requested-one-time-read-only-pilot-' + sourceKey,
    officialDomains: [source.host],
    automationAuthorized: true,
    bulkIngestAuthorized: false,
    factsReuseReviewRequired: true,
    notes: 'One-time, read-only, user-requested validation, not manufacturer permission or ongoing crawl authorization.',
  };
  const result = await runAuthorizedConfiguratorDiscovery(port, config, policy);
  const perTrim = Object.entries(Object.groupBy(result.evidences, (e) => e.identity.version))
    .map(([version, list]) => ({ version, observedSpecs: list?.length ?? 0 }));
  console.log('REAL_SOURCE_PILOT_RESULT', JSON.stringify({
    source: sourceKey,
    status: 'PARSED',
    coveredTrims: result.coveredTrims,
    statesVisited: result.statesVisited,
    perTrim,
    coverage: result.coverage,
    blockedCanonicalApplication: result.blockedCanonicalApplication,
    canonicalWrites: 0,
  }));
} catch (error) {
  failed = true;
  // Log only compact diagnostic metadata. No HTML dumps, cookies, IPs or full specs.
  const message = error instanceof Error ? error.message : 'UNKNOWN';
  let title = '';
  let text = '';
  try {
    title = await session.page.title();
    text = await session.page.locator('body').innerText({ timeout: 1500 });
  } catch { /* navigation may have closed the page */ }
  console.log('REAL_SOURCE_PILOT_RESULT', JSON.stringify({
    source: sourceKey,
    status: documentStatus === 403 ? 'ACCESS_DENIED_HTTP_403' : 'BLOCKED_OR_UNRESOLVED',
    error: message.slice(0, 180),
    title: title.slice(0, 100),
    sawVersionHeader: /Vers[aã]o/iu.test(text),
    sawSelectedSummary: /Seu carro/iu.test(text),
    sawEquipmentHeader: /Itens de S[eé]rie/iu.test(text),
    sawChallenge: /captcha|access denied|verifique que voc[eê]/iu.test(text),
    textLength: text.length,
    documentStatus, documentUrl, requestFailures, blockedAssets,
    canonicalWrites: 0,
  }));
} finally {
  await session.close();
}
// Do not report a blocked extraction as a successful live validation.
// This exit code is a transparent pilot failure, never grounds for bypass.
if (failed) process.exitCode = 2;
