import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import {
  classifySupervisedSpecClaims27,
  type SpecTarget27,
  type SupervisedSpecClaim27,
} from '@compra-car/core/agents';
import { prepareBrowserEvidenceForSpecAgent } from './browser-worker-handoff';
import { parseCompleteCaptureBatch } from './complete-capture-cli';
import {
  reconcileSemanticCapture,
  type SemanticCatalogSpec,
  type SemanticGlobalAlias,
} from './configurator-semantic-reconciliation';
import { semanticKey } from './configurator-semantic-rules';

export type SpecInboxConfiguratorSnapshot = Readonly<{
  target: SpecTarget27;
  manufacturerVersionCode: string;
  catalog: readonly SemanticCatalogSpec[];
  aliases: readonly SemanticGlobalAlias[];
  pdf: {
    runId: string;
    sourceUrl: string;
    documentSha256: string;
    claims: readonly (SupervisedSpecClaim27 & { sourceExcerpt: string })[];
  };
}>;

function versionKey(version: string, model: string): string {
  const key = semanticKey(version);
  const prefix = semanticKey(model) + ' ';
  return key.startsWith(prefix) ? key.slice(prefix.length) : key;
}

export function previewInboxSpecWithConfigurator(
  captureJson: unknown,
  snapshot: SpecInboxConfiguratorSnapshot,
) {
  const captureBatch =
    captureJson && typeof captureJson === 'object' && 'batch' in captureJson
      ? captureJson.batch
      : captureJson;
  const batch = parseCompleteCaptureBatch(captureBatch);
  const { target, pdf, catalog, aliases } = snapshot;
  const matches = batch.captures.filter(
    ({ identity }) =>
      semanticKey(identity.brand) === semanticKey(target.brand) &&
      semanticKey(identity.model) === semanticKey(target.model) &&
      identity.modelYear === target.modelYear &&
      versionKey(identity.version, identity.model) === versionKey(target.version, target.model),
  );
  const capture = matches[0];
  if (
    matches.length !== 1 ||
    !capture ||
    !snapshot.manufacturerVersionCode ||
    capture.manufacturerVersionCode !== snapshot.manufacturerVersionCode ||
    capture.selectedTrimConfirmed !== true ||
    capture.equipmentRefreshConfirmed !== true
  )
    throw new Error('SPEC_CONFIGURATOR_TARGET_UNVERIFIED');
  if (
    new URL(pdf.sourceUrl).protocol !== 'https:' ||
    pdf.claims.some((claim) => !claim.sourceExcerpt.trim())
  ) {
    throw new Error('SPEC_CONFIGURATOR_PDF_EVIDENCE_MISSING');
  }

  const browser = prepareBrowserEvidenceForSpecAgent({
    capture,
    target: { ...target, version: capture.identity.version },
    catalog: catalog.map((spec) => ({
      code: spec.code,
      displayLabel: spec.label,
      type: spec.kind,
      unit: spec.unit,
      active: true,
    })),
    approvedAliases: aliases
      .filter((alias) => alias.locale === 'pt-BR' && alias.scope === 'GLOBAL')
      .map((alias) => ({
        rawLabel: alias.label,
        targetSpecCode: alias.code,
        status: alias.status,
        market: 'BR',
        brand: null,
        model: null,
      })),
  });
  const semantic = reconcileSemanticCapture({ ...batch, captures: [capture] }, catalog, aliases);
  const equipment = semantic.perMmv[0]!.rows.map((row) => {
    const matched = row.proposals.filter((proposal) => proposal.spec && !proposal.conflict).length;
    return {
      ...row,
      equipmentSourceUrl: capture.equipmentSourceUrl ?? null,
      availabilityCondition: row.evidence.availability === 'UNKNOWN' ? row.rawLabel : null,
      coverage:
        matched === row.proposals.length
          ? ('INTEGRAL' as const)
          : matched
            ? ('PARTIAL' as const)
            : ('ABSENT' as const),
    };
  });

  const pdfReconciliation = classifySupervisedSpecClaims27({
    ...target,
    documentSha256: pdf.documentSha256,
    claims: pdf.claims,
    catalog: catalog.map((spec) => ({ ...spec, id: spec.code })),
    aliases: aliases
      .filter((alias) => alias.locale === 'pt-BR' && alias.scope === 'GLOBAL')
      .map((alias) => ({
        label: alias.label,
        specCode: alias.code,
        approved: alias.status === 'CONFIRMED',
      })),
  });
  const pdfRows = pdfReconciliation.map((result) => ({
    ...result,
    ...pdf.claims.find((claim) => claim.ordinal === result.ordinal)!,
    sourceUrl: pdf.sourceUrl,
    runId: pdf.runId,
    requiresReview: true as const,
  }));
  const browserCandidates = equipment.flatMap((row) =>
    row.proposals.flatMap((proposal) =>
      proposal.spec && !proposal.conflict
        ? [
            {
              code: proposal.spec.code,
              label: row.rawLabel,
              proposedValue: proposal.value,
              proposedKind: proposal.kind,
              proposedUnit: proposal.unit,
              source: 'CONFIGURATOR' as const,
              url: row.evidence.sourceUrl,
            },
          ]
        : [],
    ),
  );
  const pdfCandidates = pdfRows.flatMap((row) =>
    row.candidateCodes.map((code) => ({
      code,
      label: row.label,
      sourceValue: row.rawValue,
      sourceKind: row.kind,
      sourceUnit: row.unit ?? null,
      source: 'PDF' as const,
      url: row.sourceUrl,
    })),
  );
  const aliasProposals = equipment.flatMap((row) => {
    const [proposal] = row.proposals;
    return row.proposals.length === 1 &&
      proposal?.basis === 'SEMANTIC' &&
      proposal.spec?.kind === 'binary' &&
      !proposal.conflict
      ? [
          {
            rawLabel: row.rawLabel,
            code: proposal.spec.code,
            kind: proposal.spec.kind,
            evidence: row.evidence,
            decision: 'PENDING_REVIEW' as const,
          },
        ]
      : [];
  });
  const suggestions = [...browserCandidates, ...pdfCandidates];
  return {
    dryRun: true,
    canonicalWrites: 0,
    target,
    summary: {
      capturedEquipment: equipment.length,
      standardEquipment: equipment.filter((row) => row.evidence.availability === 'STD').length,
      conditionalEquipment: equipment.filter((row) => row.evidence.availability === 'UNKNOWN')
        .length,
      integral: equipment.filter((row) => row.coverage === 'INTEGRAL').length,
      partial: equipment.filter((row) => row.coverage === 'PARTIAL').length,
      absent: equipment.filter((row) => row.coverage === 'ABSENT').length,
      pdfObservations: pdfRows.length,
      pdfWithCandidates: pdfRows.filter((row) => row.candidateCodes.length).length,
      configuratorSuggestions: browserCandidates.length,
      combinedUniqueCodes: new Set(suggestions.map((row) => row.code)).size,
      aliasProposals: aliasProposals.length,
    },
    equipment,
    pdf: pdfRows,
    suggestions,
    aliasProposals,
    browserHandoff: browser.handoff,
  };
}

async function main(args: string[]) {
  if (args.length !== 3) throw new Error('Expected capture.json snapshot.json report.json');
  const [capture, snapshot, output] = args.map((path) => resolve(path));
  const document = JSON.parse(
    await readFile(capture!, 'utf8').then((text) => text.replace(/^\uFEFF/u, '')),
  );
  const input = JSON.parse(
    await readFile(snapshot!, 'utf8').then((text) => text.replace(/^\uFEFF/u, '')),
  );
  const report = previewInboxSpecWithConfigurator(document, input);
  await writeFile(output!, JSON.stringify(report, null, 2) + '\n', { flag: 'wx' });
  console.log(JSON.stringify(report.summary));
}

if (process.argv[1]?.replaceAll('\\', '/').endsWith('/spec-inbox-configurator-preview.ts')) {
  main(process.argv.slice(2)).catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : 'SPEC_CONFIGURATOR_PREVIEW_FAILED');
    process.exitCode = 1;
  });
}
