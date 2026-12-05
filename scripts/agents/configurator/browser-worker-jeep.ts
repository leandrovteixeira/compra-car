import type { Page, Response } from 'playwright-core';
import type { CompleteConfiguratorEquipmentCapture } from './configurator-complete-capture';

export const jeepUrl = 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21';
export const jeepAdapterVersion = 'jeep-compass-br-v1';
const catalog = 'https://mvs-service.k8s.fcalatam.com.br';
const equipment = 'https://part-service.k8s.fcalatam.com.br';
const location = 'https://location-service.k8s.fcalatam.com.br';
const assets = 'https://performance.commercial.fcalatam.com.br';
export const jeepEgressHosts = [jeepUrl, catalog, equipment, location, assets].map(
  (url) => new URL(url).hostname,
);
const normalized = (text: string) => text.replace(/\s+/g, ' ').trim().toUpperCase();
const aliases: Readonly<Record<string, string>> = {
  'JEEP COMPASS SPORT T270': 'COMPASS SPORT FLEX 2027',
  'JEEP COMPASS LONGITUDE T270': 'COMPASS LONGITUDE FLEX 2027',
};

export function jeepRequestAllowed(url: URL, type: string, navigation: boolean) {
  if (navigation)
    return (
      url.origin === new URL(jeepUrl).origin &&
      url.pathname === '/compass/monte.html' &&
      url.searchParams.get('mvs') === '675CA21'
    );
  if (url.origin === catalog) return url.pathname === '/mvs';
  if (url.origin === equipment)
    return ['/v2/item', '/v2/color', '/v2/coating', '/accessory'].includes(url.pathname);
  if (url.origin === location) return ['fetch', 'xhr'].includes(type);
  if (url.origin === assets) {
    return (
      /^\/(foundation|car-customizer|components|pages|user|loyalty|offers|funding)\/(assets\/.*|main\.js)$/.test(
        url.pathname,
      ) && /\.(js|css|woff2?|ttf|svg)$/.test(url.pathname)
    );
  }
  return (
    url.origin === new URL(jeepUrl).origin &&
    (['script', 'stylesheet', 'image', 'font'].includes(type) ||
      /^\/content\/dam\/jeep\/products\/675\/.+\/gallery[.]infinity[.]json$/.test(url.pathname))
  );
}

export function matchesJeepEquipment(visible: readonly string[], source: readonly string[]) {
  return (
    source.length > 0 &&
    visible.length === source.length &&
    visible.every((label, index) => normalized(label) === normalized(source[index]!))
  );
}

interface CatalogItem {
  code: string;
  versionName: string;
  year: string;
}
interface FeaturedItem {
  name: string;
  behavior: string;
}

export async function captureJeep(
  page: Page,
  options: {
    sourceUrl: string;
    signal: AbortSignal;
    stepMs: number;
    maxEvidence: number;
    onDiscovered(names: string[]): void;
    onCapture(capture: CompleteConfiguratorEquipmentCapture): void;
    onIssue(version: string, reason: string): void;
  },
) {
  const { signal, stepMs } = options;
  const featured = new Map<string, { labels: string[]; url: string; sequence: number }>();
  let sequence = 0;
  async function readFeatured(response: Response) {
    const url = new URL(response.url());
    if (
      !response.ok() ||
      url.origin !== equipment ||
      url.pathname !== '/v2/item' ||
      url.searchParams.get('behavior') !== 'FEATURED' ||
      url.searchParams.get('market') !== 'pt-BR' ||
      url.searchParams.get('year') !== '2027'
    )
      return;
    const code = url.searchParams.get('mvsCode');
    if (!code || !/^[A-Z0-9]+$/.test(code)) return;
    const started = ++sequence;
    const items: unknown = await response.json();
    if (
      !Array.isArray(items) ||
      items.length > 500 ||
      !items.every(
        (row: FeaturedItem | null) =>
          row &&
          row.behavior === 'FEATURED' &&
          typeof row.name === 'string' &&
          row.name.length <= 1000 &&
          row.name.trim(),
      )
    )
      return;
    if ((featured.get(code)?.sequence ?? 0) < started) {
      featured.set(code, {
        labels: (items as FeaturedItem[]).map((row) => row.name),
        url: response.url(),
        sequence: started,
      });
    }
  }
  page.on('response', (response) => {
    void readFeatured(response).catch(() => {});
  });
  const catalogResponse = page.waitForResponse(
    (response) => {
      const url = new URL(response.url());
      return (
        response.ok() &&
        url.origin === catalog &&
        url.pathname === '/mvs' &&
        url.searchParams.get('year') === '2027' &&
        url.searchParams.get('market') === 'pt-BR'
      );
    },
    { timeout: stepMs },
  );
  // A handled result prevents page closure from producing an unhandled rejection.
  void catalogResponse.catch(() => {});
  const response = await page.goto(options.sourceUrl, {
    waitUntil: 'domcontentloaded',
    timeout: stepMs,
  });
  if (!response?.ok()) throw new Error('MAIN_DOCUMENT_UNAVAILABLE');
  await page.waitForLoadState('load', { timeout: stepMs }).catch(() => {});
  const cards = page.locator('.car-details-card');
  await cards
    .first()
    .waitFor({ state: 'visible', timeout: stepMs })
    .catch(async () => {
      const text = await page
        .locator('body')
        .innerText()
        .catch(() => '');
      throw new Error(
        /captcha|access denied|acesso negado|verify you are human/i.test(text)
          ? 'ACCESS_CHALLENGE'
          : 'VERSION_CARDS_UNAVAILABLE',
      );
    });
  const overlay = page.getByTestId('geolocation-form');
  const city = overlay.getByPlaceholder('Cidade', { exact: true });
  signal.throwIfAborted();
  if (!(await overlay.isVisible())) throw new Error('LOCATION_FORM_MISSING');
  if (/\bCEP\b|captcha|login|endere[cç]o/i.test(await overlay.innerText()))
    throw new Error('LOCATION_REQUIRES_INTERVENTION');
  await overlay
    .locator('a[role=button],button')
    .filter({ hasText: 'TROCAR' })
    .first()
    .waitFor({ state: 'visible', timeout: stepMs });
  await city.fill('São Paulo').catch(() => {
    throw new Error('LOCATION_CITY_INPUT_UNAVAILABLE');
  });
  const option = overlay.getByText('São Paulo - SP', { exact: true });
  await option.click().catch(() => {
    throw new Error('LOCATION_CITY_OPTION_UNAVAILABLE');
  });
  const confirm = overlay.getByRole('button', { name: 'TROCAR', exact: true });
  if (await confirm.isVisible()) {
    await confirm.click().catch(async () => {
      if (await overlay.isVisible()) throw new Error('LOCATION_CONFIRM_UNAVAILABLE');
    });
  }
  await overlay.waitFor({ state: 'hidden', timeout: stepMs }).catch(() => {
    throw new Error('LOCATION_FORM_NOT_DISMISSED');
  });
  await page
    .waitForFunction(
      () =>
        document.body.innerText
          .split('\n')
          .some((line) => /^são paulo(?:\s*-\s*sp)?$/i.test(line.trim())),
      null,
      { timeout: stepMs },
    )
    .catch(() => {
      throw new Error('LOCATION_LABEL_UNVERIFIED');
    });
  const names = (await cards.locator('p.title').allInnerTexts()).map((text) => text.trim());
  if (!names.length || names.length > 10 || new Set(names.map(normalized)).size !== names.length)
    throw new Error('DISCOVERY_INVALID');
  options.onDiscovered(names);
  const catalogItems: unknown = await (await catalogResponse).json();
  if (!Array.isArray(catalogItems) || catalogItems.length > 100) throw new Error('CATALOG_INVALID');
  const mapped = (catalogItems as CatalogItem[]).filter(
    (item) =>
      item &&
      item.year === '2027' &&
      typeof item.code === 'string' &&
      typeof item.versionName === 'string',
  );
  const usedCodes = new Set<string>();
  let remaining = options.maxEvidence;
  for (const name of names) {
    signal.throwIfAborted();
    const matching = mapped.filter(
      (item) =>
        (aliases[normalized(item.versionName)] ?? normalized(item.versionName)) ===
        normalized(name),
    );
    const code = matching[0]?.code;
    if (!/^COMPASS .+ 2027$/i.test(name) || matching.length !== 1 || !code || usedCodes.has(code)) {
      options.onIssue(name, 'MMV_IDENTITY_UNVERIFIED');
      continue;
    }
    usedCodes.add(code);
    const card = cards.filter({ has: page.getByText(name, { exact: true }) });
    try {
      await card.getByText(name, { exact: true }).click();
      const deadline = Date.now() + stepMs;
      let verified = false;
      do {
        signal.throwIfAborted();
        if (await overlay.isVisible()) throw new Error('LOCATION_FORM_REOPENED');
        const text = await page.locator('body').innerText();
        if (/captcha|access denied|acesso negado|verify you are human/i.test(text))
          throw new Error('ACCESS_CHALLENGE');
        const summary = text.split(/^Seu carro[^\S\r\n]*$/im);
        const sections =
          summary.length === 2 ? summary[1]!.split(/^ITENS DE SÉRIE[^\S\r\n]*$/im) : [];
        const header = sections[0]?.split(/\r?\n/).map((line) => line.trim()) ?? [];
        const identities = header.filter((line) => /^COMPASS /i.test(line));
        const visible =
          sections[1]
            ?.split(/^CORES DISPONÍVEIS[^\S\r\n]*$/im)[0]
            ?.split(/\r?\n/)
            .map((line) => line.trim())
            .filter(Boolean) ?? [];
        const source = featured.get(code);
        if (
          identities.length === 1 &&
          normalized(identities[0]!) === normalized(name) &&
          source &&
          matchesJeepEquipment(visible, source.labels)
        ) {
          if (
            visible.some(
              (label) => /^MODEL YEAR\b/i.test(label) && !/^MODEL YEAR\s+2027$/i.test(label),
            )
          )
            throw new Error('EQUIPMENT_MY_MISMATCH');
          if (visible.length > remaining) throw new Error('EVIDENCE_BUDGET_EXCEEDED');
          remaining -= visible.length;
          options.onCapture({
            identity: {
              brand: 'Jeep',
              model: 'Compass',
              market: 'BR',
              version: name,
              modelYear: 2027,
            },
            sourceUrl: page.url(),
            observedAt: new Date().toISOString(),
            locationCity: 'São Paulo',
            equipmentLabels: source.labels,
            equipmentRefreshConfirmed: true,
            selectedTrimConfirmed: true,
            equipmentSourceUrl: source.url,
            manufacturerVersionCode: code,
            vehiclePriceText: header.find((line) => /^VALOR INDISPON[IÍ]VEL/i.test(line)),
          });
          verified = true;
          break;
        }
        await new Promise((resolve) => setTimeout(resolve, 150));
      } while (Date.now() < deadline);
      if (!verified) options.onIssue(name, 'EQUIPMENT_REFRESH_OR_COMPLETENESS_UNVERIFIED');
    } catch (error) {
      signal.throwIfAborted();
      if (error instanceof Error && error.message === 'ACCESS_CHALLENGE') throw error;
      options.onIssue(
        name,
        error instanceof Error &&
          /^(LOCATION_FORM_REOPENED|EVIDENCE_BUDGET_EXCEEDED|EQUIPMENT_MY_MISMATCH)$/.test(
            error.message,
          )
          ? error.message
          : 'VERSION_INTERACTION_FAILED',
      );
    }
  }
}
