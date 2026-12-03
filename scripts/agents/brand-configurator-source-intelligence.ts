import type {
  BrandConnectorResearch,
  BrandConnectorResearchProvider,
} from '@compra-car/core/agents';
import { recognizeConfiguratorBehaviors } from './configurator/configurator-behaviors';

/**
 * Enriches already-discovered configurator source entries using existing
 * research evidence. Does not fetch pages, execute scripts, or collect specs.
 * The Brand Connector remains a source-map proposal, not an extractor.
 */
export function enrichConfiguratorSources(
  research: BrandConnectorResearch,
): BrandConnectorResearch {
  let candidates = 0;
  let verifiedBehaviors = 0;
  const warnings = [...research.warnings];
  const sourceEntries = research.sourceEntries.map((entry) => {
    if (entry.type !== 'CONFIGURATOR') return entry;
    candidates++;
    const relevant = research.evidence.filter((e) => e.url === entry.url);
    const signals = relevant.flatMap((e) => [e.title, e.excerpt]);
    // A research summary may describe steps, but that is not an observed
    // browser state. Keep recognized patterns labelled as *hypotheses*.
    const recognized = recognizeConfiguratorBehaviors(signals);
    // The source URL is not validated by behavioral cues; existing connector
    // URL/official-domain validation remains authoritative.
    try {
      const url = new URL(entry.url);
      if (url.protocol !== 'https:') throw new Error('CONFIGURATOR_UNSAFE_SOURCE');
    } catch {
      warnings.push('Configurator source URL needs verification before behavioral analysis.');
    }
    if (recognized.length) verifiedBehaviors++;
    const behaviorLabels = recognized.slice(0, 8).join(', ');
    const evidenceNote = recognized.length
      ? ' | behavior candidates (research only): ' + behaviorLabels
      : ' | dynamic navigation behavior not yet evidenced';
    return {
      ...entry,
      notes: ((entry.notes ?? '').slice(0, Math.max(0, 450 - evidenceNote.length)) +
        evidenceNote).slice(0, 450),
    };
  });
  if (candidates && !verifiedBehaviors) {
    warnings.push('Configurator source(s) found, but interactive behaviors remain unverified.');
  }
  return {
    ...research,
    sourceEntries,
    warnings: warnings.slice(0, 40),
    checksPerformed: [
      ...research.checksPerformed,
      'Configurator behavior inventory from existing source research (no live browser)',
    ].slice(0, 100),
    verificationSummary: (
      research.verificationSummary +
      ' Configurator mapping: ' + candidates + ' source(s), ' +
      verifiedBehaviors + ' with behavioral research hints; navigation not verified.'
    ).slice(0, 1950),
  };
}

export function withConfiguratorSourceIntelligence(
  upstream: BrandConnectorResearchProvider,
): BrandConnectorResearchProvider {
  return {
    async researchConnector(input) {
      return enrichConfiguratorSources(await upstream.researchConnector(input));
    },
  };
}
