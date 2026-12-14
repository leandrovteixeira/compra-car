import { createHash, randomUUID } from 'node:crypto';
import { FORD_DOCUMENT_REVISION } from '@compra-car/core/agents';
import type { AgentObject, AgentRunBundle } from '@compra-car/core/agent-platform';
import {
  AgentPlatformSupabaseAdapter,
  SpecSourceOrchestrationSupabaseAdapter,
  type LegacySupabaseClient,
} from '@compra-car/adapter-supabase';
import { FordSpecSupabaseAdapter } from '@compra-car/adapter-supabase/ford-spec';
import { currentAgentDiagnostics } from '@compra-car/adapter-openai';
import { fetchSourceObservation } from './source-monitor-transport';

export async function runFordSpecDocumentJob(input: {
  db: LegacySupabaseClient;
  jobId: string;
  createdAt: string;
  preserve: (bundle?: unknown) => Promise<void>;
  recoveryBundle?: AgentRunBundle;
}) {
  const adapter = new FordSpecSupabaseAdapter(input.db),
    d = currentAgentDiagnostics();
  const context = await adapter.context(input.jobId),
    s = context.snapshot,
    m = s.manifest;
  const reconcile = new SpecSourceOrchestrationSupabaseAdapter(input.db);
  const prior = await adapter.savedRun(input.jobId);
  if (prior) {
    if (prior.run_mode !== 'OFFICIAL_VERIFIED_SPEC_DOCUMENT')
      throw Error('FORD_SPEC_RECOVERY_SCOPE_INVALID');
    d?.result(input.jobId, 'PERSISTED');
    const reconciliation = await reconcile.reconcileRaster(input.jobId);
    return {
      runId: input.jobId,
      recoveredPersistedResult: true,
      reconciliation,
      coverage: await reconcile.refreshCoverage(s.productId, input.jobId),
      aiCalls: 0,
    };
  }
  let bundle = input.recoveryBundle;
  if (bundle?.run.id !== input.jobId) bundle = undefined;
  if (!bundle) {
    d?.stage('SOURCE_RESEARCH');
    const transport = await fetchSourceObservation(
      s.pdfUrl,
      new Headers({ 'user-agent': 'CompraCarSourceMonitor/1.0', accept: 'application/pdf' }),
    );
    const receipt = JSON.parse(JSON.stringify(transport.receipt)) as AgentObject;
    await adapter.recordTransport(input.jobId, receipt);
    if (
      transport.receipt.httpStatus !== 200 ||
      transport.receipt.contentSha256 !== m.pdfSha256 ||
      !transport.bytes ||
      transport.bytes.length > 8_000_000 ||
      transport.response?.url !== m.pdfUrl
    )
      throw Error('FORD_SPEC_DOCUMENT_CHANGED_OR_UNAVAILABLE');
    d?.stage('RESPONSE_PARSING');
    const now = new Date().toISOString();
    const findings: AgentRunBundle['findings'] = m.claims.map((c) => {
      const id = randomUUID();
      const fingerprint = createHash('sha256')
        .update(JSON.stringify([m.hash, c.ordinal, s.productId]))
        .digest('hex');
      return {
        finding: {
          id,
          runId: input.jobId,
          findingType: 'UNMATCHED_SPEC',
          fingerprint,
          subjectKey: JSON.stringify(['BR', s.productId, s.modelYear, m.pdfSha256, c.ordinal]),
          title: `Ford ${s.model} ${s.version} · ${c.rawLabel}`,
          summary: `Dado literal da coluna ${m.column}; ${m.identityEvidence}`,
          confidence: null,
          requiresReview: true,
          subject: {
            brand: 'Ford',
            model: s.model,
            officialVersionLabel: s.version,
            productId: s.productId,
            mmvId: s.mmvId,
            modelYear: s.modelYear,
          },
          proposal: {
            action: 'SPEC_AMBIGUOUS',
            sourceLabel: c.canonicalLabel,
            rawLabel: c.rawLabel,
            rawValue: c.rawValue,
            kind: c.kind,
            inputUnit: c.unit,
            candidateCodes: [c.targetCode],
            sourcePage: c.page,
            reviewOnly: true,
          },
          payload: {
            reasonCode: 'DETERMINISTIC_CANONICAL_CANDIDATE',
            sourceOrdinal: c.ordinal,
            sourceUrl: m.pdfUrl,
            sourceDocumentSha256: m.pdfSha256,
            sourceLocator: c.locator,
            extractionRevision: FORD_DOCUMENT_REVISION,
          },
          createdAt: now,
          updatedAt: now,
        },
        evidence: [
          {
            id: randomUUID(),
            findingId: id,
            sourceType: 'MANUFACTURER',
            sourceUrl: m.pdfUrl,
            sourceDomain: 'www.ford.com.br',
            title: `${s.version} · página ${c.page}`,
            excerpt: c.sourceExcerpt,
            evidenceFingerprint: fingerprint,
            metadata: {
              sourceSha256: m.pdfSha256,
              locator: c.locator,
              method: 'PDF_VERIFIED_TEXT',
            },
            capturedAt: now,
            createdAt: now,
          },
        ],
      };
    });
    bundle = {
      run: {
        id: input.jobId,
        agentType: 'SPEC_INTELLIGENCE',
        status: 'COMPLETED',
        market: 'BR',
        brand: 'Ford',
        provider: 'deterministic',
        runMode: 'OFFICIAL_VERIFIED_SPEC_DOCUMENT',
        schemaVersion: FORD_DOCUMENT_REVISION,
        startedAt: input.createdAt,
        completedAt: now,
        createdAt: now,
        updatedAt: now,
        createdBy: null,
        sourceCommitSha: null,
        error: null,
        input: {
          productId: s.productId,
          modelYear: s.modelYear,
          pdfUrl: m.pdfUrl,
          pdfSha256: m.pdfSha256,
          technicalSha256: s.technicalSha256,
        },
        summary: JSON.parse(
          JSON.stringify({
            rasterClaims: m.claims,
            claimsHash: m.hash,
            originalFindingRefs: [],
            extractedClaims: m.claims.length,
            aiCalls: 0,
            estimatedCostUsd: 0,
            sourceRaster: false,
            extractionMethod: 'SPRINT27_VERIFIED_EXCERPT_REPLAY',
            documentColumn: m.column,
            completeVehicle: false,
          }),
        ),
        configSnapshot: { maximumProviderCalls: 0, maximumUsd: 0 },
      },
      findings,
    };
    d?.stage('PERSIST_RECEIPT');
    await input.preserve(bundle);
    await adapter.recordTransport(input.jobId, receipt);
  }
  d?.stage('PERSIST_RESULT');
  await new AgentPlatformSupabaseAdapter(input.db).persistRunBundle(bundle);
  d?.result(input.jobId, 'PERSISTED');
  const reconciliation = await reconcile.reconcileRaster(input.jobId);
  return {
    runId: input.jobId,
    reconciliation,
    coverage: await reconcile.refreshCoverage(s.productId, input.jobId),
    aiCalls: 0,
    estimatedCostUsd: 0,
  };
}
