import { chromium, type Page } from 'playwright-core';
import { startBrowserEgress, type EgressNetwork } from './browser-egress';
import { assessSourceAccess } from './source-access-policy';
import { CONFIGURATOR_LIVE_SOURCES } from './configurator-live-runner';
import { buildCompleteCaptureBatchReport } from './complete-capture-cli';
import type { CompleteConfiguratorEquipmentCapture } from './configurator-complete-capture';
import {
  captureJeep,
  jeepAdapterVersion,
  jeepEgressHosts,
  jeepRequestAllowed,
  jeepUrl,
} from './browser-worker-jeep';

export type WorkerState =
  'QUEUED' | 'RUNNING' | 'COMPLETED' | 'PARTIAL' | 'BLOCKED' | 'FAILED' | 'CANCELLED';
export interface WorkerLimits {
  durationMs: number;
  stepMs: number;
  requests: number;
  navigations: number;
  maxEvidence: number;
  rssBytes: number;
}
export interface WorkerSource {
  id: string;
  brand: string;
  model: string;
  market: string;
  modelYear: number;
  url: string;
  adapterVersion: string;
  egressHosts: readonly string[];
  allowed: typeof jeepRequestAllowed;
  capture: (page: Page, options: Parameters<typeof captureJeep>[1]) => Promise<void>;
}
export const jeepSource: WorkerSource = {
  id: 'jeep-compass-2027',
  brand: 'Jeep',
  model: 'Compass',
  market: 'BR',
  modelYear: 2027,
  url: jeepUrl,
  adapterVersion: jeepAdapterVersion,
  egressHosts: jeepEgressHosts,
  allowed: jeepRequestAllowed,
  capture: captureJeep,
};

export function jeepApproved(approved: boolean) {
  return (
    assessSourceAccess(
      {
        ...CONFIGURATOR_LIVE_SOURCES.jeepCompass.policy,
        automationAuthorized: approved,
      },
      'AUTOMATED_BROWSE',
    ).decision === 'ALLOW'
  );
}

function chromiumEnvironment() {
  const platform = new Set([
    'PATH',
    'SYSTEMROOT',
    'WINDIR',
    'SYSTEMDRIVE',
    'TEMP',
    'TMP',
    'TMPDIR',
    'USERPROFILE',
    'LOCALAPPDATA',
    'APPDATA',
    'HOME',
    'LANG',
    'LC_ALL',
    'DISPLAY',
    'WAYLAND_DISPLAY',
    'XDG_RUNTIME_DIR',
    'XAUTHORITY',
  ]);
  return Object.fromEntries(
    Object.entries(process.env).filter(
      (entry): entry is [string, string] =>
        typeof entry[1] === 'string' && platform.has(entry[0].toUpperCase()),
    ),
  );
}

export async function runBrowserWorker(
  source: WorkerSource,
  options: {
    id: string;
    approved: boolean;
    signal: AbortSignal;
    limits: WorkerLimits;
    headed?: boolean;
    executablePath?: string;
    deployment?: 'hosted';
    egressNetwork?: EgressNetwork;
  },
) {
  const { id, limits } = options;
  const started = Date.now();
  const captures: CompleteConfiguratorEquipmentCapture[] = [];
  const discovered: string[] = [];
  const issues: { version: string; reason: string }[] = [];
  const blockedStatuses = new Set<number>();
  const controller = new AbortController();
  let requests = 0;
  let navigations = 0;
  let peakWorkerRss = process.memoryUsage.rss();
  let state: WorkerState = 'FAILED';
  let reason: string | undefined;
  let browser: Awaited<ReturnType<typeof chromium.launch>> | undefined;
  let egress: Awaited<ReturnType<typeof startBrowserEgress>> | undefined;
  let browserClosing: Promise<void> | undefined;
  const closeBrowser = () => (browserClosing ??= browser?.close());
  let timer: ReturnType<typeof setTimeout> | undefined;
  let resources: ReturnType<typeof setInterval> | undefined;
  const stop = (code: string) => {
    if (controller.signal.aborted) return;
    reason = code;
    controller.abort(code);
    void egress?.close().catch(() => {});
    void closeBrowser()?.catch(() => {});
  };
  const cancelled = () => stop('CANCELLED');
  try {
    if (!options.approved) {
      state = 'BLOCKED';
      reason = 'SOURCE_NOT_AUTHORIZED';
    } else if (options.deployment === 'hosted') {
      state = 'BLOCKED';
      reason = 'HOSTED_EGRESS_UNVERIFIED';
    } else {
      timer = setTimeout(() => stop('RUN_TIMEOUT'), limits.durationMs);
      resources = setInterval(() => {
        peakWorkerRss = Math.max(peakWorkerRss, process.memoryUsage.rss());
        if (peakWorkerRss > limits.rssBytes) stop('WORKER_MEMORY_LIMIT');
      }, 250);
      options.signal.addEventListener('abort', cancelled, { once: true });
      if (options.signal.aborted) cancelled();
      controller.signal.throwIfAborted();
      egress = await startBrowserEgress(
        {
          hosts: source.egressHosts,
          timeoutMs: limits.stepMs,
          maxTunnels: limits.requests,
        },
        options.egressNetwork,
      );
      controller.signal.throwIfAborted();
      browser = await chromium.launch({
        proxy: { server: egress.server, bypass: '<-loopback>' },
        args: [
          '--disable-quic',
          '--force-webrtc-ip-handling-policy=disable_non_proxied_udp',
          '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1',
        ],
        headless: !options.headed,
        executablePath: options.executablePath,
        timeout: Math.min(limits.stepMs, limits.durationMs),
        chromiumSandbox: true,
        env: chromiumEnvironment(),
      });
      controller.signal.throwIfAborted();
      const context = await browser.newContext({
        locale: 'pt-BR',
        timezoneId: 'America/Sao_Paulo',
        serviceWorkers: 'block',
        acceptDownloads: false,
      });
      await context.routeWebSocket('**/*', (socket) => socket.close());
      await context.route('**/*', (route) => {
        const request = route.request();
        const url = new URL(request.url());
        if (
          controller.signal.aborted ||
          url.protocol !== 'https:' ||
          url.username ||
          url.password ||
          !['GET', 'HEAD'].includes(request.method()) ||
          !source.allowed(url, request.resourceType(), request.isNavigationRequest())
        )
          return route.abort();
        if (
          requests >= limits.requests ||
          (request.isNavigationRequest() && navigations >= limits.navigations)
        ) {
          stop('NETWORK_BUDGET_EXCEEDED');
          return route.abort().catch(() => {});
        }
        requests++;
        if (request.isNavigationRequest()) navigations++;
        return route.continue();
      });
      const page = await context.newPage();
      page.setDefaultTimeout(limits.stepMs);
      context.on('request', (request) => {
        if (!request.redirectedFrom()) return;
        const url = new URL(request.url());
        if (
          url.protocol !== 'https:' ||
          url.username ||
          url.password ||
          !['GET', 'HEAD'].includes(request.method()) ||
          !source.allowed(url, request.resourceType(), request.isNavigationRequest())
        ) {
          stop('REDIRECT_OUTSIDE_SOURCE_POLICY');
        } else if (
          requests >= limits.requests ||
          (request.isNavigationRequest() && navigations >= limits.navigations)
        ) {
          stop('NETWORK_BUDGET_EXCEEDED');
        } else {
          requests++;
          if (request.isNavigationRequest()) navigations++;
        }
      });
      context.on('response', (response) => {
        if ([401, 403, 407, 429, 451].includes(response.status())) {
          blockedStatuses.add(response.status());
          stop('HTTP_ACCESS_BLOCKED');
        }
      });
      await source.capture(page, {
        sourceUrl: source.url,
        signal: controller.signal,
        stepMs: limits.stepMs,
        maxEvidence: limits.maxEvidence,
        onDiscovered: (names) => discovered.push(...names),
        onCapture: (capture) => captures.push(capture),
        onIssue: (version, issue) => issues.push({ version, reason: issue }),
      });
      controller.signal.throwIfAborted();
      state = captures.length ? 'PARTIAL' : 'FAILED';
      reason = captures.length ? 'PACKAGES_AND_OPTIONS_UNVERIFIED' : 'NO_VERIFIED_EQUIPMENT';
    }
  } catch (error) {
    reason ??=
      error instanceof Error && /^[A-Z_]+$/.test(error.message)
        ? error.message
        : 'BROWSER_EXECUTION_FAILED';
    state =
      reason === 'CANCELLED'
        ? 'CANCELLED'
        : [
              'HTTP_ACCESS_BLOCKED',
              'ACCESS_CHALLENGE',
              'LOCATION_REQUIRES_INTERVENTION',
              'REDIRECT_OUTSIDE_SOURCE_POLICY',
            ].includes(reason)
          ? 'BLOCKED'
          : captures.length
            ? 'PARTIAL'
            : 'FAILED';
  } finally {
    clearTimeout(timer);
    clearInterval(resources);
    options.signal.removeEventListener('abort', cancelled);
    await Promise.allSettled([closeBrowser(), egress?.close()]);
  }
  const batch = { schemaVersion: 'configurator-full-capture-v1' as const, captures };
  return {
    id,
    state,
    reason,
    source: {
      id: source.id,
      brand: source.brand,
      model: source.model,
      market: source.market,
      modelYear: source.modelYear,
      url: source.url,
      type: 'CONFIGURATOR',
      adapterVersion: source.adapterVersion,
    },
    discovered,
    processed: captures.map((capture) => ({
      version: capture.identity.version,
      equipment: capture.equipmentLabels.length,
    })),
    issues,
    unprocessedSections: ['PACKAGES', 'OPTIONS'],
    blockedStatuses: [...blockedStatuses],
    durationMs: Date.now() - started,
    requests,
    navigations,
    peakWorkerRss,
    estimatedAiCost: 0,
    batch,
    report: captures.length ? buildCompleteCaptureBatchReport(batch) : null,
  };
}
