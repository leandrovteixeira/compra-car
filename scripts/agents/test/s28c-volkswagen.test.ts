import { describe, expect, it, vi } from 'vitest';
import { S27_ORCHESTRATION_STAGES } from '@compra-car/core/agents';
import { planBrandWork, type PlannerSnapshot, type PlannerScope } from '../agent-work-plan';
import { dispatchBrandWorkPlan } from '../materialize-brand-work-plan';

// SIMULATED fixtures. No HTTP, database write, provider call or real human decision.
const models = ['Polo', 'Virtus', 'Nivus', 'T-Cross', 'Taos', 'Tiguan', 'Amarok'];
const sources = [
  ...models.map((m) => `https://www.vw.com.br/fixture/${m.toLowerCase()}`),
  'https://www.vw.com.br/fixture/catalog',
];
const now = '2026-12-13T12:00:00Z';
function fixture(): PlannerSnapshot {
  const scopes: PlannerScope[] = models.map((model, i) => ({
    target: { model, version: 'Fixture', mmvId: `fixture-${i}`, modelYear: null, productId: null },
    facts: {
      watcherSourceVerified: true,
      brandSourceApproved: true,
      mmvCanonical: true,
      fipeStatus: 'NOT_CHECKED',
      hasCanonicalModelYear: false,
      modelYearApproved: false,
      priceSourceVerified: false,
      specSourcesVerified: false,
      specQuality: 'UNKNOWN',
      specCanonicalApproved: false,
    },
    gaps: [{ stage: 'FIPE_DISCOVERY', evidenceVersion: `source-${i}:v1`, firstSeenAt: now }],
  }));
  const enabled = Object.fromEntries(S27_ORCHESTRATION_STAGES.map((s) => [s, true]));
  return {
    capturedAt: now,
    policy: {
      version: 98,
      mode: 'SUPERVISED',
      paused: false,
      month_usd: 10,
      day_usd: 1,
      agent_day_usd: 0.5,
      global_slots: 1,
      brand_slots: 1,
      profiles: {
        agentControls: enabled,
        brandControls: { VOLKSWAGEN: { enabled: true, mode: 'WATCH', agents: enabled } },
        brandPlanner: {
          maxBatchSize: 1,
          enabledStages: S27_ORCHESTRATION_STAGES,
          priorityByStage: Object.fromEntries(
            S27_ORCHESTRATION_STAGES.map((s) => [s, 'P2']),
          ) as Record<(typeof S27_ORCHESTRATION_STAGES)[number], 'P2'>,
          agePromotionMs: 86400000,
          limitsByStage: {
            FIPE_DISCOVERY: {
              maxAttempts: 1,
              retryDelayMs: 0,
              maximumExposureUsd: 0,
              maxInputTokens: 0,
              maxOutputTokens: 0,
            },
          },
        },
      },
    },
    brands: [{ brand: 'Volkswagen', scopes, budgets: {} }],
    jobs: [],
    usage: { monthUsd: 0, dayUsd: 0, byAgentUsd: {}, activePaidJobs: 0, activePaidByBrand: {} },
  };
}
const jobs = (s: PlannerSnapshot) => planBrandWork(s).brands.flatMap((b) => b.jobs);
describe('S28C Volkswagen simulated incremental pipeline', () => {
  it('has eight source fixtures, seven models and eight individually controlled agents', () => {
    expect(sources).toHaveLength(8);
    expect(models).toHaveLength(7);
    expect(S27_ORCHESTRATION_STAGES).toHaveLength(8);
    expect(jobs(fixture()).filter((j) => j.state === 'READY')).toHaveLength(7);
  });
  it('materializes only one bounded deterministic candidate via the existing dispatcher', async () => {
    const materializeWork = vi.fn().mockResolvedValue({ simulated: true });
    await dispatchBrandWorkPlan(fixture(), { materializeWork }, 'fixture-actor', {
      simulate: false,
    });
    expect(materializeWork).toHaveBeenCalledOnce();
    expect(materializeWork.mock.calls[0]?.[0].proposals).toHaveLength(1);
    expect(materializeWork.mock.calls[0]?.[0].simulate).toBe(false);
  });
  it('SHADOW remains plan only', async () => {
    const s = fixture();
    const materializeWork = vi.fn();
    await dispatchBrandWorkPlan(
      { ...s, policy: { ...s.policy, mode: 'SHADOW' } },
      { materializeWork },
      'fixture',
      { simulate: false },
    );
    expect(materializeWork.mock.calls[0]?.[0].simulate).toBe(true);
  });
  it('does not repeat identical completed work after unrelated policy revision', () => {
    const s = fixture();
    const first = jobs(s)[0]!;
    const done = {
      id: 'done',
      brand: first.brand,
      stage: first.agent,
      target: first.target,
      idempotencyKey: first.idempotencyKey,
      status: 'COMPLETED' as const,
      attempts: 1,
      completedAt: now,
    };
    const replay = jobs({ ...s, jobs: [done], policy: { ...s.policy, version: 99 } });
    expect(replay.find((j) => j.idempotencyKey === first.idempotencyKey)?.state).toBe('UNCHANGED');
    expect(replay.filter((j) => j.state === 'READY')).toHaveLength(6);
  });
  it('replans only the MMV whose evidence changed', () => {
    const s = fixture();
    const first = jobs(s);
    const scopes = s.brands[0]!.scopes.map((v, i) =>
      i === 0 ? { ...v, gaps: v.gaps.map((g) => ({ ...g, evidenceVersion: 'source-0:v2' })) } : v,
    );
    const next = jobs({ ...s, brands: [{ ...s.brands[0]!, scopes }] });
    expect(
      next.filter((n) => !first.some((p) => p.idempotencyKey === n.idempotencyKey)),
    ).toHaveLength(1);
  });
  it('blocks review locally and resumes after a simulated legitimate decision receipt', () => {
    const s = fixture();
    const scopes = s.brands[0]!.scopes.map((v, i) =>
      i === 0 ? { ...v, gaps: v.gaps.map((g) => ({ ...g, review: 'WAITING' as const })) } : v,
    );
    expect(
      jobs({ ...s, brands: [{ ...s.brands[0]!, scopes }] }).filter((j) => j.state === 'READY'),
    ).toHaveLength(6);
    expect(jobs(s).filter((j) => j.state === 'READY')).toHaveLength(7);
  });
  it('retains rejected scopes outside runnable work', () => {
    const s = fixture();
    const scope = s.brands[0]!.scopes[0]!;
    const blocked = {
      ...scope,
      gaps: scope.gaps.map((g) => ({ ...g, review: 'REJECTED' as const })),
    };
    expect(jobs({ ...s, brands: [{ ...s.brands[0]!, scopes: [blocked] }] })[0]?.state).toBe(
      'WAITING_REVIEW',
    );
  });
  it('honors global pause before brand permission', () => {
    const s = fixture();
    expect(
      jobs({ ...s, policy: { ...s.policy, paused: true } }).every(
        (j) => j.reason === 'GLOBAL_PAUSED',
      ),
    ).toBe(true);
  });
  it('new unconfigured brands default disabled', () => {
    const s = fixture();
    expect(
      jobs({
        ...s,
        policy: { ...s.policy, profiles: { ...s.policy.profiles, brandControls: {} } },
      }).every((j) => j.reason === 'BRAND_DISABLED'),
    ).toBe(true);
  });
  it('honors brand × agent switches', () => {
    const s = fixture();
    const b = s.policy.profiles.brandControls!.VOLKSWAGEN!;
    expect(
      jobs({
        ...s,
        policy: {
          ...s.policy,
          profiles: {
            ...s.policy.profiles,
            brandControls: { VOLKSWAGEN: { ...b, agents: { FIPE_DISCOVERY: false } } },
          },
        },
      }).every((j) => j.reason === 'BRAND_AGENT_DISABLED'),
    ).toBe(true);
  });
  it('reduces only new discovery under brand backlog, then resumes automatically', () => {
    const s = fixture();
    const scope = s.brands[0]!.scopes[0]!;
    const scopes = [
      {
        ...scope,
        facts: { ...scope.facts, watcherSourceVerified: false },
        gaps: [
          {
            stage: 'WATCHER' as const,
            evidenceVersion: 'discovery-v2',
            firstSeenAt: now,
            discoveryCycle: true,
          },
        ],
      },
      ...Array.from({ length: 20 }, (_, i) => ({
        ...scope,
        target: { ...scope.target!, mmvId: `waiting-${i}` },
        gaps: scope.gaps.map((g) => ({ ...g, review: 'WAITING' as const })),
      })),
    ];
    const blocked = jobs({ ...s, brands: [{ ...s.brands[0]!, scopes }] });
    expect(blocked.some((j) => j.reason === 'BRAND_DISCOVERY_BACKPRESSURE')).toBe(true);
    expect(
      jobs({ ...s, brands: [{ ...s.brands[0]!, scopes: scopes.slice(0, 1) }] })[0]?.state,
    ).toBe('READY');
  });
  it('paid paths stay blocked in WATCH without interfering with deterministic work', () => {
    const s = fixture();
    const scope = s.brands[0]!.scopes[0]!;
    const paid = {
      ...scope,
      target: { ...scope.target!, modelYear: 2027, productId: 1 },
      facts: { ...scope.facts, hasCanonicalModelYear: true, modelYearApproved: true },
      gaps: [
        {
          stage: 'PRICE_INTELLIGENCE' as const,
          evidenceVersion: 'commercial-v1',
          firstSeenAt: now,
        },
      ],
    };
    const plan = jobs({
      ...s,
      brands: [{ ...s.brands[0]!, scopes: [...s.brands[0]!.scopes, paid] }],
    });
    expect(plan.find((j) => j.agent === 'PRICE_INTELLIGENCE')?.reason).toBe(
      'WATCH_DETERMINISTIC_ONLY',
    );
    expect(plan.filter((j) => j.agent === 'FIPE_DISCOVERY' && j.state === 'READY')).toHaveLength(7);
  });
  it('does not retry a failed attempt beyond its existing retry contract', () => {
    const s = fixture();
    const j = jobs(s)[0]!;
    expect(
      jobs({
        ...s,
        jobs: [
          {
            id: 'failed',
            brand: j.brand,
            stage: j.agent,
            target: j.target,
            idempotencyKey: j.idempotencyKey,
            status: 'FAILED',
            attempts: 1,
            completedAt: now,
          },
        ],
      }).find((n) => n.idempotencyKey === j.idempotencyKey)?.reason,
    ).toBe('RETRY_LIMIT');
  });
  it('rejects expanded budgets or concurrency', () => {
    const s = fixture();
    expect(() => jobs({ ...s, policy: { ...s.policy, global_slots: 2 } })).toThrow(
      'PLANNER_INVALID_POLICY',
    );
    expect(() => jobs({ ...s, policy: { ...s.policy, day_usd: 2 } })).toThrow(
      'PLANNER_INVALID_POLICY',
    );
  });
});
