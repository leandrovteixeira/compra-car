import type {
  ConfiguratorBrowserPort, ConfiguratorSnapshot, ConfiguratorTrim,
} from './configurator-driver';
import type { ConfiguratorIdentity, ConfiguratorObservation } from './configurator-evidence';

/**
 * Minimal structural Playwright interface, compatible with a real Page.
 * Consumers inject a Page launched in their approved, isolated browser
 * environment. No Playwright dependency or browser launch on import.
 */
export interface ConfiguratorLocator {
  innerText(options?: { timeout?: number }): Promise<string>;
  click(options?: { timeout?: number }): Promise<void>;
  count(): Promise<number>;
  isVisible(): Promise<boolean>;
  allInnerTexts(): Promise<string[]>;
  first(): ConfiguratorLocator;
  filter(options: { hasText: string }): ConfiguratorLocator;
}
export interface ConfiguratorPage {
  goto(url: string, options?: { waitUntil?: 'domcontentloaded'; timeout?: number }): Promise<unknown>;
  locator(selector: string): ConfiguratorLocator;
  getByText(text: string, options: { exact: boolean }): ConfiguratorLocator;
  url(): string;
  close(): Promise<void>;
  waitForTimeout(ms: number): Promise<void>;
}

export interface BrowserExtractionConfig {
  brand: string;
  model: string;
  market: string;
  expectedModelYear: number | null;
  /** Never assume page identity from a product default or marketing headline. */
  maxTrimCandidates?: number;
  actionTimeoutMs?: number;
}

function norm(v: string): string {
  return v.normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
    .toLocaleUpperCase('pt-BR').replace(/\s+/g, ' ').trim();
}
function selectorId(label: string): string {
  return norm(label).replace(/[^A-Z0-9]+/g, '-').replace(/^-|-$/g, '').toLowerCase();
}
function section(text: string, start: RegExp, end: RegExp): string {
  const found = text.search(start);
  if (found < 0) return '';
  const following = text.slice(found).replace(start, '');
  const stop = following.search(end);
  return (stop < 0 ? following : following.slice(0, stop)).trim();
}

/**
 * Extract only version candidates shown in the first configuration step.
 * This deliberately does not infer MY from prices, URLs, or the current year.
 */
export function parseConfiguratorTrims(
  text: string, model: string, expectedModelYear: number | null,
  maxCandidates = 30,
): ConfiguratorTrim[] {
  const region = section(text, /(?:Escolha uma\s+)?Vers[aã]o\s*\n/iu,
    /(?:pr[oó]ximo\s*:\s*Cor|Seu carro|Compare as vers[oõ]es\s*\n\s*pr[oó]ximo)/iu);
  if (!region) return [];
  const result: ConfiguratorTrim[] = [];
  const seen = new Set<string>();
  for (const raw of region.split(/\r?\n/u)) {
    const label = raw.trim().replace(/\s+/g, ' ');
    if (label.length < 7 || label.length > 130 || !norm(label).includes(norm(model))) continue;
    if (/^(?:MAIS DETALHES|R\$|PRE[ÇC]O|IMAGE|VERS[AÃ]O|SEU CARRO)/iu.test(label)) continue;
    const explicitMY = /\b(?:20\d{2})\b/gu;
    const foundYears = [...label.matchAll(explicitMY)].map((x) => Number(x[0]));
    // 26/27 is a commercial label, not authoritative MY. Fail closed.
    const my = foundYears.length === 1 ? foundYears[0] : null;
    if (expectedModelYear !== null && my !== expectedModelYear) continue;
    const key = selectorId(label);
    if (seen.has(key)) continue;
    seen.add(key);
    result.push({ label, selectorId: key, modelYear: my });
    if (result.length > maxCandidates) throw new Error('CONFIGURATOR_TRIM_LIMIT_EXCEEDED');
  }
  return result;
}

export function readConfiguratorStandardEquipment(text: string): string[] {
  const block = section(text, /Itens de S[eé]rie\s*\n/iu,
    /(?:CORES DISPON[IÍ]VEIS|PR[EÊ]CO INICIAL|OPCIONAIS|ACESS[OÓ]RIOS|MEU CARRO|RESUMO)/iu);
  if (!block || /n[aã]o foram encontrados itens de s[eé]rie/iu.test(block)) return [];
  const seen = new Set<string>();
  return block.split(/\r?\n/u).map((s) => s.replace(/^[-•*]\s*/u, '').trim())
    .filter((s) => s.length >= 5 && s.length <= 250)
    .filter((s) => {
      if (/^(?:R\$|\d+\.\s|Mais detalhes|ADICIONADO)/iu.test(s)) return false;
      const key = norm(s);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
}

/** Distinguish conditional marketing/equipment lines from confirmed base STD. */
export function classifyConfiguratorEquipmentLabel(label: string): 'STD' | 'UNKNOWN' | 'METADATA' {
  if (/^model\s*year\s*20\d{2}$/iu.test(label.trim())) return 'METADATA';
  if (/\b(?:obrigat[oó]rio|somente com|requer(?:\s+o)?\s+pacote|se equipado|opcional|sujeito a pacote|dispon[ií]vel no pacote)\b/iu.test(label)) {
    return 'UNKNOWN';
  }
  return 'STD';
}

export class PlaywrightConfiguratorPort implements ConfiguratorBrowserPort {
  private trims: ConfiguratorTrim[] = [];
  private selected: ConfiguratorTrim | null = null;
  private closed = false;
  private opened = false;
  private pendingEquipmentKey: string | null = null;
  private readonly timeout: number;

  constructor(
    private readonly page: ConfiguratorPage,
    private readonly config: BrowserExtractionConfig,
  ) {
    this.timeout = Math.min(20000, Math.max(1000, config.actionTimeoutMs ?? 9000));
  }

  private async assertNoBlockingGeolocationForm(): Promise<void> {
    // Confirmed in local Chrome 158 + Playwright Core 1.63.0 on 2026-12-04:
    // the form can intercept trim-card clicks even though HTTP and page render succeed.
    // Do not force the click, dismiss the form, or fabricate a location.
    const form = this.page.locator('[data-testid="geolocation-form"]');
    if (await form.count() && await form.first().isVisible()) {
      throw new Error('CONFIGURATOR_GEOLOCATION_ACTION_REQUIRED');
    }
  }

  private async visibleText(): Promise<string> {
    // Main is preferred to avoid duplicated nav/footer content; fallback only
    // if there is no semantic main container.
    const locator = this.page.locator('main');
    const content = (await locator.count()) ? locator.first() : this.page.locator('body');
    return content.innerText({ timeout: this.timeout });
  }
  async open(url: string): Promise<void> {
    if (this.opened) throw new Error('CONFIGURATOR_ALREADY_OPEN');
    this.opened = true;
    const nav = await this.page.goto(url, { waitUntil: 'domcontentloaded', timeout: this.timeout });
    const status = nav && typeof nav === 'object' && 'status' in nav &&
      typeof nav.status === 'function' ? Number(nav.status()) : null;
    if (status !== null && status >= 400) {
      throw new Error('CONFIGURATOR_SOURCE_HTTP_' + String(status));
    }
    const text = await this.visibleText();
    if (!/Vers[aã]o/iu.test(text)) throw new Error('CONFIGURATOR_VERSION_STEP_NOT_FOUND');
    if (/captcha|verifique que voc[eê] [eé] humano|access denied/iu.test(text)) {
      throw new Error('CONFIGURATOR_ACCESS_CHALLENGE');
    }
  }
  async availableTrims(): Promise<readonly ConfiguratorTrim[]> {
    if (!this.opened) throw new Error('CONFIGURATOR_NOT_OPEN');
    const text = await this.visibleText();
    // Interactive control labels are more reliable than innerText line breaks:
    // adjacent buttons may render on a single line, even with distinct names.
    const choiceLabels = await this.page
      .locator('button, [role="radio"], label, [role="button"]')
      .allInnerTexts();
    const controlsAsText = 'Versão\n' + choiceLabels.join('\n') + '\npróximo: Cor';
    this.trims = parseConfiguratorTrims(
      controlsAsText, this.config.model, this.config.expectedModelYear,
      this.config.maxTrimCandidates ?? 30,
    );
    if (!this.trims.length) {
      this.trims = parseConfiguratorTrims(
        text, this.config.model, this.config.expectedModelYear,
        this.config.maxTrimCandidates ?? 30,
      );
    }
    if (!this.trims.length) throw new Error('CONFIGURATOR_TRIMS_UNRESOLVED');
    return this.trims;
  }
  private equipmentKey(text: string): string {
    return JSON.stringify(readConfiguratorStandardEquipment(text).map(norm).sort());
  }

  /**
   * The page may update its summary before its equipment list. A summary label
   * alone is insufficient proof that an item's MMV changed.
   * Require a changed nonempty equipment list relative to the pre-click state
   * plus two subsequent stable reads, at least 250ms apart, AND a minimum
   * three-second post-click settlement to cover the observed Jeep race.
   * If lists genuinely match across versions, fail closed rather than attribute
   * stale records to another MMV. A future site-specific event hook can
   * distinguish identical lists from stale state.
   */
  private async stableEquipmentText(trim: ConfiguratorTrim): Promise<string> {
    if (this.pendingEquipmentKey === null) {
      throw new Error('CONFIGURATOR_EQUIPMENT_BASELINE_MISSING');
    }
    let lastKey: string | null = null;
    let stable = 0;
    const startedAt = Date.now();
    while (Date.now() - startedAt < this.timeout) {
      await this.assertNoBlockingGeolocationForm();
      const text = await this.visibleText();
      const current = section(text, /Seu carro\s*\n/iu,
        /(?:Valor Total|De:\s*R\$|POR:\s*R\$|a partir de|Simule as parcelas|Itens de S[eé]rie)/iu);
      if (!current || !norm(current).includes(norm(trim.label))) {
        throw new Error('CONFIGURATOR_TRIM_DRIFT');
      }
      const items = readConfiguratorStandardEquipment(text);
      const key = this.equipmentKey(text);
      if (items.length && key !== this.pendingEquipmentKey) {
        stable = key === lastKey ? stable + 1 : 1;
        if (stable >= 3 && Date.now() - startedAt >= 3000) {
          this.pendingEquipmentKey = null;
          return text;
        }
      } else {
        stable = 0;
      }
      lastKey = key;
      await this.page.waitForTimeout(250);
    }
    throw new Error('CONFIGURATOR_EQUIPMENT_NOT_REFRESHED');
  }

  async selectTrim(trim: ConfiguratorTrim): Promise<void> {
    if (!this.trims.some((x) => x.selectorId === trim.selectorId && x.label === trim.label)) {
      throw new Error('CONFIGURATOR_UNKNOWN_TRIM');
    }
    this.selected = null;
    this.pendingEquipmentKey = null;
    await this.assertNoBlockingGeolocationForm();
    const beforeClick = await this.visibleText();
    const baseline = this.equipmentKey(beforeClick);
    try {
      // The live Jeep cards contain <p> headings. Click the containing card,
      // not a detached or noninteractive title element.
      const cards = this.page.locator('.car-details-card').filter({ hasText: trim.label });
      if (await cards.count()) {
        await cards.first().click({ timeout: this.timeout });
      } else {
        await this.page.getByText(trim.label, { exact: true }).first().click({ timeout: this.timeout });
      }
    } catch (error) {
      // A location form might become visible after the click begins.
      await this.assertNoBlockingGeolocationForm();
      throw error;
    }
    await this.assertNoBlockingGeolocationForm();
    const pageText = await this.visibleText();
    const current = section(pageText, /Seu carro\s*\n/iu,
      /(?:Valor Total|De:\s*R\$|POR:\s*R\$|a partir de|Simule as parcelas|Itens de S[eé]rie)/iu);
    if (!current || !norm(current).includes(norm(trim.label))) {
      throw new Error('CONFIGURATOR_SELECTED_TRIM_NOT_VERIFIED');
    }
    this.selected = trim;
    this.pendingEquipmentKey = baseline;
  }
  async snapshot(kind: 'standard' | 'packages' | 'options'): Promise<ConfiguratorSnapshot> {
    if (!this.selected) throw new Error('CONFIGURATOR_TRIM_NOT_CONFIRMED');
    await this.assertNoBlockingGeolocationForm();
    const selected = this.selected;
    const text = kind === 'standard'
      ? await this.stableEquipmentText(selected)
      : await this.visibleText();
    const current = section(text, /Seu carro\s*\n/iu,
      /(?:Valor Total|De:\s*R\$|POR:\s*R\$|a partir de|Simule as parcelas|Itens de S[eé]rie)/iu);
    if (!norm(current).includes(norm(selected.label))) throw new Error('CONFIGURATOR_TRIM_DRIFT');
    const identity: ConfiguratorIdentity = {
      brand: this.config.brand, model: this.config.model,
      version: selected.label, market: this.config.market, modelYear: selected.modelYear,
    };
    const items = kind === 'standard' ? readConfiguratorStandardEquipment(text) : [];
    // Options/packages require verified interactive state. Never assume an
    // option from landing-page marketing text; report zero until implemented.
    const observations: ConfiguratorObservation[] = items
      .filter((label) => classifyConfiguratorEquipmentLabel(label) !== 'METADATA')
      .map((label) => ({
        identity, sourceUrl: this.page.url(),
        observedAt: new Date().toISOString(),
        navigationPath: [this.config.model, selected.label, 'Itens de Série'],
        itemLabel: label,
        rawAvailability: classifyConfiguratorEquipmentLabel(label) === 'STD'
          ? 'de série' : 'não informado',
        evidenceText: label,
      }));
    return {
      selectedTrimId: selected.selectorId,
      pageUrl: this.page.url(),
      observations,
      coverageStatus: kind !== 'standard'
        ? 'UNSUPPORTED' as const
        : observations.length ? 'CAPTURED' as const : 'EMPTY' as const,
    };
  }
  async close(): Promise<void> {
    if (this.closed) return;
    this.closed = true;
    await this.page.close();
  }
}
