import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { SemanticJobContext } from '@compra-car/adapter-supabase/source-semantic-handoff';
import type { CanonicalMmv } from '@compra-car/core/agents';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import { semanticDigest, SOURCE_SEMANTIC_VALIDATION } from '@compra-car/core/agents';

const state = vi.hoisted(() => ({
  context: null as unknown as SemanticJobContext,
  canonical: [] as Partial<CanonicalMmv>[],
  known: new Set<string>(),
  bundles: [] as AgentRunBundle[],
  contextError: false,
}));
vi.mock('@compra-car/adapter-supabase/source-semantic-handoff', () => ({
  SourceSemanticHandoffAdapter: class {
    async context() {
      if (state.contextError) throw Error('SEMANTIC_JOB_CONTEXT_FAILED');
      return state.context;
    }
    async knownFindings() {
      return state.known;
    }
    async identityHistory() {
      return [];
    }
    async preserve(_: unknown, bundle: AgentRunBundle) {
      state.context.job.input.semanticBundle = bundle;
    }
  },
}));
vi.mock('@compra-car/adapter-supabase', () => ({
  CanonicalMmvSupabaseAdapter: class {
    async listCanonicalMmvs() {
      return state.canonical;
    }
  },
  AgentPlatformSupabaseAdapter: class {
    async persistRunBundle(bundle: AgentRunBundle) {
      state.bundles.push(structuredClone(bundle));
    }
  },
}));
import { runSourceSemanticHandoff } from '../source-semantic-handoff-job';
const id = '00000000-0000-4000-8000-000000000001',
  date = '2026-12-20T21:00:00Z';
beforeEach(() => {
  state.canonical = [];
  state.known = new Set();
  state.bundles = [];
  state.contextError = false;
  state.context = {
    job: {
      id,
      job_type: 'BRAND_CONNECTOR',
      brand: 'Kia',
      market: 'BR',
      claimed_at: date,
      created_at: date,
      created_by: id,
      input: {},
    },
    evidence: {
      eventId: id,
      sourceUrl: 'https://www.kia.com.br/niro',
      sourceType: 'MODEL_PAGE',
      snapshotId: id,
      contentSha256: 'a'.repeat(64),
      observedAt: date,
      document: {
        revision: '28G.1',
        fingerprint: 'b'.repeat(64),
        text: 'Kia Niro EX Ano 2026 Modelo 2027',
        vehicles: [
          {
            model: 'Niro',
            version: 'EX',
            modelYear: 2027,
            locator: 'tabpanel:ex',
            excerpt: 'Kia Niro EX Ano 2026 Modelo 2027',
            semanticEvidence: {
              version: SOURCE_SEMANTIC_VALIDATION,
              sectionId: 'section:1',
              role: 'MAIN',
              context: 'Niro EX Ano 2026 Modelo 2027',
              contextDigest: semanticDigest('Niro EX Ano 2026 Modelo 2027'),
              pageHeading: 'Niro',
              publishedAt: null,
              sourceType: 'MODEL_PAGE',
              observedAt: date,
            },
          },
        ],
      },
    },
  };
});
describe('semantic handoff between existing agents, without providers', () => {
  it('Brand verifies actual evidence and hands off without fabricating findings', async () => {
    await runSourceSemanticHandoff({} as never, id, date);
    expect(state.bundles[0]!.findings).toEqual([]);
    expect(state.bundles[0]!.run.summary).toMatchObject({
      aiCalls: 0,
      literalVariants: 1,
      destination: 'MMV_HANDOFF_READY',
    });
  });
  it('MMV proposes a literal unknown identity for the existing review/apply contract', async () => {
    state.context.job.job_type = 'MMV_DISCOVERY';
    await runSourceSemanticHandoff({} as never, id, date);
    expect(state.bundles[0]!.findings[0]!.finding).toMatchObject({
      findingType: 'NEW_MODEL',
      requiresReview: true,
      proposal: {
        action: 'STAGE_MMV_IDENTITIES',
        reasonCode: 'NEW_MODEL',
        identities: [{ brand: 'Kia', model: 'Niro', officialVersionLabel: 'EX' }],
      },
    });
  });
  it('reuses an exact canonical MMV and passes explicit MY evidence downstream', async () => {
    state.context.job.job_type = 'MMV_DISCOVERY';
    state.canonical = [
      { id, brand: 'Kia', model: 'Niro', officialVersionLabel: 'EX', sourceFindingId: id },
    ];
    await runSourceSemanticHandoff({} as never, id, date);
    expect(state.bundles[0]!.findings).toEqual([]);
    expect(state.bundles[0]!.run.input.classifiedCandidates).toMatchObject([
      { candidate: { resolvedMmvId: id, modelYear: 2027 } },
    ]);
    expect(state.bundles[0]!.run.summary.matchedMmvs).toEqual([id]);
  });
  it('does not let another brand masquerade as an existing identity', async () => {
    state.context.job.job_type = 'MMV_DISCOVERY';
    state.canonical = [{ id, brand: 'Jeep', model: 'Niro', officialVersionLabel: 'EX' }];
    await runSourceSemanticHandoff({} as never, id, date);
    expect(state.bundles[0]!.findings).toHaveLength(1);
  });
  it('reuses the exact frozen bundle after restart/lost persistence acknowledgement', async () => {
    state.context.job.job_type = 'MMV_DISCOVERY';
    await runSourceSemanticHandoff({} as never, id, date);
    await runSourceSemanticHandoff({} as never, id, date);
    expect(state.bundles[0]).toEqual(state.bundles[1]);
  });
  it('does not persist work when policy/context denies it', async () => {
    state.contextError = true;
    await expect(runSourceSemanticHandoff({} as never, id, date)).rejects.toThrow(
      'SEMANTIC_JOB_CONTEXT_FAILED',
    );
    expect(state.bundles).toEqual([]);
  });
  it('refuses cached receipts for a different source fingerprint', async () => {
    await runSourceSemanticHandoff({} as never, id, date);
    state.context.evidence.document = {
      ...state.context.evidence.document,
      fingerprint: 'c'.repeat(64),
    };
    await expect(runSourceSemanticHandoff({} as never, id, date)).rejects.toThrow(
      'SEMANTIC_FROZEN_SCOPE_MISMATCH',
    );
  });
});
