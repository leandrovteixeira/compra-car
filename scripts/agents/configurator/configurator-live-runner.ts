import { runAuthorizedConfiguratorDiscovery } from './authorized-configurator-run';
import { PlaywrightConfiguratorPort, type ConfiguratorPage } from './playwright-configurator-port';
import { assessSourceAccess, type SourcePolicy } from './source-access-policy';
import type { ConfiguratorRunInput, ConfiguratorRunResult } from './configurator-driver';

/** Registered sources are disabled until access approval has been reviewed. */
export const CONFIGURATOR_LIVE_SOURCES = {
  jeepCompass: {
    brand: 'Jeep', model: 'Compass', market: 'BR',
    sourceUrl: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    expectedModelYear: 2027,
    policy: {
      sourceId: 'jeep-compass-2027',
      officialDomains: ['www.jeep.com.br'],
      automationAuthorized: false,
      bulkIngestAuthorized: false,
      factsReuseReviewRequired: true,
      notes: 'Approval gate pending; do not run automated site collection.',
    } satisfies SourcePolicy,
  },
  peugeot208: {
    brand: 'Peugeot', model: '208', market: 'BR',
    sourceUrl: 'https://www.peugeot.com.br/gama/peugeot-208/monte.html',
    expectedModelYear: null,
    policy: {
      sourceId: 'peugeot-208',
      officialDomains: ['www.peugeot.com.br'],
      automationAuthorized: false,
      bulkIngestAuthorized: false,
      factsReuseReviewRequired: true,
      notes: 'Approval gate pending; 26/27 does not establish exact MY.',
    } satisfies SourcePolicy,
  },
} as const;

export interface LiveBrowserSession {
  readonly page: ConfiguratorPage;
  close(): Promise<void>;
}
export interface LiveConfiguratorDependencies {
  /** Created only after source policy passes. Must deny non-allowlisted network. */
  launch(allowedHosts: readonly string[]): Promise<LiveBrowserSession>;
}
export async function runConfiguredConfiguratorPilot(
  sourceKey: keyof typeof CONFIGURATOR_LIVE_SOURCES,
  dependencies: LiveConfiguratorDependencies,
): Promise<ConfiguratorRunResult> {
  const source = CONFIGURATOR_LIVE_SOURCES[sourceKey];
  if (!source) throw new Error('CONFIGURATOR_SOURCE_UNREGISTERED');
  if (assessSourceAccess(source.policy, 'AUTOMATED_BROWSE').decision !== 'ALLOW') {
    throw new Error('CONFIGURATOR_AUTOMATION_NOT_AUTHORIZED');
  }
  const session = await dependencies.launch(source.policy.officialDomains);
  try {
    const input: ConfiguratorRunInput = {
      brand: source.brand, model: source.model, market: source.market,
      sourceUrl: source.sourceUrl, expectedModelYear: source.expectedModelYear,
      maxTrims: 10, maxObservations: 1500,
    };
    const port = new PlaywrightConfiguratorPort(session.page, {
      brand: source.brand, model: source.model, market: source.market,
      expectedModelYear: source.expectedModelYear,
    });
    return await runAuthorizedConfiguratorDiscovery(port, input, source.policy);
  } finally {
    await session.close();
  }
}

/**
 * Operational worker factory. Intended to be invoked by a reviewed,
 * explicitly enabled source only — never by the public Next.js runtime.
 * The Playwright module is injected as a pinned separate worker dependency.
 */
export async function launchRestrictedPlaywright(
  moduleUrl: string,
  allowedHosts: readonly string[],
): Promise<LiveBrowserSession> {
  if (!moduleUrl.trim() || !allowedHosts.length) throw new Error('CONFIGURATOR_BROWSER_CONFIGURATION_REQUIRED');
  const { chromium } = await import(moduleUrl);
  const browser = await chromium.launch({ channel: 'chrome', headless: true });
  const context = await browser.newContext({
    serviceWorkers: 'block', acceptDownloads: false,
  });
  let requests = 0;
  await context.route('**/*', async (route: {
    request(): { url(): string; method(): string };
    continue(): Promise<void>;
    abort(code?: string): Promise<void>;
  }) => {
    requests++;
    const request = route.request();
    let allowed = requests <= 150 && ['GET', 'HEAD'].includes(request.method());
    try {
      const url = new URL(request.url());
      allowed &&= url.protocol === 'https:' &&
        !url.username && !url.password && allowedHosts.includes(url.hostname.toLowerCase());
    } catch { allowed = false; }
    if (allowed) await route.continue();
    else await route.abort('blockedbyclient');
  });
  const page = await context.newPage();
  return {
    page,
    async close() {
      await context.close();
      await browser.close();
    },
  };
}
