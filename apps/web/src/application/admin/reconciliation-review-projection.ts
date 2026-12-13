import type {
  PriceReviewContext,
  SourceValidityReviewContext,
} from '@compra-car/core/agent-platform';
import type { LegacyDiscovery } from './agent-review-projection';
import type { ReviewInboxRow } from './agent-review-inbox';
export function enrichPriceReviewFindings(
  findings: readonly LegacyDiscovery[],
  contexts: ReadonlyMap<string, PriceReviewContext>,
): LegacyDiscovery[] {
  return findings.map((f) => {
    const p = contexts.get(f.id)?.identity;
    return p
      ? {
          ...f,
          subject: {
            ...f.subject,
            brand: p.brand,
            model: p.model,
            officialVersionLabel: p.version,
            modelYear: p.modelYear,
          },
        }
      : f;
  });
}
export const formatPriceReviewAmount = (p: PriceReviewContext | null | undefined) =>
  p?.amount && p.currencyCode === 'BRL'
    ? new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' }).format(
        Number(p.amount),
      )
    : null;
export function sourceValidityInboxRow(s: SourceValidityReviewContext): ReviewInboxRow {
  return {
    caseId: s.caseId,
    caseKind: 'SPEC_SOURCE_VALIDITY',
    findingId: s.id,
    runId: s.runId,
    fipeCandidate: null,
    identityDecision: null,
    findingType: 'SPEC_SOURCE_VALIDITY',
    sourceFindingType: 'SPEC_SOURCE_VALIDITY',
    sourceAgent: 'SPEC_INTELLIGENCE',
    specDisplayValue: 'MY ' + s.modelYear,
    sourceSheetLabel: s.document.name,
    agentLabel: 'Specs',
    reasonCode: null,
    businessKey: 'SPEC_SOURCE:' + s.id,
    brand: s.brand,
    model: s.model,
    version: s.version,
    selectedIdentity: null,
    possibleAppearanceVariant: false,
    title: 'Aplicabilidade da fonte técnica',
    shortDescription: s.document.name,
    recommendation: 'Conferir documento e aplicabilidade',
    confidence: null,
    evidenceCount: 1,
    evidencePreview: s.document.name,
    primaryEvidenceUrl: s.document.url,
    observedAt: s.observedAt,
    status: s.status,
    snapshotFingerprint: s.fingerprint,
    caseVersion: s.revision,
    legacyAccepted: false,
    priorRuns: 1,
    sourceValidity: s,
  };
}
