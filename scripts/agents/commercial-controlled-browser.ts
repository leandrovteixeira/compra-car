import { existsSync } from 'node:fs';
import { chromium } from 'playwright-core';
import { commercialUrl } from './commercial-source-collector';

export function commercialBrowserExecutable(): string | null {
  return (
    [
      process.env.COMMERCIAL_CHROMIUM_EXECUTABLE,
      '/usr/bin/chromium',
      '/usr/bin/chromium-browser',
      'C:/Program Files/Google/Chrome/Application/chrome.exe',
      'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
    ].find((p): p is string => Boolean(p && existsSync(p))) ?? null
  );
}
/** Ephemeral, no credentials, no downloads, no off-domain networking, no anti-bot workarounds. */
export async function renderCommercialPage(
  url: string,
  domains: readonly string[],
  permitted: (url: string) => boolean,
) {
  const executablePath = commercialBrowserExecutable();
  if (!executablePath) throw Error('CONTROLLED_BROWSER_UNAVAILABLE');
  if (!commercialUrl(url, url, domains) || !permitted(url)) throw Error('BROWSER_POLICY_DENIED');
  const browser = await chromium.launch({
    executablePath,
    headless: true,
    timeout: 15000,
    args: ['--disable-dev-shm-usage'],
    downloadsPath: undefined,
  });
  try {
    const context = await browser.newContext({
      acceptDownloads: false,
      serviceWorkers: 'block',
      userAgent: 'CompraCarCommercialSource/1.0',
      javaScriptEnabled: true,
      ignoreHTTPSErrors: false,
    });
    let requests = 0;
    await context.route('**/*', async (route) => {
      const request = route.request(),
        target = request.url();
      if (
        ++requests > 35 ||
        !['GET', 'HEAD'].includes(request.method()) ||
        ['image', 'media', 'font', 'websocket'].includes(request.resourceType()) ||
        !commercialUrl(target, url, domains) ||
        !permitted(target)
      )
        return route.abort('blockedbyclient');
      await route.continue();
    });
    const page = await context.newPage();
    page.setDefaultTimeout(12000);
    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 18000 });
    await page.waitForLoadState('networkidle', { timeout: 2500 }).catch(() => undefined);
    const body = await page.content();
    if (
      /captcha|access denied|just a moment/iu.test(
        (await page.locator('body').innerText()).slice(0, 2500),
      )
    )
      throw Error('ANTI_BOT_NO_BYPASS');
    if (Buffer.byteLength(body) > 4_000_000) throw Error('BROWSER_BODY_LIMIT');
    return body;
  } finally {
    await browser.close();
  }
}
