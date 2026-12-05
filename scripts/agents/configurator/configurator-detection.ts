/**
 * Generic configurator recognition: operates on an already-permitted page snapshot.
 * No HTTP calls, browser automation, extraction or persistence.
 */
export type ConfiguratorStep =
  | "MODEL" | "TRIM" | "POWERTRAIN" | "COLOR" | "INTERIOR"
  | "WHEELS" | "STANDARD_EQUIPMENT" | "PACKAGES"
  | "OPTIONS" | "ACCESSORIES" | "SUMMARY";

export interface ConfiguratorPageSignals {
  url: string;
  title: string;
  navigationLabels: readonly string[];
  /** Structured field names observable in an authorized snapshot, not values. */
  dataKeys?: readonly string[];
}

export interface ConfiguratorDetection {
  isConfigurator: boolean;
  confidence: "HIGH" | "MEDIUM" | "LOW";
  steps: ConfiguratorStep[];
  matchedSignals: string[];
  requiresPermissionReview: boolean;
}

const STEP_TERMS: Record<ConfiguratorStep, readonly RegExp[]> = {
  MODEL: [/\bmodelos?\b/i, /\bmodels?\b/i],
  TRIM: [/\bvers(?:ão|ões|ao|oes|ion|ions)\b/i, /\bversions?\b/i, /\btrims?\b/i],
  POWERTRAIN: [/\bmotor(?:iza[cç][aã]o)?\b/i, /\btransmiss[aã]o\b/i, /\bengine\b/i],
  COLOR: [/\bcolou?rs?\b/i, /\bcores?\b/i],
  INTERIOR: [/\bacabamento\b/i, /\binterior\b/i],
  WHEELS: [/\brodas?\b/i, /\bwheels?\b/i],
  STANDARD_EQUIPMENT: [/\bitens? de s[eé]rie\b/i, /\bequipamentos? de s[eé]rie\b/i, /\bstandard equipment\b/i],
  PACKAGES: [/\bpacotes?\b/i, /\bkits? opcionais\b/i, /\bpacks?\b/i],
  OPTIONS: [/\bopcionais\b/i, /\boptions?\b/i],
  ACCESSORIES: [/\bacess[oó]rios\b/i, /\baccessories\b/i, /\bitens? adicionais\b/i],
  SUMMARY: [/\bresumo\b/i, /\bsummary\b/i],
};
const CONFIGURATOR_TERMS = [/monte o seu/i, /configurad(?:or|ora)/i, /configure/i, /build\s*(?:and|&)\s*price/i, /personaliz/i];
const STRUCTURED_KEYS = new Set(["modelyear", "modelid", "trimname", "options", "salesgroupid", "carlineid"]);

export function detectConfigurator(signals: ConfiguratorPageSignals): ConfiguratorDetection {
  const url = new URL(signals.url);
  if (url.protocol !== "https:") throw new Error("CONFIGURATOR_DETECTION_REQUIRES_HTTPS");
  const labels = signals.navigationLabels.map((label) => label.trim()).filter(Boolean);
  const body = [signals.title, url.pathname].join(" ");
  const steps = (Object.keys(STEP_TERMS) as ConfiguratorStep[])
    .filter((step) => STEP_TERMS[step].some((pattern) => labels.some((label) => pattern.test(label))));
  const descriptive = CONFIGURATOR_TERMS.some((regex) => regex.test(body));
  const keys = (signals.dataKeys ?? []).map((key) => key.toLowerCase().replace(/-app$/, "").replace(/[^a-z0-9]/g, ""));
  const structural = keys.filter((key) => STRUCTURED_KEYS.has(key));
  const hasTrim = steps.includes("TRIM");
  const hasOptions = steps.includes("OPTIONS") || steps.includes("PACKAGES");
  const hasSummary = steps.includes("SUMMARY");
  const high = steps.length >= 4 && hasTrim && hasOptions && hasSummary;
  const medium = steps.length >= 3 && (hasTrim || hasOptions) && (descriptive || structural.length >= 2);
  return {
    isConfigurator: high || medium,
    confidence: high ? "HIGH" : medium ? "MEDIUM" : "LOW",
    steps,
    matchedSignals: [
      ...(descriptive ? ["CONFIGURATOR_NAMING"] : []),
      ...(structural.length >= 2 ? ["STRUCTURED_CONFIGURATION_KEYS"] : []),
      ...(high ? ["MULTISTEP_CONFIGURATION_FLOW"] : []),
    ],
    // Detection does NOT grant permission to automate, collect or reuse content.
    requiresPermissionReview: true,
  };
}
