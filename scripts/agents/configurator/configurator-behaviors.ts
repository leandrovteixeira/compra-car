/**
 * The Spec Agent's library of observable configurator behaviors.
 * Behaviors are hypotheses for source discovery, not proof of equipment.
 * No network or browser calls happen in this module.
 */
export type ConfiguratorBehavior =
  | "SELECT_MODEL"
  | "SELECT_MODEL_YEAR"
  | "SELECT_TRIM"
  | "SELECT_POWERTRAIN"
  | "SELECT_DRIVETRAIN"
  | "SELECT_COLOR"
  | "SELECT_WHEELS"
  | "SELECT_UPHOLSTERY"
  | "READ_STANDARD_EQUIPMENT"
  | "EXPAND_EQUIPMENT_GROUP"
  | "COMPARE_TRIMS"
  | "SELECT_PACKAGE"
  | "EXPAND_PACKAGE_CONTENTS"
  | "SELECT_INDIVIDUAL_OPTION"
  | "APPLY_OPTION_DEPENDENCY"
  | "DESELECT_INCOMPATIBLE_OPTION"
  | "READ_OPTION_PRICE"
  | "READ_VEHICLE_PRICE"
  | "READ_SUMMARY"
  | "READ_DISCLAIMER"
  | "CHANGE_CONFIGURATION"
  | "RESTORE_CONFIGURATION"
  | "IDENTIFY_PERSISTENT_CONFIGURATION";

export type BehaviorGroup = "IDENTITY" | "EQUIPMENT" | "OPTIONS" | "PRICING" | "SESSION";
export interface BehaviorDefinition {
  behavior: ConfiguratorBehavior;
  group: BehaviorGroup;
  /** Examples only; never use strings as position-dependent selectors. */
  cues: readonly string[];
  requiresStateVerification: boolean;
}
const definitions: readonly BehaviorDefinition[] = [
  { behavior: "SELECT_MODEL", group: "IDENTITY", cues: ["modelo", "model", "carline"], requiresStateVerification: true },
  { behavior: "SELECT_MODEL_YEAR", group: "IDENTITY", cues: ["ano modelo", "model year", "my"], requiresStateVerification: true },
  { behavior: "SELECT_TRIM", group: "IDENTITY", cues: ["versão", "trim", "grade"], requiresStateVerification: true },
  { behavior: "SELECT_POWERTRAIN", group: "IDENTITY", cues: ["motor", "engine", "transmissão"], requiresStateVerification: true },
  { behavior: "SELECT_DRIVETRAIN", group: "IDENTITY", cues: ["tração", "drivetrain", "4x4"], requiresStateVerification: true },
  { behavior: "SELECT_COLOR", group: "IDENTITY", cues: ["cor", "pintura", "color"], requiresStateVerification: false },
  { behavior: "SELECT_WHEELS", group: "IDENTITY", cues: ["roda", "wheel"], requiresStateVerification: false },
  { behavior: "SELECT_UPHOLSTERY", group: "IDENTITY", cues: ["revestimento", "banco", "upholstery"], requiresStateVerification: false },
  { behavior: "READ_STANDARD_EQUIPMENT", group: "EQUIPMENT", cues: ["itens de série", "standard equipment"], requiresStateVerification: true },
  { behavior: "EXPAND_EQUIPMENT_GROUP", group: "EQUIPMENT", cues: ["ver mais", "expandir", "detalhes"], requiresStateVerification: true },
  { behavior: "COMPARE_TRIMS", group: "EQUIPMENT", cues: ["comparar versões", "compare trims"], requiresStateVerification: true },
  { behavior: "SELECT_PACKAGE", group: "OPTIONS", cues: ["pacote", "kit", "pack"], requiresStateVerification: true },
  { behavior: "EXPAND_PACKAGE_CONTENTS", group: "OPTIONS", cues: ["conteúdo do pacote", "itens incluídos"], requiresStateVerification: true },
  { behavior: "SELECT_INDIVIDUAL_OPTION", group: "OPTIONS", cues: ["opcionais", "individual option"], requiresStateVerification: true },
  { behavior: "APPLY_OPTION_DEPENDENCY", group: "OPTIONS", cues: ["requer", "requires", "obrigatório"], requiresStateVerification: true },
  { behavior: "DESELECT_INCOMPATIBLE_OPTION", group: "OPTIONS", cues: ["incompatível", "exclusivo", "replaces"], requiresStateVerification: true },
  { behavior: "READ_OPTION_PRICE", group: "PRICING", cues: ["preço adicional", "valor do opcional", "additional price"], requiresStateVerification: true },
  { behavior: "READ_VEHICLE_PRICE", group: "PRICING", cues: ["preço total", "preço público", "msrp"], requiresStateVerification: true },
  { behavior: "READ_SUMMARY", group: "SESSION", cues: ["resumo", "summary"], requiresStateVerification: true },
  { behavior: "READ_DISCLAIMER", group: "SESSION", cues: ["observações legais", "disclaimer", "condições"], requiresStateVerification: true },
  { behavior: "CHANGE_CONFIGURATION", group: "SESSION", cues: ["editar", "alterar", "change selection"], requiresStateVerification: true },
  { behavior: "RESTORE_CONFIGURATION", group: "SESSION", cues: ["reiniciar", "reset", "limpar seleção"], requiresStateVerification: true },
  { behavior: "IDENTIFY_PERSISTENT_CONFIGURATION", group: "SESSION", cues: ["configuração salva", "configuration id", "share configuration"], requiresStateVerification: true },
];

export function configuratorBehaviorCatalog(): readonly BehaviorDefinition[] {
  return definitions;
}

/** Predict behavior candidates from UI labels; the agent must still verify actual state transitions. */
export function recognizeConfiguratorBehaviors(labels: readonly string[]): ConfiguratorBehavior[] {
  const normalizedLabels = labels.map((label) =>
    label.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase(),
  );
  return definitions
    .filter((definition) => definition.cues.some((cue) => {
      const token = cue.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
      return normalizedLabels.some((label) => label.includes(token));
    }))
    .map((definition) => definition.behavior);
}
