import {
  reconcileSpecDocuments27,
  type CanonicalSpec27,
  type SpecTarget27,
} from '@compra-car/core/agents';
import {
  buildCompleteConfiguratorEquipmentReport,
  type CompleteConfiguratorEquipmentCapture,
} from './configurator-complete-capture';
import {
  previewConfiguratorCanonicalMatches,
  type CanonicalSpecReference,
  type ConfirmedScopedAlias,
} from './configurator-catalog-preview';
import { handoffConfiguratorToSpecAgent27 } from './configurator-spec-handoff';

/** The caller supplies current catalog snapshots and an independently resolved target. */
export function prepareBrowserEvidenceForSpecAgent(input: {
  capture: CompleteConfiguratorEquipmentCapture;
  catalog: readonly CanonicalSpecReference[];
  approvedAliases: readonly ConfirmedScopedAlias[];
  target?: SpecTarget27;
  existingCurrentSpecs?: readonly CanonicalSpec27[];
}) {
  const report = buildCompleteConfiguratorEquipmentReport(input.capture);
  const preview = previewConfiguratorCanonicalMatches({
    evidences: report.normalizedObservations,
    catalog: input.catalog,
    approvedAliases: input.approvedAliases,
  });
  const handoff =
    input.target && report.normalizedObservations.length
      ? handoffConfiguratorToSpecAgent27(report.normalizedObservations, input.target)
      : null;
  const binaryCatalog = input.catalog
    .filter((item) => item.active && item.type.toLowerCase() === 'binary')
    .map((item) => item.code);
  const reconciliation =
    handoff && input.target
      ? reconcileSpecDocuments27({
          target: input.target,
          documents: [handoff.document],
          binaryCatalog,
          existingCurrentSpecs: input.existingCurrentSpecs,
          aliases: input.approvedAliases
            .filter(
              (alias) =>
                alias.status === 'CONFIRMED' &&
                alias.market === input.capture.identity.market &&
                binaryCatalog.includes(alias.targetSpecCode),
            )
            .map((alias) => ({
              alias: alias.rawLabel,
              specCode: alias.targetSpecCode,
              approved: true,
              brand: alias.brand ?? undefined,
              model: alias.model ?? undefined,
            })),
        })
      : null;
  return {
    reconciliation,
    rawCapture: input.capture,
    preview,
    handoff,
    review: preview.rows.filter((row) => row.requiresReview),
    decompositionHints: report.decompositionHints,
    unprocessedSections: ['PACKAGES', 'OPTIONS'] as const,
    blockedCanonicalApplication: true as const,
  };
}
