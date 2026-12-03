import type { MmvDiscoveryIdentity } from '@compra-car/core/agents';
import type { ConfiguratorIdentity } from './configurator-evidence';
import type { ConfiguratorTrim } from './configurator-driver';

/**
 * Read-only identity hints for the existing MMV Agent.
 * A configurator version is not a canonical MMV and is not a products row.
 */
export interface ConfiguratorMmvLead {
  readonly identity: MmvDiscoveryIdentity;
  readonly market: string;
  readonly observedModelYear: number | null;
  readonly sourceUrl: string;
  readonly requiresMmvResolution: true;
  readonly cannotCreateProduct: true;
  readonly provenance: 'OFFICIAL_CONFIGURATOR_CANDIDATE';
}
export function projectConfiguratorMmvLeads(input: {
  readonly brand: string;
  readonly model: string;
  readonly market: string;
  readonly sourceUrl: string;
  readonly trims: readonly ConfiguratorTrim[];
}): readonly ConfiguratorMmvLead[] {
  const source = new URL(input.sourceUrl);
  if (source.protocol !== 'https:') throw new Error('CONFIGURATOR_MMV_SOURCE_INVALID');
  if (!input.brand.trim() || !input.model.trim() || !input.market.trim())
    throw new Error('CONFIGURATOR_MMV_IDENTITY_INCOMPLETE');
  const seen = new Set<string>();
  const leads: ConfiguratorMmvLead[] = [];
  for (const trim of input.trims) {
    if (!trim.label.trim() || !trim.selectorId.trim()) throw new Error('CONFIGURATOR_MMV_TRIM_INVALID');
    const key = trim.selectorId.toLocaleLowerCase('pt-BR') + '|' + String(trim.modelYear);
    if (seen.has(key)) continue;
    seen.add(key);
    leads.push({
      identity: {
        brand: input.brand, model: input.model, officialVersionLabel: trim.label,
        bodyStyle: null,
        discriminator: {
          commercialPowertrainLabel: null, propulsion: null,
          engineDisplacement: null, engineLabel: null,
          transmission: null, drivetrain: null,
        },
      },
      market: input.market,
      observedModelYear: trim.modelYear,
      sourceUrl: source.toString(),
      requiresMmvResolution: true,
      cannotCreateProduct: true,
      provenance: 'OFFICIAL_CONFIGURATOR_CANDIDATE',
    });
  }
  return leads;
}
/** No speculative resolution of production year or catalog productId. */
export function assertMmvResolutionBeforeSpecHandoff(input: {
  candidate: ConfiguratorIdentity;
  resolved: { brand: string; model: string; version: string; modelYear: number; productId: string };
}): void {
  if (!input.resolved.productId.trim() || input.candidate.modelYear === null ||
      input.candidate.modelYear !== input.resolved.modelYear ||
      [input.candidate.brand, input.candidate.model, input.candidate.version]
        .some((part, index) => part.trim().toLocaleLowerCase('pt-BR') !==
          [input.resolved.brand, input.resolved.model, input.resolved.version][index]!.trim().toLocaleLowerCase('pt-BR'))) {
    throw new Error('CONFIGURATOR_MMV_RESOLUTION_REQUIRED');
  }
}
