import { randomUUID } from 'node:crypto';
import { classifySupervisedSpecClaims27, extractJeepVersionClaims } from '@compra-car/core/agents';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import {
  AgentPlatformSupabaseAdapter,
  SpecSourceOrchestrationSupabaseAdapter,
} from '@compra-car/adapter-supabase';
import type { createLegacySupabaseClient } from '@compra-car/adapter-supabase';
import { currentPriceDiagnostics } from '@compra-car/adapter-openai';
import { fetchJeepSpecSource } from './jeep-spec-source';
import { runJeepRasterDocumentJob, recoverJeepRasterDocumentJob } from './jeep-raster-document-job';

export async function runJeepSpecSourceJob(input: {
  db: ReturnType<typeof createLegacySupabaseClient>;
  jobId: string;
  createdAt: string;
  preserve: (bundle?: unknown) => Promise<void>;
}) {
  const adapter = new SpecSourceOrchestrationSupabaseAdapter(input.db);
  const diagnostic = currentPriceDiagnostics();
  diagnostic?.stage('SOURCE_RESEARCH');
  const context = await adapter.readJob(input.jobId);
  const { snapshot } = context;
  if (context.persistedRasterRunId)
    return recoverJeepRasterDocumentJob({
      db: input.db,
      jobId: input.jobId,
      snapshot,
      runId: context.persistedRasterRunId,
    });
  const live = await fetchJeepSpecSource(snapshot.productId);
  if (live.technicalSha256 !== snapshot.technicalSha256 || live.pdfSha256 !== snapshot.pdfSha256)
    throw Error('SPEC_SOURCE_DOCUMENT_CHANGED');
  if (context.extractionRevision) return runJeepRasterDocumentJob({ ...input, live, context });
  const claims = extractJeepVersionClaims(live);
  const { catalog, aliases } = await adapter.catalog();
  const classified = classifySupervisedSpecClaims27({
    brand: 'Jeep',
    model: 'Compass',
    version: snapshot.version,
    modelYear: 2027,
    documentSha256: snapshot.technicalSha256,
    claims,
    catalog,
    aliases,
  });
  const now = new Date().toISOString();
  const findings: AgentRunBundle['findings'] = classified.map((c) => {
    const id = randomUUID();
    const claim = claims.find((x) => x.ordinal === c.ordinal)!;
    return {
      finding: {
        id,
        runId: input.jobId,
        findingType: 'UNMATCHED_SPEC',
        fingerprint: c.fingerprint,
        subjectKey: JSON.stringify([
          'BR',
          snapshot.productId,
          2027,
          snapshot.technicalSha256,
          c.ordinal,
        ]),
        title: ('Jeep Compass ' + snapshot.version + ' · ' + c.label).slice(0, 500),
        summary:
          'Dado explícito da versão oficial MY2027. Aplicabilidade revisada; valor e correspondência canônica sujeitos às regras existentes.',
        confidence: null,
        requiresReview: true,
        subject: {
          productId: snapshot.productId,
          mmvId: snapshot.mmvId,
          modelYear: 2027,
          brand: 'Jeep',
          model: 'Compass',
          officialVersionLabel: snapshot.version,
        },
        proposal: {
          action: c.status,
          sourceLabel: c.label,
          rawLabel: c.rawLabel,
          rawValue: c.rawValue,
          kind: c.kind,
          inputUnit: claim.unit ?? null,
          candidateCodes: [...c.candidateCodes],
          sourcePage: 1,
          reviewOnly: true,
        },
        payload: {
          reasonCode: c.status,
          sourceUrl: snapshot.htmlUrl,
          sourceExcerpt: claim.sourceExcerpt,
          sourceDocumentSha256: snapshot.pdfSha256,
          technicalSourceSha256: snapshot.technicalSha256,
          pdfUrl: snapshot.pdfUrl,
          sourceAuthority: 'MANUFACTURER',
          sourceVersionVerified: true,
          sourceModelYearVerified: true,
          sourceLocator: claim.locator,
          reviewOnly: true,
          canonicalWrites: false,
          productSpecWrites: false,
        },
        createdAt: now,
        updatedAt: now,
      },
      evidence: [
        {
          id: randomUUID(),
          findingId: id,
          sourceType: 'MANUFACTURER',
          sourceUrl: snapshot.htmlUrl,
          sourceDomain: 'www.jeep.com.br',
          title: snapshot.version + ' MY2027',
          excerpt: claim.sourceExcerpt,
          evidenceFingerprint: c.fingerprint,
          metadata: {
            sourceHash: snapshot.technicalSha256,
            locator: claim.locator,
            pdfUrl: snapshot.pdfUrl,
            pdfSha256: snapshot.pdfSha256,
            modelYearVerified: true,
          },
          capturedAt: now,
          createdAt: now,
        },
      ],
    };
  });
  const bundle: AgentRunBundle = {
    run: {
      id: input.jobId,
      agentType: 'SPEC_INTELLIGENCE',
      status: 'COMPLETED',
      market: 'BR',
      brand: 'Jeep',
      provider: 'deterministic',
      runMode: 'OFFICIAL_VERSION_SPEC_SOURCE_FIRST',
      schemaVersion: 'S28B-SPEC.1',
      startedAt: input.createdAt,
      completedAt: now,
      input: {
        jobId: input.jobId,
        productId: snapshot.productId,
        modelYear: 2027,
        sourceUrl: snapshot.htmlUrl,
        pdfUrl: snapshot.pdfUrl,
        pdfSha256: snapshot.pdfSha256,
        technicalSha256: snapshot.technicalSha256,
      },
      summary: {
        extractedClaims: claims.length,
        reviewFindings: findings.length,
        matchedAliases: classified.filter((c) => c.status === 'MATCHED_ALIAS').length,
        ambiguous: classified.filter((c) => c.status === 'SPEC_AMBIGUOUS').length,
        newSpecCandidates: classified.filter((c) => c.status === 'SPEC_NEW').length,
        aiCalls: 0,
        estimatedCostUsd: 0,
        canonicalWrites: false,
        productSpecWrites: false,
        coverageStatus: 'PARTIAL_OFFICIAL_VERSION_FEATURES',
        fullPdfExtraction: false,
      },
      configSnapshot: { qaOnly: true, maximumUsd: 0, maximumProviderCalls: 0 },
      error: null,
      sourceCommitSha: null,
      createdBy: null,
      createdAt: now,
      updatedAt: now,
    },
    findings,
  };
  diagnostic?.result(input.jobId, 'NOT_PERSISTED');
  diagnostic?.stage('PERSIST_RECEIPT');
  await input.preserve(bundle);
  diagnostic?.stage('PERSIST_RESULT');
  diagnostic?.result(input.jobId, 'PERSISTING');
  await new AgentPlatformSupabaseAdapter(input.db).persistRunBundle(bundle);
  diagnostic?.result(input.jobId, 'PERSISTED');
  await input.preserve();
  const coverage = await adapter.refreshCoverage(snapshot.productId, input.jobId);
  return {
    runId: input.jobId,
    claims: claims.length,
    findings: findings.length,
    coverage,
    aiCalls: 0,
    estimatedCostUsd: 0,
  };
}
