import type { ConfiguratorIdentity, ConfiguratorObservation } from './configurator-evidence';
import { normalizeConfiguratorBatch } from './configurator-evidence';
import { classifyConfiguratorEquipmentLabel } from './playwright-configurator-port';
import { suggestEquipmentComponents } from './configurator-equipment-components';

export interface CompleteConfiguratorEquipmentCapture {
  identity: ConfiguratorIdentity;
  sourceUrl: string;
  observedAt: string;
  /** Entire read-only equipment list after selecting and verifying this trim. */
  equipmentLabels: readonly string[];
  /** Must be established by the browser adapter, not a claim about a default page. */
  selectedTrimConfirmed: boolean;
  /** A positive proof of refresh/stability for this trim; never use a fixed wait alone. */
  equipmentRefreshConfirmed: boolean;
  /** Location can change availability; record it as a commercial context. */
  locationCity: string;
  /** Optional displayed vehicle price; 'unavailable' must not become zero. */
  vehiclePriceText?: string;
  equipmentSourceUrl?: string;
  manufacturerVersionCode?: string;
}
export interface CompleteConfiguratorEquipmentReport {
  readonly identity: ConfiguratorIdentity;
  readonly locationCity: string;
  readonly sourceUrl: string;
  readonly sourceCount: number;
  readonly metadataCount: number;
  readonly equipmentCount: number;
  readonly duplicateCount: number;
  readonly normalizedObservations: ReturnType<typeof normalizeConfiguratorBatch>;
  readonly decompositionHints: ReadonlyArray<{
    label: string;
    components: ReturnType<typeof suggestEquipmentComponents>;
  }>;
  readonly price: { status: 'UNAVAILABLE' | 'UNVERIFIED'; value: null };
  readonly canonicalWrites: 0;
}

function trim(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}
function norm(value: string): string {
  return value.normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
    .toLocaleLowerCase('pt-BR').replace(/\s+/g, ' ').trim();
}
export function buildCompleteConfiguratorEquipmentReport(
  input: CompleteConfiguratorEquipmentCapture,
): CompleteConfiguratorEquipmentReport {
  if (!input.selectedTrimConfirmed || !input.equipmentRefreshConfirmed) {
    throw new Error('CONFIGURATOR_CAPTURE_NOT_VERIFIED');
  }
  const city = trim(input.locationCity);
  if (!city) throw new Error('CONFIGURATOR_LOCATION_MISSING');
  if (!Array.isArray(input.equipmentLabels) || input.equipmentLabels.length > 500) {
    throw new Error('CONFIGURATOR_EQUIPMENT_COUNT_INVALID');
  }
  const labels = input.equipmentLabels.map(x => trim(x));
  if (labels.some(x => !x)) throw new Error('CONFIGURATOR_EQUIPMENT_EMPTY_LABEL');
  // Never pretend that a 10-item pilot proves full coverage. The caller must
  // provide all labels from the source, without taking slice(0, 10).
  const observations: ConfiguratorObservation[] = [];
  const seen = new Set<string>();
  let metadataCount = 0;
  let duplicateCount = 0;
  for (const label of labels) {
    const classification = classifyConfiguratorEquipmentLabel(label);
    if (classification === 'METADATA') {
      metadataCount++;
      continue;
    }
    const key = norm(label);
    if (seen.has(key)) {
      duplicateCount++;
      continue;
    }
    seen.add(key);
    observations.push({
      identity: input.identity,
      sourceUrl: input.sourceUrl,
      observedAt: input.observedAt,
      navigationPath: [
        input.identity.model, input.identity.version,
        'Itens de Série', 'Cidade: ' + city,
      ],
      itemLabel: label,
      rawAvailability: classification === 'STD' ? 'de série' : 'não informado',
      evidenceText: label,
    });
  }
  const normalizedObservations = normalizeConfiguratorBatch(observations, input.identity);
  return {
    identity: { ...input.identity },
    locationCity: city,
    sourceUrl: input.sourceUrl,
    sourceCount: labels.length,
    metadataCount,
    equipmentCount: normalizedObservations.length,
    duplicateCount,
    normalizedObservations,
    decompositionHints: normalizedObservations.map(x => ({
      label: x.itemLabel, components: suggestEquipmentComponents(x.itemLabel),
    })).filter(x => x.components.length > 0),
    price: {
      status: /VALOR INDISPON[IÍ]VEL/iu.test(input.vehiclePriceText ?? '')
        ? 'UNAVAILABLE' : 'UNVERIFIED',
      value: null,
    },
    canonicalWrites: 0,
  };
}
