import { createHash } from 'node:crypto';
import type {
  SpecDocument27, SpecObservation27, SpecTarget27, SpecEvidence27,
} from '@compra-car/core/agents';
import type { ConfiguratorEvidence } from './configurator-evidence';
import { suggestEquipmentComponents, type EquipmentComponentHint } from './configurator-equipment-components';

/**
 * Read-only bridge into the existing Spec Agent reconciliation contract.
 * No product creation, alias approval, catalog mutation, or database write.
 */
export interface ConfiguratorHandoff27 {
  document: SpecDocument27;
  skipped: readonly { label: string; reason: string }[];
  componentHints: readonly EquipmentComponentHint[];
  blockedCanonicalApplication: boolean;
}

function labelKey(raw: string): string {
  return raw.normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
    .toLocaleLowerCase('pt-BR').replace(/\s+/g, ' ').trim();
}
function sourceEvidence(item: ConfiguratorEvidence): SpecEvidence27 {
  const documentHash = createHash('sha256').update(JSON.stringify({
    url: item.sourceUrl, identityKey: item.identityKey, label: item.itemLabel,
    availability: item.availability, packageLabel: item.packageLabel ?? null,
    observedAt: item.observedAt, path: item.navigationPath, text: item.evidenceText,
  })).digest('hex');
  return {
    sourceId: 'CONFIGURATOR:' + new URL(item.sourceUrl).hostname,
    sourceUrl: item.sourceUrl,
    sourceFamilyId: 'CONFIGURATOR',
    documentHash, capturedAt: item.observedAt,
    authority: 'MANUFACTURER',
    methodology: 'Official configurator selection; per-trim observed state',
  };
}
export function handoffConfiguratorToSpecAgent27(
  evidences: readonly ConfiguratorEvidence[],
  target: SpecTarget27,
): ConfiguratorHandoff27 {
  if (!target.productId.trim() || !Number.isInteger(target.modelYear)) {
    throw new Error('CONFIGURATOR_SPEC_TARGET_UNRESOLVED');
  }
  const relevant = evidences.filter((e) =>
    labelKey(e.identity.brand) === labelKey(target.brand) &&
    labelKey(e.identity.model) === labelKey(target.model) &&
    labelKey(e.identity.version) === labelKey(target.version) &&
    e.identity.modelYear === target.modelYear,
  );
  if (relevant.length !== evidences.length) throw new Error('CONFIGURATOR_SPEC_MMV_MISMATCH');
  if (!relevant.length) throw new Error('CONFIGURATOR_SPEC_EVIDENCE_EMPTY');
  const first = relevant[0]!;
  const evidence = sourceEvidence(first);
  const skipped: { label: string; reason: string }[] = [];
  const componentHints: EquipmentComponentHint[] = [];
  const observations: SpecObservation27[] = [];
  const observed = new Map<string, string>();
  for (const item of relevant) {
    if (item.availability === 'UNKNOWN' || item.status === 'NEEDS_REVIEW') {
      skipped.push({ label: item.itemLabel, reason: item.reason ?? 'REVIEW_REQUIRED' });
      continue;
    }
    // An option in a pack is scoped to that pack; its status must not be
    // interpreted as standard on a base version.
    const normalized = labelKey(item.itemLabel) + '|' + (item.packageLabel ?? '');
    const previous = observed.get(normalized);
    if (previous && previous !== item.availability) {
      skipped.push({ label: item.itemLabel, reason: 'CONFIGURATOR_CONFLICTING_AVAILABILITY' });
      continue;
    }
    observed.set(normalized, item.availability);
    componentHints.push(...suggestEquipmentComponents(item.itemLabel));
    observations.push({
      label: item.itemLabel,
      kind: 'binary',
      value: item.availability === 'STD' ? 'STANDARD' :
        item.availability === 'OPT' ? 'OPTIONAL' : 'NOT_AVAILABLE',
      ...(item.packageLabel ? { feature: item.packageLabel } : {}),
      evidence: sourceEvidence(item),
    });
  }
  const sourceUrls = new Set(relevant.map((x) => x.sourceUrl));
  return {
    document: {
      target, evidence,
      observations,
      // A configurator listing isn't a certified exhaustive equipment inventory.
      completeEquipmentInventory: false,
    },
    skipped,
    componentHints,
    blockedCanonicalApplication: sourceUrls.size !== 1 || skipped.length > 0,
  };
}
