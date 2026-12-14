import { createHash, randomUUID } from 'node:crypto';
import {
  BRAND_MMV_CLASSIFICATION_REVISION,
  classifyFordIdentitySource,
  fordBuilder,
  classifiedSourceFingerprint,
  reconcileClassifiedMmvSources,
  type ClassifiedBrandSource,
} from '@compra-car/core/agents';
import {
  canonicalAgentJson,
  type AgentObject,
  type AgentRunBundle,
} from '@compra-car/core/agent-platform';
import {
  AgentPlatformSupabaseAdapter,
  CanonicalMmvSupabaseAdapter,
  type LegacySupabaseClient,
} from '@compra-car/adapter-supabase';
import { BrandMmvHandoffSupabaseAdapter } from '@compra-car/adapter-supabase/brand-mmv-handoff';
import { fetchSourceObservation } from './source-monitor-transport';
import { normalizeSourceHtml } from './source-monitor';
import { currentAgentDiagnostics } from '@compra-car/adapter-openai';

const object = (value: unknown) => JSON.parse(JSON.stringify(value)) as AgentObject;
const hash = (value: string) => createHash('sha256').update(value).digest('hex');
function runBundle(input: {
  id: string;
  kind: 'BRAND_CONNECTOR' | 'MMV_DISCOVERY';
  actor: string;
  started: string;
  input: AgentObject;
  summary: AgentObject;
}): AgentRunBundle {
  const now = new Date().toISOString();
  return {
    run: {
      id: input.id,
      agentType: input.kind,
      status: 'COMPLETED',
      market: 'BR',
      brand: 'Ford',
      provider: 'classified-sources',
      runMode: 'DETERMINISTIC_CANONICAL_HANDOFF',
      schemaVersion: '28D.1',
      startedAt: input.started,
      completedAt: now,
      createdAt: now,
      updatedAt: now,
      createdBy: input.actor,
      input: input.input,
      summary: input.summary,
      configSnapshot: {
        classificationRevision: BRAND_MMV_CLASSIFICATION_REVISION,
        automaticLiteralIdentity: true,
        maximumProviderCalls: 0,
      },
      error: null,
      sourceCommitSha: null,
    },
    findings: [],
  };
}

export async function runBrandIdentityClassification(
  db: LegacySupabaseClient,
  jobId: string,
): Promise<string> {
  currentAgentDiagnostics()?.stage('SOURCE_RESEARCH');
  const adapter = new BrandMmvHandoffSupabaseAdapter(db);
  const context = await adapter.context(jobId, 'BRAND_CONNECTOR');
  if (context.job.input.brandHandoffBundle) {
    const cached = context.job.input.brandHandoffBundle as AgentRunBundle;
    await new AgentPlatformSupabaseAdapter(db).persistRunBundle(cached);
    return cached.run.id;
  }
  const started = new Date().toISOString();
  const sources: ClassifiedBrandSource[] = [];
  const receipts: unknown[] = [];
  const previous = Array.isArray(context.job.input.classifiedSources)
    ? (context.job.input.classifiedSources as ClassifiedBrandSource[])
    : [];
  const entries =
    context.job.input.fordConfigurator === true
      ? [{ url: fordBuilder, type: 'MODEL_PAGE' }]
      : context.sources;
  for (const entry of [...new Map(entries.map((s) => [s.url, s])).values()]) {
    const old = await adapter.latestSnapshot(entry.url);
    const cached = previous.find(
      (s) => s.url === entry.url && s.snapshotId && s.sha256 && s.sha256 === old?.content_sha256,
    );
    if (cached) {
      sources.push(cached);
      continue;
    }
    let source: ClassifiedBrandSource;
    if (entry.type !== 'MODEL_PAGE') {
      source = classifyFordIdentitySource({
        url: entry.url,
        sourceType: entry.type,
        sha256: old?.content_sha256 ?? null,
        snapshotId: old?.id ?? null,
      });
    } else {
      const fetched = await fetchSourceObservation(
        entry.url,
        new Headers({ accept: 'text/html', 'user-agent': 'CompraCarSourceMonitor/1.0' }),
      );
      receipts.push(fetched.receipt);
      await adapter.preserveJob(
        jobId,
        context.job.claimed_at,
        object({
          ...context.job.input,
          classifiedSources: sources,
          sourceReceipts: receipts,
        }),
      );
      const html =
        fetched.bytes &&
        /html/iu.test(fetched.receipt.contentType ?? '') &&
        fetched.bytes.length <= 3_000_000
          ? new TextDecoder().decode(fetched.bytes)
          : undefined;
      const snapshotId = await adapter.snapshot({
        url: entry.url,
        type: entry.type,
        httpStatus: fetched.receipt.httpStatus ?? 599,
        sha256: fetched.receipt.contentSha256,
        normalizedSha256: html ? hash(normalizeSourceHtml(html)) : fetched.receipt.contentSha256,
        bytes: fetched.receipt.bytes,
        brandIdentityId: null,
      });
      source = classifyFordIdentitySource({
        url: entry.url,
        sourceType: entry.type,
        html,
        finalUrl: fetched.response?.url || entry.url,
        httpStatus: fetched.receipt.httpStatus ?? 599,
        sha256: fetched.receipt.contentSha256,
        snapshotId,
      });
    }
    sources.push(source);
    await adapter.preserveJob(
      jobId,
      context.job.claimed_at,
      object({ ...context.job.input, classifiedSources: sources, sourceReceipts: receipts }),
    );
  }
  const fingerprint = classifiedSourceFingerprint(sources);
  const bundle = runBundle({
    id: randomUUID(),
    kind: 'BRAND_CONNECTOR',
    actor: context.job.created_by,
    started,
    input: object({
      sourceBrandRunId: context.run.id,
      sourceFindingId: context.sourceFindingId,
      activeConnectorId: context.connector.id,
      activeConnectorFingerprint: context.connector.fingerprint,
      classificationRevision: BRAND_MMV_CLASSIFICATION_REVISION,
      classificationFingerprint: fingerprint,
      classifiedSources: sources,
    }),
    summary: object({
      aiCalls: 0,
      estimatedCostUsd: 0,
      sourcesClassified: sources.length,
      verifiedVariants: sources.reduce((n, s) => n + s.variants.length, 0),
      ambiguousSources: sources.filter((s) => s.status === 'AMBIGUOUS').length,
      noIdentitySources: sources.filter((s) => s.status === 'NO_IDENTITY').length,
      unavailableSources: sources.filter((s) => s.status === 'UNAVAILABLE').length,
      findings: 0,
    }),
  });
  currentAgentDiagnostics()?.stage('PERSIST_RECEIPT');
  await adapter.preserveJob(
    jobId,
    context.job.claimed_at,
    object({
      ...context.job.input,
      sourceReceipts: receipts,
      classifiedSources: sources,
      brandHandoffBundle: bundle,
    }),
  );
  currentAgentDiagnostics()?.stage('PERSIST_RESULT');
  await new AgentPlatformSupabaseAdapter(db).persistRunBundle(bundle);
  return bundle.run.id;
}

export async function runClassifiedMmvHandoff(
  db: LegacySupabaseClient,
  jobId: string,
): Promise<string> {
  currentAgentDiagnostics()?.stage('SOURCE_RESEARCH');
  const adapter = new BrandMmvHandoffSupabaseAdapter(db);
  const context = await adapter.context(jobId, 'MMV_DISCOVERY');
  const committed = context.job.input.mmvCanonicalReceipt;
  if (
    committed?.evidenceVersion === context.job.input.s28Planner.evidenceVersion &&
    typeof committed.runId === 'string' &&
    committed.runId === context.job.input.mmvHandoffRunId
  ) {
    // The canonical transaction already enriched the stored run. Replaying its
    // older frozen bundle would conflict with that immutable persistence receipt.
    return committed.runId;
  }
  const canonical = new CanonicalMmvSupabaseAdapter(db);
  let bundle = context.job.input.mmvHandoffBundle as AgentRunBundle | undefined;
  let proposal = context.job.input.canonicalProposal as AgentObject | undefined;
  if (!bundle || !proposal) {
    const mmvs = await canonical.listCanonicalMmvs({
      market: 'BR',
      brand: 'Ford',
      status: 'ACTIVE',
    });
    const actions = reconcileClassifiedMmvSources(context.classifiedSources, mmvs);
    const id = randomUUID(),
      now = new Date().toISOString();
    bundle = runBundle({
      id,
      kind: 'MMV_DISCOVERY',
      actor: context.job.created_by,
      started: now,
      input: object({
        sourceBrandRunId: context.run.id,
        evidenceVersion: context.job.input.s28Planner.evidenceVersion,
        actions,
      }),
      summary: object({
        aiCalls: 0,
        estimatedCostUsd: 0,
        classifiedSources: context.classifiedSources.length,
        literalVariants: actions.length,
        reusedIdentities: actions.filter((a) => a.kind === 'REUSE').length,
        newIdentities: actions.filter((a) => a.kind === 'CREATE').length,
      }),
    });
    const uncertain = [
      ...context.classifiedSources
        .filter((s) => s.ambiguities.length || (s.status === 'AMBIGUOUS' && !s.variants.length))
        .map((s) => ({
          url: s.url,
          reason: s.reason,
          detail: s.ambiguities.join('; ') || s.reason,
          model: s.model,
          version: null,
          candidateMmvIds: [] as readonly string[],
        })),
      ...actions
        .filter((a) => a.kind === 'AMBIGUOUS')
        .map((a) => ({
          url: a.sourceUrl,
          reason: a.reason,
          detail: `${a.variant.model} | ${a.variant.version}`,
          model: a.variant.model,
          version: a.variant.version,
          candidateMmvIds: a.candidateMmvIds,
        })),
    ];
    const keyed = uncertain.map((item) => ({
      ...item,
      fingerprint: hash(
        canonicalAgentJson([
          'brand-mmv-ambiguity-v1',
          item.url,
          item.reason,
          item.detail.replace(/trims\[\d+\]/gu, 'trims[]'),
          item.model,
        ]),
      ),
    }));
    const known = await adapter.knownAmbiguities(keyed.map((item) => item.fingerprint));
    bundle = {
      ...bundle,
      run: {
        ...bundle.run,
        summary: {
          ...bundle.run.summary,
          reusedAmbiguities: known.size,
          totalFindings: keyed.filter((item) => !known.has(item.fingerprint)).length,
          reviewRequired: keyed.filter((item) => !known.has(item.fingerprint)).length,
        },
      },
      findings: keyed
        .filter((item) => !known.has(item.fingerprint))
        .map((item) => {
          const fingerprint = item.fingerprint;
          const findingId = randomUUID();
          return {
            finding: {
              id: findingId,
              runId: id,
              findingType: 'AMBIGUOUS_MMV',
              fingerprint,
              subjectKey: `Ford:${item.url}:${item.reason}`,
              title: `Ford ${item.model ?? ''}: identidade a reconciliar`,
              summary: item.detail.slice(0, 1500),
              confidence: null,
              requiresReview: true,
              subject: {
                brand: 'Ford',
                model: item.model,
                officialVersionLabel: item.version,
                sourceUrl: item.url,
              },
              proposal: null,
              payload: {
                reasonCode:
                  item.reason === 'CANONICAL_DESCRIPTOR_AMBIGUITY'
                    ? 'DESCRIPTOR_ONLY_VARIATION'
                    : 'AMBIGUOUS_IDENTITY',
                sourceDiagnosticCode: item.reason,
                candidateMmvIds: item.candidateMmvIds,
                structuredCandidate: {
                  brand: 'Ford',
                  model: item.model,
                  officialVersionLabel: item.version,
                },
                sourceBrandRunId: context.run.id,
                automaticIdentityApplied: false,
              },
              createdAt: now,
              updatedAt: now,
            },
            evidence: [
              {
                id: randomUUID(),
                findingId,
                sourceType: 'MODEL_PAGE',
                sourceUrl: item.url,
                sourceDomain: 'www.ford.com.br',
                title: 'Identidade oficial com correspondência ambígua',
                excerpt: item.detail.slice(0, 1500),
                evidenceFingerprint: fingerprint,
                metadata: { classificationRevision: BRAND_MMV_CLASSIFICATION_REVISION },
                capturedAt: now,
                createdAt: now,
              },
            ],
          };
        }),
    };
    proposal = object({
      action: 'STAGE_MMV_IDENTITIES',
      market: 'BR',
      sourceJobId: jobId,
      identities: actions
        .filter((a) => a.kind !== 'AMBIGUOUS')
        .map((a) => ({
          identityKey: a.identityKey,
          brand: 'Ford',
          model: a.variant.model,
          officialVersionLabel: a.variant.version,
          bodyStyle: null,
          powertrainLabel: null,
          propulsion: null,
          engineDisplacement: null,
          resolvedMmvId: a.mmvId,
          sourceUrl: a.sourceUrl,
          sourceSha256: a.sourceSha256,
          sourceSnapshotId: a.sourceSnapshotId,
          modelYear: a.variant.modelYear,
          evidence: a.variant.evidence,
        })),
    });
    await adapter.preserveJob(
      jobId,
      context.job.claimed_at,
      object({
        ...context.job.input,
        mmvHandoffBundle: bundle,
        mmvHandoffRunId: id,
        canonicalProposal: proposal,
      }),
    );
  }
  currentAgentDiagnostics()?.stage('PERSIST_RESULT');
  await new AgentPlatformSupabaseAdapter(db).persistRunBundle(bundle);
  await canonical.applyClassifiedProposal({
    jobId,
    actor: context.job.created_by,
    proposal,
    evidenceVersion: context.job.input.s28Planner.evidenceVersion,
  });
  return bundle.run.id;
}
