import {
  identityKey,
  normalizeConfiguratorBatch,
  type ConfiguratorEvidence,
  type ConfiguratorIdentity,
  type ConfiguratorObservation,
} from "./configurator-evidence";

/**
 * Finite, read-only navigation orchestration for official configurators.
 * The BrowserPort is deliberately injected: no site requests occur on import.
 * A Playwright/CDP transport must implement this port before live execution.
 */
export interface ConfiguratorTrim {
  label: string;
  modelYear: number | null;
  selectorId: string;
}

export type ConfiguratorCaptureStatus = "CAPTURED" | "EMPTY" | "UNSUPPORTED";

export interface ConfiguratorSnapshot {
  selectedTrimId: string;
  pageUrl: string;
  /** Empty/unsupported must never be misreported as a complete section. */
  coverageStatus?: ConfiguratorCaptureStatus;
  /** Items visible in the selected state, captured with exact source text. */
  observations: readonly ConfiguratorObservation[];
}

export interface ConfiguratorBrowserPort {
  open(url: string): Promise<void>;
  availableTrims(): Promise<readonly ConfiguratorTrim[]>;
  selectTrim(trim: ConfiguratorTrim): Promise<void>;
  snapshot(kind: "standard" | "packages" | "options"): Promise<ConfiguratorSnapshot>;
  close(): Promise<void>;
}

export interface ConfiguratorRunInput {
  sourceUrl: string;
  brand: "Fiat" | "Jeep" | "Ram" | "Peugeot" | "Citroën";
  model: string;
  market: "BR";
  /** Explicit verified MY; null means no canonical MMV application is permitted. */
  expectedModelYear: number | null;
  maxTrims?: number;
  maxObservations?: number;
}

export interface ConfiguratorRunResult {
  evidences: ConfiguratorEvidence[];
  coveredTrims: number;
  statesVisited: number;
  coverage: readonly { trimId: string; section: "standard" | "packages" | "options"; status: ConfiguratorCaptureStatus }[];
  blockedCanonicalApplication: boolean;
}

const OFFICIAL_HOSTS: Record<ConfiguratorRunInput["brand"], readonly string[]> = {
  Fiat: ["fiat.com.br", "www.fiat.com.br"],
  Jeep: ["jeep.com.br", "www.jeep.com.br"],
  Ram: ["ram.com.br", "www.ram.com.br"],
  Peugeot: ["peugeot.com.br", "www.peugeot.com.br"],
  "Citroën": ["citroen.com.br", "www.citroen.com.br"],
};

function assertOfficialUrl(raw: string, brand: ConfiguratorRunInput["brand"]): void {
  const url = new URL(raw);
  if (url.protocol !== "https:" || url.username || url.password ||
    !OFFICIAL_HOSTS[brand].includes(url.hostname.toLowerCase())) {
    throw new Error("CONFIGURATOR_SOURCE_NOT_ALLOWED");
  }
}

export async function runConfiguratorDiscovery(
  browser: ConfiguratorBrowserPort,
  input: ConfiguratorRunInput,
): Promise<ConfiguratorRunResult> {
  const maxTrims = input.maxTrims ?? 10;
  const maxObservations = input.maxObservations ?? 1500;
  if (!Number.isInteger(maxTrims) || maxTrims < 1 || maxTrims > 30 ||
      !Number.isInteger(maxObservations) || maxObservations < 1 || maxObservations > 5000) {
    throw new Error("CONFIGURATOR_BUDGET_INVALID");
  }
  assertOfficialUrl(input.sourceUrl, input.brand);
  const evidence: ConfiguratorEvidence[] = [];
  let statesVisited = 0;
  let coveredTrims = 0;
  const coverage: { trimId: string; section: "standard" | "packages" | "options"; status: ConfiguratorCaptureStatus }[] = [];
  try {
    await browser.open(input.sourceUrl);
    const trims = await browser.availableTrims();
    if (trims.length === 0 || trims.length > maxTrims) {
      throw new Error("CONFIGURATOR_TRIM_COUNT_OUT_OF_BOUNDS");
    }
    const ids = new Set<string>();
    for (const trim of trims) {
      if (!trim.selectorId.trim() || !trim.label.trim() || ids.has(trim.selectorId)) {
        throw new Error("CONFIGURATOR_TRIM_IDENTITY_INVALID");
      }
      ids.add(trim.selectorId);
      if (input.expectedModelYear !== null && trim.modelYear !== input.expectedModelYear) {
        // Do not silently inherit a model year from another trim.
        throw new Error("CONFIGURATOR_MODEL_YEAR_MISMATCH");
      }
      const identity: ConfiguratorIdentity = {
        brand: input.brand, model: input.model, market: input.market,
        version: trim.label, modelYear: trim.modelYear,
      };
      const normalized: ConfiguratorEvidence[] = [];
      await browser.selectTrim(trim);
      for (const kind of ["standard", "packages", "options"] as const) {
        const capture = await browser.snapshot(kind);
        statesVisited++;
        const status = capture.coverageStatus ?? (capture.observations.length ? "CAPTURED" : "EMPTY");
        coverage.push({ trimId: trim.selectorId, section: kind, status });
        if (status !== "CAPTURED" && capture.observations.length > 0) {
          throw new Error("CONFIGURATOR_COVERAGE_CONTRADICTION");
        }
        assertOfficialUrl(capture.pageUrl, input.brand);
        if (capture.selectedTrimId !== trim.selectorId) {
          throw new Error("CONFIGURATOR_TRIM_DRIFT");
        }
        if (evidence.length + normalized.length + capture.observations.length > maxObservations) {
          throw new Error("CONFIGURATOR_OBSERVATION_BUDGET_EXCEEDED");
        }
        // Evidence identity is validated again per observation; no cross-MMV contamination.
        const batch = normalizeConfiguratorBatch(capture.observations, identity);
        for (const item of batch) {
          assertOfficialUrl(item.sourceUrl, input.brand);
          if (item.navigationPath.length === 0) throw new Error("CONFIGURATOR_TRACE_MISSING");
          if (item.identityKey !== identityKey(identity)) throw new Error("CONFIGURATOR_IDENTITY_DRIFT");
        }
        normalized.push(...batch);
      }
      evidence.push(...normalized);
      coveredTrims++;
    }
    return {
      evidences: evidence,
      coveredTrims,
      statesVisited,
      coverage,
      blockedCanonicalApplication: coverage.some((x) => x.status !== "CAPTURED") || input.expectedModelYear === null ||
        evidence.some((item) => item.identity.modelYear === null),
    };
  } finally {
    await browser.close();
  }
}
