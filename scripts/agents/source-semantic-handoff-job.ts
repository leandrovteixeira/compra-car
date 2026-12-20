import { createHash, randomUUID } from 'node:crypto';
import {
  AgentPlatformSupabaseAdapter,
  CanonicalMmvSupabaseAdapter,
  type LegacySupabaseClient,
} from '@compra-car/adapter-supabase';
import { SourceSemanticHandoffAdapter } from '@compra-car/adapter-supabase/source-semantic-handoff';
import type { AgentObject, AgentRunBundle } from '@compra-car/core/agent-platform';

const key = (value: string) =>
  value
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/gu, '')
    .toLowerCase()
    .replace(/\s+/gu, ' ')
    .trim();
const hash = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex');

/** Frozen source evidence -> existing Brand/MMV runs and review/apply contracts. No provider. */
export async function runSourceSemanticHandoff(
  db: LegacySupabaseClient,
  id: string,
  claimed: string,
): Promise<string> {
  const adapter = new SourceSemanticHandoffAdapter(db),
    context = await adapter.context(id, claimed);
  let bundle = context.job.input.semanticBundle as AgentRunBundle | undefined;
  if (
    bundle &&
    (bundle.run.id !== context.job.id ||
      bundle.run.brand !== context.job.brand ||
      bundle.run.market !== context.job.market ||
      bundle.run.agentType !== context.job.job_type ||
      bundle.run.input.evidenceVersion !== context.evidence.document.fingerprint)
  )
    throw Error('SEMANTIC_FROZEN_SCOPE_MISMATCH');
  if (!bundle) {
    const { job, evidence } = context,
      now = new Date().toISOString();
    const canonical =
      job.job_type === 'MMV_DISCOVERY'
        ? await new CanonicalMmvSupabaseAdapter(db).listCanonicalMmvs({
            brand: job.brand,
            market: job.market,
            status: 'ACTIVE',
          })
        : [];
    const proposed = evidence.document.vehicles.map((vehicle) => {
      const model = canonical.filter(
        (m) => key(m.brand) === key(job.brand) && key(m.model) === key(vehicle.model),
      );
      const exact = model.filter((m) => key(m.officialVersionLabel ?? '') === key(vehicle.version));
      return {
        vehicle,
        model,
        exact,
        fingerprint: hash([
          '28G-literal-mmv',
          job.market,
          key(job.brand),
          key(vehicle.model),
          key(vehicle.version),
        ]),
      };
    });
    const known = await adapter.knownFindings(
      job.job_type === 'MMV_DISCOVERY'
        ? proposed.filter((p) => p.exact.length !== 1).map((p) => p.fingerprint)
        : [],
    );
    const findings: AgentRunBundle['findings'][number][] = [];
    if (job.job_type === 'MMV_DISCOVERY')
      for (const p of proposed) {
        if (p.exact.length === 1 || known.has(p.fingerprint)) continue;
        const findingId = randomUUID(),
          identityKey = JSON.stringify([
            'mmv-current:v2',
            key(job.brand),
            key(p.vehicle.model),
            key(p.vehicle.version),
            null,
          ]);
        const ambiguous = p.exact.length > 1;
        const reasonCode = ambiguous
          ? 'AMBIGUOUS_IDENTITY'
          : p.model.length
            ? 'NEW_COMMERCIAL_VARIANT'
            : 'NEW_MODEL';
        const findingType = ambiguous
          ? 'AMBIGUOUS_MMV'
          : p.model.length
            ? 'NEW_VERSION'
            : 'NEW_MODEL';
        const identity = {
          identityKey,
          brand: job.brand,
          model: p.vehicle.model,
          officialVersionLabel: p.vehicle.version,
          bodyStyle: null,
          powertrainLabel: null,
          propulsion: null,
          engineDisplacement: null,
        };
        findings.push({
          finding: {
            id: findingId,
            runId: job.id,
            findingType,
            fingerprint: p.fingerprint,
            subjectKey: `${job.market}:${job.brand}:${p.vehicle.model}:${p.vehicle.version}`,
            title: `${job.brand} ${p.vehicle.model} ${p.vehicle.version}`,
            summary:
              'Identidade literal publicada em fonte oficial; aplicação pelo caminho existente de revisão MMV.',
            confidence: null,
            requiresReview: true,
            subject: {
              brand: job.brand,
              model: p.vehicle.model,
              officialVersionLabel: p.vehicle.version,
            },
            proposal: ambiguous
              ? null
              : {
                  action: 'STAGE_MMV_IDENTITIES',
                  reasonCode,
                  market: job.market,
                  identities: [identity],
                },
            payload: {
              reasonCode,
              sourceEventId: evidence.eventId,
              sourceSnapshotId: evidence.snapshotId,
              sourceSha256: evidence.contentSha256,
              structuredCandidate: {
                ...identity,
                modelYear: p.vehicle.modelYear,
                productionYear: p.vehicle.productionYear,
              },
              modelYearObservation: p.vehicle.modelYear,
              productionYearObservation: p.vehicle.productionYear,
              sourceLocator: p.vehicle.locator,
              automaticIdentityApplied: false,
            },
            createdAt: now,
            updatedAt: now,
          },
          evidence: [
            {
              id: randomUUID(),
              findingId,
              sourceType: evidence.sourceType as 'MODEL_PAGE',
              sourceUrl: evidence.sourceUrl,
              sourceDomain: new URL(evidence.sourceUrl).hostname,
              title: 'Identidade literal oficial',
              excerpt: p.vehicle.excerpt.slice(0, 1000),
              evidenceFingerprint: hash([p.fingerprint, evidence.contentSha256, p.vehicle.locator]),
              metadata: { sourceSnapshotId: evidence.snapshotId, revision: '28G.1' },
              capturedAt: evidence.observedAt,
              createdAt: now,
            },
          ],
        });
      }
    bundle = {
      run: {
        id: job.id,
        agentType: job.job_type,
        status: 'COMPLETED',
        brand: job.brand,
        market: job.market,
        provider: 'semantic-evidence',
        runMode: 'SOURCE_SEMANTIC_HANDOFF',
        schemaVersion: '28G.1',
        startedAt: job.claimed_at,
        completedAt: now,
        createdAt: now,
        updatedAt: now,
        createdBy: job.created_by,
        sourceCommitSha: null,
        error: null,
        input: {
          sourceEventId: evidence.eventId,
          sourceSnapshotId: evidence.snapshotId,
          evidenceVersion: evidence.document.fingerprint,
          classifiedCandidates: proposed
            .filter((p) => p.exact.length === 1)
            .map((p) => ({
              findingId: p.exact[0]!.sourceFindingId,
              runId: job.id,
              candidate: {
                brand: job.brand,
                model: p.vehicle.model,
                officialVersionLabel: p.vehicle.version,
                resolvedMmvId: p.exact[0]!.id,
                modelYear: p.vehicle.modelYear,
                productionYear: p.vehicle.productionYear,
              },
              evidence: [
                {
                  url: evidence.sourceUrl,
                  title: 'Identidade e ano/modelo literais',
                  excerpt: p.vehicle.excerpt.slice(0, 1000),
                  evidenceType: 'OTHER_OFFICIAL',
                  sourceKind: 'MANUFACTURER',
                },
              ],
            })),
          sourceBrandJobId: job.input.sourceBrandJobId ?? null,
        } as AgentObject,
        configSnapshot: { maximumProviderCalls: 0, maximumUsd: 0, revision: '28G.1' },
        summary: {
          aiCalls: 0,
          estimatedCostUsd: 0,
          literalVariants: proposed.length,
          matchedMmvs:
            job.job_type === 'MMV_DISCOVERY'
              ? proposed.filter((p) => p.exact.length === 1).map((p) => p.exact[0]!.id)
              : [],
          reusedFindings: known.size,
          totalFindings: findings.length,
          reviewRequired: findings.length,
          destination:
            job.job_type === 'BRAND_CONNECTOR'
              ? 'MMV_HANDOFF_READY'
              : findings.length
                ? 'MMV_REVIEW_REQUIRED'
                : 'CANONICAL_MMV_REUSED',
        },
      },
      findings,
    };
    await adapter.preserve(context, bundle);
  }
  await new AgentPlatformSupabaseAdapter(db).persistRunBundle(bundle);
  return bundle.run.id;
}
