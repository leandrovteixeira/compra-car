import { randomUUID } from 'node:crypto';
import { classifySupervisedSpecClaims27, type JeepSpecSnapshot } from '@compra-car/core/agents';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import {
  AgentPlatformSupabaseAdapter,
  SpecSourceOrchestrationSupabaseAdapter,
  type createLegacySupabaseClient,
} from '@compra-car/adapter-supabase';
import { currentPriceDiagnostics } from '@compra-car/adapter-openai';
import { replayVerifiedExcerpt } from './spec-extraction-replay';
import {
  JEEP_RASTER_REVISION,
  readJeepRasterClaims,
  rasterClaimsHash,
} from './jeep-raster-document';
export function originalRasterLabel(code: string | null, label: string): string {
  return (
    (
      {
        PW_0011: 'Potência máxima',
        PW_0020: 'Número de marchas',
        EX_0037: 'Teto solar panorâmico',
        PW_0001: 'Tipo de propulsão',
      } as Record<string, string>
    )[code ?? ''] ?? label
  );
}
export async function recoverJeepRasterDocumentJob(input: {
  db: ReturnType<typeof createLegacySupabaseClient>;
  jobId: string;
  runId: string;
  snapshot: JeepSpecSnapshot;
}) {
  if (input.runId !== input.jobId) throw Error('SPEC_RASTER_RECOVERY_SCOPE_INVALID');
  const adapter = new SpecSourceOrchestrationSupabaseAdapter(input.db),
    d = currentPriceDiagnostics();
  d?.result(input.runId, 'PERSISTED');
  d?.stage('PERSIST_RESULT');
  const reconciliation = await adapter.reconcileRaster(input.runId);
  const coverage = await adapter.refreshCoverage(input.snapshot.productId, input.runId);
  return {
    runId: input.runId,
    recoveredPersistedResult: true,
    reconciliation,
    coverage,
    aiCalls: 0,
    estimatedCostUsd: 0,
  };
}
export async function runJeepRasterDocumentJob(input: {
  db: ReturnType<typeof createLegacySupabaseClient>;
  jobId: string;
  createdAt: string;
  preserve: (bundle?: unknown) => Promise<void>;
  live: JeepSpecSnapshot;
  context: {
    extractionRevision?: string;
    originalFindings?: { id: string; label: string; rawValue: string }[];
  };
}) {
  if (input.context.extractionRevision !== JEEP_RASTER_REVISION)
    throw Error('SPEC_RASTER_REVISION_UNSUPPORTED');
  const s = input.live,
    adapter = new SpecSourceOrchestrationSupabaseAdapter(input.db),
    diagnostic = currentPriceDiagnostics();
  const claims = readJeepRasterClaims(s),
    { catalog, aliases } = await adapter.catalog();
  const candidates = classifySupervisedSpecClaims27({
    brand: 'Jeep',
    model: 'Compass',
    version: s.version,
    modelYear: 2027,
    documentSha256: s.pdfSha256,
    claims,
    catalog,
    aliases,
  });
  const rules = await adapter.extractionRules();
  const learned = claims.flatMap((c) =>
    replayVerifiedExcerpt(rules, {
      method: 'PDF_VERIFIED_TEXT',
      structure: 'operator-verified-pdf',
      sha256: s.pdfSha256,
      url: s.pdfUrl,
      locator: c.locator,
      excerpt: c.sourceExcerpt,
      standard: true,
    })
      .filter((x) => x.code === c.targetCode)
      .map((x) => ({ ordinal: c.ordinal, code: x.code, rawValue: x.rawValue })),
  );
  if (learned.some((x) => x.rawValue !== claims.find((c) => c.ordinal === x.ordinal)?.rawValue))
    throw Error('SPEC_RASTER_LEARNED_RULE_CONFLICT');
  const refs = claims.flatMap((c) => {
    const original = input.context.originalFindings?.find(
      (f) => f.label === originalRasterLabel(c.targetCode, c.label),
    );
    return original ? [{ ordinal: c.ordinal, findingId: original.id }] : [];
  });
  const now = new Date().toISOString();
  const findings: AgentRunBundle['findings'] = claims
    .filter((c) => !refs.some((r) => r.ordinal === c.ordinal))
    .map((c) => {
      const candidate = candidates.find((x) => x.ordinal === c.ordinal)!,
        id = randomUUID();
      return {
        finding: {
          id,
          runId: input.jobId,
          findingType: 'UNMATCHED_SPEC',
          fingerprint: candidate.fingerprint,
          subjectKey: JSON.stringify([
            'BR',
            s.productId,
            2027,
            s.pdfSha256,
            JEEP_RASTER_REVISION,
            c.ordinal,
          ]),
          title: ('Jeep Compass ' + s.version + ' · ' + c.label).slice(0, 500),
          summary:
            'Observação literal do PDF raster por região; reconciliação canônica transacional.',
          confidence: null,
          requiresReview: true,
          subject: {
            productId: s.productId,
            mmvId: s.mmvId,
            modelYear: 2027,
            brand: 'Jeep',
            model: 'Compass',
            officialVersionLabel: s.version,
          },
          proposal: {
            action: c.targetCode ? 'SPEC_AMBIGUOUS' : candidate.status,
            sourceLabel: c.label,
            rawLabel: c.rawLabel,
            rawValue: c.rawValue,
            kind: c.kind,
            inputUnit: c.unit,
            candidateCodes: c.targetCode ? [c.targetCode] : [...candidate.candidateCodes],
            sourcePage: 1,
            reviewOnly: true,
          },
          payload: {
            reasonCode: c.targetCode ? 'DETERMINISTIC_CANONICAL_CANDIDATE' : candidate.status,
            sourceUrl: s.pdfUrl,
            sourceExcerpt: c.sourceExcerpt,
            sourceDocumentSha256: s.pdfSha256,
            sourceOrdinal: c.ordinal,
            sourceLocator: c.locator,
            sourceAuthority: 'MANUFACTURER',
            sourceVersionVerified: true,
            sourceModelYearVerified: true,
            extractionRevision: JEEP_RASTER_REVISION,
          },
          createdAt: now,
          updatedAt: now,
        },
        evidence: [
          {
            id: randomUUID(),
            findingId: id,
            sourceType: 'MANUFACTURER',
            sourceUrl: s.pdfUrl,
            sourceDomain: 'www.jeep.com.br',
            title: s.version + ' MY2027 · página 1',
            excerpt: c.sourceExcerpt,
            evidenceFingerprint: candidate.fingerprint,
            metadata: {
              sourceSha256: s.pdfSha256,
              locator: c.locator,
              method: 'PDF_VERIFIED_TEXT',
              extractionRevision: JEEP_RASTER_REVISION,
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
      runMode: 'OFFICIAL_RASTER_SPEC_DOCUMENT',
      schemaVersion: JEEP_RASTER_REVISION,
      startedAt: input.createdAt,
      completedAt: now,
      input: {
        jobId: input.jobId,
        productId: s.productId,
        modelYear: 2027,
        pdfUrl: s.pdfUrl,
        pdfSha256: s.pdfSha256,
        technicalSha256: s.technicalSha256,
      },
      summary: {
        rasterClaims: claims,
        claimsHash: rasterClaimsHash(claims),
        originalFindingRefs: refs,
        learnedRuleReplay: learned,
        consultedRuleIds: rules.map((r) => r.decisionId),
        extractedClaims: claims.length,
        newObservations: findings.length,
        aiCalls: 0,
        estimatedCostUsd: 0,
        documentRegions: [
          'technical-table',
          'powertrain-band',
          'illustrated-captions',
          'equipment-column-1',
          'equipment-column-2',
          'equipment-column-3',
        ],
        allPagesRead: 1,
        sourceRaster: true,
        extractionMethod: 'SPRINT27_VERIFIED_EXCERPT_REPLAY',
        completeVehicle: false,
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
  diagnostic?.stage('PERSIST_RECEIPT');
  await input.preserve(bundle);
  diagnostic?.stage('PERSIST_RESULT');
  await new AgentPlatformSupabaseAdapter(input.db).persistRunBundle(bundle);
  diagnostic?.result(input.jobId, 'PERSISTED');
  await input.preserve();
  const reconciliation = await adapter.reconcileRaster(input.jobId);
  const coverage = await adapter.refreshCoverage(s.productId, input.jobId);
  return {
    runId: input.jobId,
    claims: claims.length,
    findings: findings.length,
    reconciliation,
    coverage,
    aiCalls: 0,
    estimatedCostUsd: 0,
  };
}
