import { describe, expect, it, vi } from 'vitest';
import { S27_ORCHESTRATION_STAGES } from '@compra-car/core/agents';
import {
  planBrandWork,
  type PlannerPolicy,
  type PlannerScope,
  type PlannerSnapshot,
} from '../agent-work-plan';
import { dispatchBrandWorkPlan } from '../materialize-brand-work-plan';

const now = '2026-12-09T15:00:00Z';
const old = '2026-12-06T15:00:00Z';
const target = { mmvId: 'mmv-1', model: 'Ranger', version: 'XLS', modelYear: 2027, productId: 42 };
const facts: PlannerScope['facts'] = {
  watcherSourceVerified: true,
  brandSourceApproved: true,
  mmvCanonical: true,
  fipeStatus: 'CONFIRMED',
  hasCanonicalModelYear: true,
  modelYearApproved: true,
  priceSourceVerified: false,
  specSourcesVerified: true,
  specQuality: 'CORROBORATED',
  specCanonicalApproved: false,
};
const limit = {
  maxAttempts: 2,
  retryDelayMs: 30_000,
  maximumExposureUsd: 0.01,
  maxInputTokens: 500,
  maxOutputTokens: 50,
};
const policy: PlannerPolicy = {
  version: 1,
  mode: 'SHADOW',
  paused: false,
  month_usd: 10,
  day_usd: 0.1,
  agent_day_usd: 0.1,
  global_slots: 1,
  brand_slots: 1,
  profiles: {
    brandPlanner: {
      enabledStages: S27_ORCHESTRATION_STAGES,
      agePromotionMs: 86_400_000,
      priorityByStage: {
        WATCHER: 'P3',
        GENERATION_CLASSIFIER: 'P2',
        BRAND_CONNECTOR: 'P2',
        MMV_DISCOVERY: 'P2',
        FIPE_DISCOVERY: 'P1',
        PRODUCT_YEAR: 'P1',
        PRICE_INTELLIGENCE: 'P1',
        SPEC_INTELLIGENCE: 'P3',
      },
      limitsByStage: { PRICE_INTELLIGENCE: limit, SPEC_INTELLIGENCE: limit },
    },
  },
};
const budget = { capUsd: 1, reservedUsd: 0, unknownReservationCount: 0 };
const scope: PlannerScope = {
  target,
  facts,
  gaps: [
    { stage: 'PRICE_INTELLIGENCE', evidenceVersion: 'price-v1', firstSeenAt: now },
    { stage: 'SPEC_INTELLIGENCE', evidenceVersion: 'spec-v1', firstSeenAt: now },
  ],
};

function snapshot(scopes: readonly PlannerScope[] = [scope]): PlannerSnapshot {
  return {
    capturedAt: now,
    policy,
    brands: [
      {
        brand: ' Ford ',
        scopes,
        budgets: { PRICE_INTELLIGENCE: budget, SPEC_INTELLIGENCE: budget },
      },
    ],
    jobs: [],
    usage: { monthUsd: 0, dayUsd: 0, byAgentUsd: {}, activePaidJobs: 0, activePaidByBrand: {} },
  };
}

describe('brand work planning in SHADOW', () => {
  it('keeps disabled agents out of new admissions without hiding independent work', () => {
    const input = snapshot();
    const plan = planBrandWork({
      ...input,
      policy: {
        ...input.policy,
        profiles: { ...input.policy.profiles, agentControls: { PRICE_INTELLIGENCE: false } },
      },
    });
    expect(plan.brands[0]?.jobs).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          agent: 'PRICE_INTELLIGENCE',
          state: 'BLOCKED',
          reason: 'AGENT_ADMISSION_DISABLED',
        }),
        expect.objectContaining({ agent: 'SPEC_INTELLIGENCE', state: 'READY' }),
      ]),
    );
  });

  it('hands scoped candidates to the existing dispatcher in simulation', async () => {
    const input = snapshot([
      {
        ...scope,
        facts: {
          ...facts,
          fipeStatus: 'NOT_CHECKED',
          hasCanonicalModelYear: false,
          modelYearApproved: false,
        },
        gaps: [
          { stage: 'FIPE_DISCOVERY', firstSeenAt: now, evidenceVersion: 'fipe-1' },
          ...scope.gaps,
        ],
      },
    ]);
    const dispatcher = { materializeWork: vi.fn().mockResolvedValue({ simulated: true }) };
    const configured = {
      ...input,
      policy: {
        ...policy,
        profiles: { brandPlanner: { ...policy.profiles.brandPlanner, maxBatchSize: 1 } },
      },
    };
    await dispatchBrandWorkPlan(configured, dispatcher, 'admin', { simulate: false });
    expect(dispatcher.materializeWork).toHaveBeenCalledExactlyOnceWith(
      expect.objectContaining({
        expectedRevision: 1,
        actorId: 'admin',
        simulate: true,
        proposals: [expect.objectContaining({ agent: 'FIPE_DISCOVERY', state: 'READY' })],
      }),
    );
  });
  it('holds downstream work when a prerequisite has an explicit mandatory review', () => {
    const input = snapshot([
      {
        ...scope,
        gaps: [
          {
            stage: 'PRODUCT_YEAR',
            evidenceVersion: 'my-review',
            firstSeenAt: now,
            review: 'WAITING',
          },
          ...scope.gaps,
        ],
      },
    ]);
    const jobs = planBrandWork(input).brands[0]!.jobs;
    expect(jobs.find((j) => j.agent === 'PRICE_INTELLIGENCE')).toMatchObject({
      state: 'WAITING_REVIEW',
      reason: 'UPSTREAM_REVIEW_REQUIRED',
    });
  });
  it('infers missing work from an observation of canonical evidence', () => {
    const input = snapshot([
      {
        target: null,
        facts: { ...facts, brandSourceApproved: false },
        observation: { evidenceVersion: 'brand-observed', firstSeenAt: now },
        gaps: [],
      },
      { ...scope, observation: { evidenceVersion: 'mmv-observed', firstSeenAt: now }, gaps: [] },
    ]);
    const jobs = planBrandWork(input).brands[0]!.jobs;
    expect(jobs.map(({ agent }) => agent)).toEqual([
      'PRICE_INTELLIGENCE',
      'BRAND_CONNECTOR',
      'SPEC_INTELLIGENCE',
    ]);
    expect(jobs.find(({ agent }) => agent === 'BRAND_CONNECTOR')?.target).toBeNull();
  });
  it('plans bounded parallel jobs by canonical year, with stable keys and no dispatch', () => {
    const input = snapshot();
    const plan = planBrandWork(input);
    expect(plan).toMatchObject({ mode: 'SHADOW', reservationsCreated: 0, dispatchAllowed: false });
    const jobs = plan.brands[0]?.jobs ?? [];
    expect(jobs).toHaveLength(2);
    expect(jobs.map((j) => [j.brand, j.agent, j.state, j.dependsOnPlanKeys])).toEqual([
      ['FORD', 'PRICE_INTELLIGENCE', 'READY', []],
      ['FORD', 'SPEC_INTELLIGENCE', 'READY', []],
    ]);
    expect(jobs[0]).toMatchObject({ target, limits: limit, capacityPreview: 'FITS' });
    expect(jobs[1]?.capacityPreview).toBe('CONCURRENCY_LIMIT');
    expect(planBrandWork(snapshot([{ ...scope, gaps: [...scope.gaps].reverse() }]))).toEqual(plan);
  });

  it('reuses canonical evidence and reconciles the same revision against existing Agent Jobs', () => {
    const input = snapshot();
    const key = planBrandWork(input).brands[0]!.jobs[0]!.idempotencyKey;
    const completed = {
      id: 'existing-job',
      brand: 'FORD',
      stage: 'PRICE_INTELLIGENCE' as const,
      target,
      idempotencyKey: key,
      status: 'COMPLETED' as const,
      attempts: 1,
      completedAt: now,
    };
    const plan = planBrandWork({ ...input, jobs: [completed] });
    expect(plan.brands[0]?.jobs[0]).toMatchObject({
      state: 'UNCHANGED',
      reason: 'EVIDENCE_ALREADY_PROCESSED',
    });
    const updated = snapshot([
      {
        ...scope,
        facts: { ...facts, specCanonicalApproved: true },
        gaps: [{ ...scope.gaps[0]!, evidenceVersion: 'price-v2' }, scope.gaps[1]!],
      },
    ]);
    const newJobs = planBrandWork({ ...updated, jobs: [completed] }).brands[0]!.jobs;
    expect(newJobs[0]).toMatchObject({ state: 'READY' });
    expect(newJobs[0]?.idempotencyKey).not.toBe(key);
    expect(newJobs[1]).toMatchObject({ state: 'UNCHANGED', reason: 'VALID_EVIDENCE_REUSED' });
    const withActive = planBrandWork({ ...updated, jobs: [{ ...completed, status: 'RUNNING' }] });
    expect(withActive.brands[0]?.jobs[0]).toMatchObject({
      state: 'IN_PROGRESS',
      dependsOnJobIds: ['existing-job'],
    });
  });

  it('waits for mandatory reviews and keeps FIPE and MY independent', () => {
    const input = snapshot([
      {
        target: null,
        facts: { ...facts, watcherSourceVerified: false, brandSourceApproved: false },
        gaps: [
          { stage: 'WATCHER', evidenceVersion: 'watch-v1', firstSeenAt: now },
          {
            stage: 'BRAND_CONNECTOR',
            evidenceVersion: 'brand-v1',
            firstSeenAt: now,
            review: 'WAITING',
          },
        ],
      },
      {
        target: { ...target, modelYear: null },
        facts: {
          ...facts,
          brandSourceApproved: false,
          fipeStatus: 'NOT_CHECKED',
          hasCanonicalModelYear: false,
          modelYearApproved: false,
        },
        gaps: [
          { stage: 'FIPE_DISCOVERY', evidenceVersion: 'fipe-v1', firstSeenAt: now },
          { stage: 'PRODUCT_YEAR', evidenceVersion: 'my-v1', firstSeenAt: now },
          scope.gaps[0]!,
        ],
      },
    ]);
    const jobs = planBrandWork(input).brands[0]!.jobs;
    const find = (stage: string) => jobs.find((j) => j.agent === stage);
    expect(find('BRAND_CONNECTOR')).toMatchObject({
      state: 'WAITING_REVIEW',
      dependsOnPlanKeys: [find('WATCHER')!.idempotencyKey],
    });
    expect(find('PRODUCT_YEAR')).toMatchObject({
      state: 'READY',
      dependsOnPlanKeys: [],
    });
    expect(find('PRICE_INTELLIGENCE')?.state).toBe('WAITING_REVIEW');
    const backfill = snapshot([
      {
        target: { ...target, modelYear: null },
        facts: {
          ...facts,
          fipeStatus: 'UNAVAILABLE',
          hasCanonicalModelYear: false,
          modelYearApproved: false,
        },
        gaps: [{ stage: 'PRODUCT_YEAR', evidenceVersion: 'my-v2', firstSeenAt: now }],
      },
    ]);
    expect(planBrandWork(backfill).brands[0]?.jobs[0]?.state).toBe('READY');
  });

  it('uses configured classes and ages maintenance without outranking critical integrity', () => {
    const input = snapshot([
      {
        ...scope,
        gaps: [
          { ...scope.gaps[0]!, integrityBlocker: true },
          { ...scope.gaps[1]!, firstSeenAt: old, impact: 12 },
        ],
      },
    ]);
    expect(
      planBrandWork(input).brands[0]?.jobs.map((j) => [j.priority, j.effectivePriority]),
    ).toEqual([
      ['P0', 'P0'],
      ['P3', 'P0'],
    ]);
  });

  it('defers retries, resumes the same evidence key after backoff, and caps attempts', () => {
    const input = snapshot();
    const key = planBrandWork(input).brands[0]!.jobs[0]!.idempotencyKey;
    const failed = {
      id: 'existing-failure',
      brand: 'FORD',
      stage: 'PRICE_INTELLIGENCE' as const,
      target,
      idempotencyKey: key,
      status: 'FAILED' as const,
      attempts: 1,
      completedAt: now,
    };
    expect(planBrandWork({ ...input, jobs: [failed] }).brands[0]?.jobs[0]?.reason).toBe(
      'RETRY_BACKOFF',
    );
    const later = { ...input, capturedAt: '2026-12-09T15:01:00Z' };
    expect(planBrandWork({ ...later, jobs: [failed] }).brands[0]?.jobs[0]).toMatchObject({
      state: 'READY',
      idempotencyKey: key,
    });
    expect(
      planBrandWork({ ...later, jobs: [{ ...failed, attempts: 2 }] }).brands[0]?.jobs[0]?.reason,
    ).toBe('RETRY_LIMIT');
  });

  it('consults persisted budgets and slots again after renewal without creating a reservation', () => {
    const input = snapshot();
    const limited = planBrandWork({ ...input, usage: { ...input.usage, dayUsd: 3 } });
    expect(limited.brands[0]?.jobs[0]?.capacityPreview).toBe('BUDGET_EXHAUSTED');
    const active = planBrandWork({
      ...input,
      usage: { ...input.usage, activePaidJobs: 1, activePaidByBrand: { ford: 1 } },
    });
    expect(active.brands[0]?.jobs[0]?.capacityPreview).toBe('CONCURRENCY_LIMIT');
    const paused = planBrandWork({
      ...input,
      policy: { ...policy, paused: true, mode: 'DISABLED' },
    });
    expect(paused.brands[0]?.jobs[0]?.capacityPreview).toBe('PAUSED');
    expect(planBrandWork(input).brands[0]?.jobs[0]?.capacityPreview).toBe('FITS');
    for (const plan of [limited, active, paused]) {
      expect(plan).toMatchObject({ dispatchAllowed: false, reservationsCreated: 0 });
    }
  });
});
