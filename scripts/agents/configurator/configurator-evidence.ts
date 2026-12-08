/**
 * Sprint 27 — source-neutral configurator evidence normalization.
 * Pure code: no browser, network, persistence or AI calls.
 * Configurator navigation adapters emit ConfiguratorObservation records.
 */
export type Availability = "STD" | "OPT" | "UNAVAILABLE" | "UNKNOWN";

export interface ConfiguratorIdentity {
  brand: string;
  model: string;
  version: string;
  modelYear: number | null;
  market: string;
}

export interface ConfiguratorObservation {
  identity: ConfiguratorIdentity;
  sourceUrl: string;
  observedAt: string;
  /** Stable navigation trace, e.g. model/version/options/pack name. */
  navigationPath: readonly string[];
  itemLabel: string;
  rawAvailability: string;
  /** Package identifier, when the item is optional through a package. */
  packageLabel?: string;
  /** Feature price; not to be conflated with vehicle MSRP. */
  optionPrice?: { amount: number; currency: string };
  evidenceText: string;
}

export interface ConfiguratorEvidence {
  identity: ConfiguratorIdentity;
  identityKey: string;
  itemLabel: string;
  availability: Availability;
  packageLabel?: string;
  optionPrice?: { amount: number; currency: string };
  sourceUrl: string;
  observedAt: string;
  navigationPath: readonly string[];
  evidenceText: string;
  status: "OBSERVED" | "NEEDS_REVIEW";
  reason?: string;
}

function required(value: string, label: string): string {
  const trimmed = value.trim();
  if (!trimmed) throw new Error(`Missing ${label}`);
  return trimmed;
}

export function identityKey(id: ConfiguratorIdentity): string {
  const parts = [id.market, id.brand, id.model, id.version].map((value) =>
    required(value, "configurator identity").toLocaleLowerCase("pt-BR"),
  );
  if (id.modelYear !== null && (!Number.isInteger(id.modelYear) || id.modelYear < 1900 || id.modelYear > 2200)) {
    throw new Error("Invalid model year");
  }
  return [...parts, id.modelYear === null ? "MY_UNKNOWN" : String(id.modelYear)].join("|");
}

const availabilityTerms: Record<string, Availability> = {
  std: "STD", standard: "STD", serie: "STD", "de serie": "STD",
  included: "STD", incluso: "STD", incluido: "STD",
  opt: "OPT", optional: "OPT", opcional: "OPT", "com custo": "OPT",
  unavailable: "UNAVAILABLE", indisponivel: "UNAVAILABLE", "nao disponivel": "UNAVAILABLE",
  unknown: "UNKNOWN", "nao informado": "UNKNOWN",
};

export function interpretAvailability(raw: string): Availability {
  const key = raw.trim().normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase("pt-BR");
  return availabilityTerms[key] ?? "UNKNOWN";
}

/**
 * Converts one observed feature to reviewable evidence without promoting a
 * configurator's ambiguous claim to canonical specs. Never assumes that
 * absence of evidence means UNAVAILABLE.
 */
export function normalizeConfiguratorObservation(item: ConfiguratorObservation): ConfiguratorEvidence {
  const key = identityKey(item.identity);
  const source = new URL(item.sourceUrl);
  if (source.protocol !== "https:") throw new Error("Only HTTPS source URLs are accepted");
  if (!Number.isFinite(Date.parse(item.observedAt))) throw new Error("Invalid observedAt");
  if (item.optionPrice && (!Number.isFinite(item.optionPrice.amount) || item.optionPrice.amount < 0 ||
    !/^[A-Z]{3}$/.test(item.optionPrice.currency))) throw new Error("Invalid option price");
  const itemLabel = required(item.itemLabel, "itemLabel");
  const evidenceText = required(item.evidenceText, "evidenceText");
  const availability = interpretAvailability(item.rawAvailability);
  const ambiguous = availability === "UNKNOWN" ||
    (availability === "OPT" && !item.packageLabel && !item.optionPrice);
  return {
    identity: { ...item.identity }, identityKey: key, itemLabel, availability,
    ...(item.packageLabel ? { packageLabel: item.packageLabel } : {}),
    ...(item.optionPrice ? { optionPrice: { ...item.optionPrice } } : {}),
    sourceUrl: source.toString(), observedAt: item.observedAt,
    navigationPath: [...item.navigationPath], evidenceText,
    status: ambiguous ? "NEEDS_REVIEW" : "OBSERVED",
    ...(ambiguous ? { reason: availability === "UNKNOWN" ? "AVAILABILITY_UNRESOLVED" : "OPTION_SCOPE_UNRESOLVED" } : {}),
  };
}

export function normalizeConfiguratorBatch(
  observations: readonly ConfiguratorObservation[],
  expectedIdentity: ConfiguratorIdentity,
): ConfiguratorEvidence[] {
  const expected = identityKey(expectedIdentity);
  return observations.map((item) => {
    const normalized = normalizeConfiguratorObservation(item);
    if (normalized.identityKey !== expected) {
      throw new Error(`CROSS_MMV_EVIDENCE: expected ${expected}; got ${normalized.identityKey}`);
    }
    return normalized;
  });
}
