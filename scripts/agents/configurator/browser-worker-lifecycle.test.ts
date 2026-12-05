import type { Browser } from 'playwright-core';
import { expect, it, vi } from 'vitest';
import { jeepSource, runBrowserWorker } from './browser-worker';

const executablePath = process.env.BROWSER_WORKER_TEST_CHROME;
const url = 'https://catalog.example/';
const limits = {
  durationMs: 6000,
  stepMs: 4000,
  requests: 10,
  navigations: 2,
  maxEvidence: 20,
  rssBytes: 1024 ** 3,
};

it('não abre navegador no serviço hospedado mesmo com aprovação da fonte', async () => {
  const result = await runBrowserWorker(jeepSource, {
    id: 'hosted',
    approved: true,
    deployment: 'hosted',
    signal: new AbortController().signal,
    limits,
  });
  expect(result).toMatchObject({
    state: 'BLOCKED',
    reason: 'HOSTED_EGRESS_UNVERIFIED',
    requests: 0,
  });
});

it.skipIf(!executablePath).each([
  ['cancel', 'CANCELLED', 'CANCELLED'],
  ['timeout', 'FAILED', 'RUN_TIMEOUT'],
  ['403', 'BLOCKED', 'HTTP_ACCESS_BLOCKED'],
  ['network', 'FAILED', 'BROWSER_EXECUTION_FAILED'],
  ['proxy-dns', 'FAILED', 'BROWSER_EXECUTION_FAILED'],
  ['redirect', 'BLOCKED', 'REDIRECT_OUTSIDE_SOURCE_POLICY'],
] as const)(
  'fecha Chromium e proxy após %s',
  async (scenario, state, reason) => {
    let browser: Browser | null = null;
    let disconnected = false;
    const operator = new AbortController();
    const network = {
      resolve: vi.fn(async () => ['10.0.0.4']),
      connect: vi.fn(),
      cancelResolution: vi.fn(),
    };
    const result = await runBrowserWorker(
      {
        ...jeepSource,
        url,
        egressHosts: ['catalog.example'],
        allowed: (target) => target.href === url,
        async capture(page) {
          browser = page.context().browser();
          browser?.once('disconnected', () => {
            disconnected = true;
          });
          if (scenario !== 'proxy-dns')
            await page.route(url, async (route) => {
              if (scenario === '403') await route.fulfill({ status: 403, body: 'Blocked fixture' });
              else if (scenario === 'network') await route.abort('failed');
              else if (scenario === 'redirect')
                await route.fulfill({
                  status: 302,
                  headers: { location: 'https://another.example/' },
                });
              else await route.fulfill({ status: 200, body: 'Fixture' });
            });
          await page.goto(url, { waitUntil: 'domcontentloaded' });
          if (scenario === 'cancel') operator.abort();
          if (scenario === 'timeout' || scenario === 'cancel')
            await page.getByText('never resolves').waitFor({ timeout: 10000 });
        },
      },
      {
        id: scenario,
        executablePath,
        approved: true,
        signal: operator.signal,
        limits,
        egressNetwork: network,
      },
    );
    expect(result).toMatchObject({ state, reason });
    if (scenario === '403') expect(result.blockedStatuses).toEqual([403]);
    expect(browser).not.toBeNull();
    expect(disconnected).toBe(true);
    expect(network.cancelResolution).toHaveBeenCalledTimes(1);
    if (scenario === 'proxy-dns') expect(network.resolve).toHaveBeenCalledWith('catalog.example');
    expect(network.connect).not.toHaveBeenCalled();
  },
  15000,
);
