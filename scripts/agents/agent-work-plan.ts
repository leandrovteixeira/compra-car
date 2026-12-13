import { createHash } from 'node:crypto';
import {
  gateS27OrchestrationStage,
  S27_ORCHESTRATION_STAGES,
  type S27OrchestrationPreflight,
  type S27OrchestrationStage,
} from '@compra-car/core/agents';
import { catalogCompletion, type CatalogCompletionInput } from './catalog-completion';

export const priorities = ['P0', 'P1', 'P2', 'P3'] as const;
export type PlanPriority = (typeof priorities)[number];
type Stage = S27OrchestrationStage;
type Facts = Pick<
  S27OrchestrationPreflight,
  | 'watcherSourceVerified'
  | 'brandSourceApproved'
  | 'mmvCanonical'
  | 'fipeStatus'
  | 'hasCanonicalModelYear'
  | 'modelYearApproved'
  | 'priceSourceVerified'
  | 'specSourcesVerified'
  | 'specQuality'
  | 'specCanonicalApproved'
>;

export type PlannerPolicy = Readonly<{
  version: number;
  mode: 'DISABLED' | 'SHADOW' | 'SUPERVISED' | 'AUTONOMOUS';
  paused: boolean;
  month_usd: number;
  day_usd: number;
  agent_day_usd: number;
  global_slots: number;
  brand_slots: number;
  profiles: Readonly<{
    brandPlanner: PlannerSettings;
    agentControls?: Readonly<Record<string, boolean>>;
    brandControls?: Readonly<
      Record<
        string,
        Readonly<{
          enabled: boolean;
          mode: 'DISABLED' | 'SHADOW' | 'WATCH' | 'SUPERVISED' | 'AUTONOMOUS';
          agents: Readonly<Record<string, boolean>>;
        }>
      >
    >;
  }>;
}>;

type Limits = Readonly<{
  maxAttempts: number;
  retryDelayMs: number;
  maximumExposureUsd: number;
  maxInputTokens: number;
  maxOutputTokens: number;
}>;

export type PlannerSettings = Readonly<{
  maxBatchSize?: number;
  enabledStages: readonly Stage[];
  priorityByStage: Readonly<Record<Stage, PlanPriority>>;
  agePromotionMs: number;
  limitsByStage: Partial<Readonly<Record<Stage, Limits>>>;
}>;

export type PlannerTarget = Readonly<{
  model: string;
  version: string;
  mmvId: string | null;
  modelYear: number | null;
  productId: number | null;
}>;

export type PlannerSignal = Readonly<{
  stage: Stage;
  evidenceVersion: string;
  handoffRef?: string;
  firstSeenAt: string;
  integrityBlocker?: boolean;
  impact?: number;
  review?: 'WAITING' | 'REJECTED' | 'POSTPONED';
  /** New discovery only. Existing dependency work never inherits backpressure. */
  discoveryCycle?: boolean;
  configurationRevision?: string;
}>;

export type PlannerScope = Readonly<{
  target: PlannerTarget | null;
  facts: Facts;
  observation?: Readonly<Pick<PlannerSignal, 'evidenceVersion' | 'firstSeenAt'>>;
  gaps: readonly PlannerSignal[];
}>;

export type PlannerBrand = Readonly<{
  brand: string;
  scopes: readonly PlannerScope[];
  budgets: S27OrchestrationPreflight['paidBudgets'];
}>;

export type PlannerJob = Readonly<{
  id: string;
  brand: string;
  stage: Stage;
  target: PlannerTarget | null;
  idempotencyKey: string | null;
  status: 'QUEUED' | 'RUNNING' | 'COMPLETED' | 'FAILED' | 'CANCELLED';
  attempts: number;
  completedAt: string | null;
}>;

export type PlannerSnapshot = Readonly<{
  catalogCoverage?: readonly CatalogCompletionInput[];
  capturedAt: string;
  policy: PlannerPolicy;
  brands: readonly PlannerBrand[];
  jobs: readonly PlannerJob[];
  usage: Readonly<{
    monthUsd: number;
    dayUsd: number;
    byAgentUsd: Partial<Readonly<Record<Stage, number>>>;
    activePaidJobs: number;
    activePaidByBrand: Readonly<Record<string, number>>;
  }>;
}>;

type Capacity =
  | 'UNPAID'
  | 'FITS'
  | 'PAUSED'
  | 'WAITING'
  | 'LIMITS_NOT_CONFIGURED'
  | 'BUDGET_NOT_VERIFIED'
  | 'UNRECONCILED_RESERVATIONS'
  | 'BUDGET_EXHAUSTED'
  | 'CONCURRENCY_LIMIT';

/** Candidate for the existing dispatcher. This contract never authorizes dispatch. */
export type AgentWorkPlan = Readonly<{
  market: 'BR';
  brand: string;
  agent: Stage;
  target: PlannerTarget | null;
  priority: PlanPriority;
  effectivePriority: PlanPriority;
  firstSeenAt: string;
  impact: number;
  dependsOnJobIds: readonly string[];
  dependsOnPlanKeys: readonly string[];
  evidenceVersion: string;
  handoffRef?: string;
  idempotencyKey: string;
  requiresPaidReservation: boolean;
  limits: Limits | null;
  state: 'READY' | 'WAITING_REVIEW' | 'BLOCKED' | 'IN_PROGRESS' | 'UNCHANGED';
  reason: string;
  capacityPreview: Capacity;
  discoveryCycle?: boolean;
}>;

export type ShadowBrandPlan = Readonly<{
  catalogCompletion: readonly ReturnType<typeof catalogCompletion>[];
  mode: 'SHADOW';
  policyRevision: number;
  policyMode: PlannerPolicy['mode'];
  paused: boolean;
  capturedAt: string;
  dispatchAllowed: false;
  reservationsCreated: 0;
  brands: readonly Readonly<{ brand: string; jobs: readonly AgentWorkPlan[] }>[];
}>;

const dependencies: Partial<Record<Stage, readonly Stage[]>> = {
  BRAND_CONNECTOR: ['WATCHER'],
  MMV_DISCOVERY: ['BRAND_CONNECTOR'],
  FIPE_DISCOVERY: ['MMV_DISCOVERY'],
  PRODUCT_YEAR: ['MMV_DISCOVERY', 'FIPE_DISCOVERY'],
  PRICE_INTELLIGENCE: ['MMV_DISCOVERY', 'FIPE_DISCOVERY', 'PRODUCT_YEAR'],
  SPEC_INTELLIGENCE: ['MMV_DISCOVERY', 'FIPE_DISCOVERY', 'PRODUCT_YEAR'],
};

const normalize = (s: string) => s.trim().replace(/\s+/gu, ' ').toUpperCase();
const byText = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);
const money = (usd: number) => Math.round(usd * 1_000_000);

export function compareWorkPlans(a: AgentWorkPlan, b: AgentWorkPlan): number {
  return (
    byText(a.effectivePriority, b.effectivePriority) ||
    byText(a.priority, b.priority) ||
    b.impact - a.impact ||
    timestamp(a.firstSeenAt) - timestamp(b.firstSeenAt) ||
    byText(a.idempotencyKey, b.idempotencyKey)
  );
}

function timestamp(value: string): number {
  const parsed = Date.parse(value);
  if (!Number.isFinite(parsed)) throw new Error('PLANNER_INVALID_TIMESTAMP');
  return parsed;
}

function scopeKey(stage: Stage, target: PlannerTarget | null): string {
  if (stage === 'WATCHER' || stage === 'BRAND_CONNECTOR') return 'brand';
  if (!target) throw new Error('PLANNER_TARGET_REQUIRED');
  if (!normalize(target.model) || !normalize(target.version)) {
    throw new Error('PLANNER_TARGET_REQUIRED');
  }
  const identity = target.mmvId || [normalize(target.model), normalize(target.version)];
  const year =
    stage === 'PRICE_INTELLIGENCE' || stage === 'SPEC_INTELLIGENCE' ? target.modelYear : null;
  return JSON.stringify([identity, year]);
}

function jobScope(brand: string, stage: Stage, target: PlannerTarget | null): string {
  return JSON.stringify([brand, stage, scopeKey(stage, target)]);
}

function evidenceSatisfies(stage: Stage, facts: Facts): boolean {
  switch (stage) {
    case 'WATCHER':
      return facts.watcherSourceVerified;
    case 'BRAND_CONNECTOR':
      return facts.brandSourceApproved;
    case 'MMV_DISCOVERY':
      return facts.mmvCanonical;
    case 'GENERATION_CLASSIFIER':
      return false;
    case 'FIPE_DISCOVERY':
      return facts.fipeStatus === 'CONFIRMED' || facts.fipeStatus === 'UNAVAILABLE';
    case 'PRODUCT_YEAR':
      return facts.hasCanonicalModelYear && facts.modelYearApproved;
    case 'PRICE_INTELLIGENCE':
      return facts.priceSourceVerified;
    case 'SPEC_INTELLIGENCE':
      return facts.specCanonicalApproved;
  }
}

function validateScope({ facts, target }: PlannerScope): void {
  if (
    !facts ||
    ![
      facts.watcherSourceVerified,
      facts.brandSourceApproved,
      facts.mmvCanonical,
      facts.hasCanonicalModelYear,
      facts.modelYearApproved,
      facts.priceSourceVerified,
      facts.specSourcesVerified,
      facts.specCanonicalApproved,
    ].every((flag) => typeof flag === 'boolean') ||
    !['NOT_CHECKED', 'PENDING', 'CONFIRMED', 'UNAVAILABLE'].includes(facts.fipeStatus) ||
    !['UNKNOWN', 'AMBIGUOUS', 'CORROBORATED'].includes(facts.specQuality) ||
    (target &&
      target.modelYear !== null &&
      (!Number.isInteger(target.modelYear) || target.modelYear <= 0))
  )
    throw new Error('PLANNER_INVALID_EVIDENCE');
}

function scopeSignals(scope: PlannerScope): readonly PlannerSignal[] {
  if (!scope.observation) return scope.gaps;
  const stages: readonly Stage[] = !scope.target
    ? ['WATCHER', 'BRAND_CONNECTOR']
    : !scope.facts.mmvCanonical
      ? ['MMV_DISCOVERY']
      : ['FIPE_DISCOVERY', 'PRODUCT_YEAR', 'PRICE_INTELLIGENCE', 'SPEC_INTELLIGENCE'];
  const recorded = new Set(scope.gaps.map(({ stage }) => stage));
  const observation = scope.observation;
  return [
    ...scope.gaps,
    ...stages
      .filter((stage) => !recorded.has(stage) && !evidenceSatisfies(stage, scope.facts))
      .map((stage) => ({ stage, ...observation })),
  ];
}

function policyLimits(policy: PlannerPolicy) {
  const cfg = policy.profiles.brandPlanner;
  const bounded = (v: number, max: number) => Number.isFinite(v) && v > 0 && v <= max;
  if (
    !Number.isSafeInteger(policy.version) ||
    policy.version < 1 ||
    !['DISABLED', 'SHADOW', 'SUPERVISED', 'AUTONOMOUS'].includes(policy.mode) ||
    typeof policy.paused !== 'boolean' ||
    !bounded(policy.month_usd, 10) ||
    !bounded(policy.day_usd, 1) ||
    !bounded(policy.agent_day_usd, 0.5) ||
    policy.global_slots !== 1 ||
    policy.brand_slots !== 1 ||
    !cfg ||
    !bounded(cfg.agePromotionMs, Number.MAX_SAFE_INTEGER) ||
    !cfg.enabledStages.every((stage) => S27_ORCHESTRATION_STAGES.includes(stage)) ||
    !S27_ORCHESTRATION_STAGES.every((stage) =>
      priorities.includes(cfg.priorityByStage[stage] ?? 'P2'),
    )
  )
    throw new Error('PLANNER_INVALID_POLICY');
  for (const limit of Object.values(cfg.limitsByStage)) {
    if (
      !limit ||
      !Number.isSafeInteger(limit.maxAttempts) ||
      limit.maxAttempts < 1 ||
      ![limit.retryDelayMs, limit.maxInputTokens, limit.maxOutputTokens].every(
        (x) => Number.isSafeInteger(x) && x >= 0,
      ) ||
      !Number.isFinite(limit.maximumExposureUsd) ||
      limit.maximumExposureUsd < 0 ||
      limit.maximumExposureUsd > policy.agent_day_usd
    )
      throw new Error('PLANNER_INVALID_JOB_LIMITS');
  }
  return cfg;
}

function calculateCapacity(
  entries: readonly AgentWorkPlan[],
  brands: ReadonlyMap<string, PlannerBrand>,
  { policy, usage }: PlannerSnapshot,
): AgentWorkPlan[] {
  let month = money(usage.monthUsd);
  let day = money(usage.dayUsd);
  let active = usage.activePaidJobs;
  const perAgent = new Map(
    Object.entries(usage.byAgentUsd).map(([key, value]) => [key, money(value)]),
  );
  const perBrand = new Map(
    Object.entries(usage.activePaidByBrand).map(([key, value]) => [normalize(key), value]),
  );
  const scopeExposure = new Map<string, number>();
  return entries.map((entry) => {
    const preview = (): Capacity => {
      if (!entry.requiresPaidReservation) return 'UNPAID';
      if (entry.state !== 'READY') return 'WAITING';
      if (policy.paused || policy.mode === 'DISABLED') return 'PAUSED';
      const budget = brands.get(entry.brand)?.budgets[entry.agent];
      const cap = entry.limits?.maximumExposureUsd;
      if (!cap || !entry.limits?.maxInputTokens || !entry.limits.maxOutputTokens)
        return 'LIMITS_NOT_CONFIGURED';
      if (
        !budget ||
        ![budget.capUsd, budget.reservedUsd].every((x) => Number.isFinite(x) && x >= 0) ||
        !Number.isSafeInteger(budget.unknownReservationCount) ||
        budget.unknownReservationCount < 0
      )
        return 'BUDGET_NOT_VERIFIED';
      if (budget.unknownReservationCount > 0) return 'UNRECONCILED_RESERVATIONS';
      const estimate = money(cap);
      const agent = perAgent.get(entry.agent) ?? 0;
      const brand = perBrand.get(entry.brand) ?? 0;
      const key = JSON.stringify([entry.brand, entry.agent]);
      const held = scopeExposure.get(key) ?? money(budget.reservedUsd);
      if (
        day + estimate > money(policy.day_usd) ||
        month + estimate > money(policy.month_usd) ||
        agent + estimate > money(policy.agent_day_usd) ||
        held + estimate > money(budget.capUsd)
      )
        return 'BUDGET_EXHAUSTED';
      if (active >= policy.global_slots || brand >= policy.brand_slots) return 'CONCURRENCY_LIMIT';
      month += estimate;
      day += estimate;
      active += 1;
      perAgent.set(entry.agent, agent + estimate);
      perBrand.set(entry.brand, brand + 1);
      scopeExposure.set(key, held + estimate);
      return 'FITS';
    };
    return { ...entry, capacityPreview: preview() };
  });
}

export function planBrandWork(snapshot: PlannerSnapshot): ShadowBrandPlan {
  const cfg = policyLimits(snapshot.policy);
  const now = timestamp(snapshot.capturedAt);
  const usage = snapshot.usage;
  const activeBrandEntries = Object.entries(usage.activePaidByBrand);
  if (
    ![usage.dayUsd, usage.monthUsd, ...Object.values(usage.byAgentUsd)].every(
      (x) => Number.isFinite(x) && x >= 0,
    ) ||
    ![usage.activePaidJobs, ...activeBrandEntries.map(([, value]) => value)].every(
      (x) => Number.isSafeInteger(x) && x >= 0,
    ) ||
    new Set(activeBrandEntries.map(([brand]) => normalize(brand))).size !==
      activeBrandEntries.length ||
    activeBrandEntries.reduce((total, [, value]) => total + value, 0) !== usage.activePaidJobs
  )
    throw new Error('PLANNER_INVALID_USAGE');

  const brands = new Map<string, PlannerBrand>();
  const knownJobs = new Map<string, PlannerJob[]>();
  for (const job of snapshot.jobs) {
    // Older brand-wide jobs are conservatively treated as conflicts in their stage.
    const key =
      job.target || job.stage === 'WATCHER' || job.stage === 'BRAND_CONNECTOR'
        ? jobScope(normalize(job.brand), job.stage, job.target)
        : JSON.stringify([normalize(job.brand), job.stage, 'unscoped']);
    const list = knownJobs.get(key) ?? [];
    list.push(job);
    knownJobs.set(key, list);
  }

  const candidates = new Map<string, { entry: AgentWorkPlan; facts: Facts }>();
  for (const brandSnapshot of snapshot.brands) {
    const brand = normalize(brandSnapshot.brand);
    if (!brand || brands.has(brand)) throw new Error('PLANNER_INVALID_BRAND');
    brands.set(brand, brandSnapshot);
    for (const scope of brandSnapshot.scopes) {
      validateScope(scope);
      for (const gap of scopeSignals(scope)) {
        const scopeId = jobScope(brand, gap.stage, scope.target);
        if (
          candidates.has(scopeId) ||
          !S27_ORCHESTRATION_STAGES.includes(gap.stage) ||
          !gap.evidenceVersion.trim() ||
          (gap.impact !== undefined && (!Number.isFinite(gap.impact) || gap.impact < 0))
        )
          throw new Error('PLANNER_INVALID_GAP');
        const stage = gap.stage;
        const firstSeen = timestamp(gap.firstSeenAt);
        const priority = gap.integrityBlocker ? 'P0' : (cfg.priorityByStage[stage] ?? 'P2');
        const promotion = Math.floor(Math.max(0, now - firstSeen) / cfg.agePromotionMs);
        const key = createHash('sha256')
          .update(
            JSON.stringify([
              's28b',
              'BR',
              scopeId,
              gap.evidenceVersion,
              ...(gap.configurationRevision ? [gap.configurationRevision] : []),
            ]),
          )
          .digest('hex');
        const scopedJobs = knownJobs.get(scopeId) ?? [];
        const unscopedJobs = knownJobs.get(JSON.stringify([brand, stage, 'unscoped'])) ?? [];
        const active = [...scopedJobs, ...unscopedJobs].filter(
          (job) => job.status === 'QUEUED' || job.status === 'RUNNING',
        );
        const exact = scopedJobs.filter((job) => job.idempotencyKey === key);
        const completed = exact.some((job) => job.status === 'COMPLETED');
        const cancelled = exact.some((job) => job.status === 'CANCELLED');
        const failed = exact
          .filter((job) => job.status === 'FAILED')
          .sort((a, b) => byText(b.completedAt ?? '', a.completedAt ?? ''))[0];
        const limits = cfg.limitsByStage[stage] ?? null;
        const decision = gateS27OrchestrationStage(
          {
            ...scope.facts,
            market: 'BR',
            brand,
            productId: scope.target?.productId ?? null,
            activeJobs: [],
            enabledStages: S27_ORCHESTRATION_STAGES.filter(
              (s) => snapshot.policy.profiles.agentControls?.[s] !== false,
            ),
            paidBudgets: brandSnapshot.budgets,
          },
          stage,
          'SHADOW',
        );

        let state: AgentWorkPlan['state'] =
          decision.outcome === 'ELIGIBLE' ? 'READY' : decision.outcome;
        let reason = decision.reason;
        if (active.length) [state, reason] = ['IN_PROGRESS', 'EXISTING_ACTIVE_JOB'];
        else if (snapshot.policy.profiles.agentControls?.[stage] === false)
          [state, reason] = ['BLOCKED', 'AGENT_ADMISSION_DISABLED'];
        else if (gap.review) [state, reason] = ['WAITING_REVIEW', `REVIEW_${gap.review}`];
        else if (evidenceSatisfies(stage, scope.facts))
          [state, reason] = ['UNCHANGED', 'VALID_EVIDENCE_REUSED'];
        else if (completed) [state, reason] = ['UNCHANGED', 'EVIDENCE_ALREADY_PROCESSED'];
        else if (cancelled) [state, reason] = ['BLOCKED', 'CANCELLED_REQUIRES_NEW_EVIDENCE'];
        else if (failed && (!limits || failed.attempts >= limits.maxAttempts)) {
          [state, reason] = ['BLOCKED', 'RETRY_LIMIT'];
        } else if (
          failed &&
          (!failed.completedAt || now - timestamp(failed.completedAt) < (limits?.retryDelayMs ?? 0))
        ) {
          [state, reason] = ['BLOCKED', 'RETRY_BACKOFF'];
        }
        if (
          (stage === 'PRICE_INTELLIGENCE' || stage === 'SPEC_INTELLIGENCE') &&
          state === 'READY' &&
          (!scope.facts.mmvCanonical ||
            !scope.facts.hasCanonicalModelYear ||
            !scope.target?.mmvId ||
            !scope.target.modelYear)
        )
          [state, reason] = ['BLOCKED', 'CANONICAL_MMV_MY_REQUIRED'];

        const brandControl = snapshot.policy.profiles.brandControls?.[brand];
        if (state === 'READY' && snapshot.policy.mode !== 'SHADOW') {
          if (snapshot.policy.paused) [state, reason] = ['BLOCKED', 'GLOBAL_PAUSED'];
          else if (snapshot.policy.mode === 'DISABLED')
            [state, reason] = ['BLOCKED', 'GLOBAL_DISABLED'];
          else if (!brandControl?.enabled) [state, reason] = ['BLOCKED', 'BRAND_DISABLED'];
          else if (['DISABLED', 'SHADOW'].includes(brandControl.mode))
            [state, reason] = ['BLOCKED', 'BRAND_PLAN_ONLY'];
          else if (brandControl.agents[stage] !== true)
            [state, reason] = ['BLOCKED', 'BRAND_AGENT_DISABLED'];
          else if (brandControl.mode === 'WATCH' && decision.requiresPaidReservation)
            [state, reason] = ['BLOCKED', 'WATCH_DETERMINISTIC_ONLY'];
        }
        const backlog =
          snapshot.jobs.filter(
            (j) => normalize(j.brand) === brand && ['QUEUED', 'RUNNING'].includes(j.status),
          ).length +
          brandSnapshot.scopes.reduce(
            (total, s) => total + s.gaps.filter((g) => g.review === 'WAITING').length,
            0,
          );
        if (
          state === 'READY' &&
          gap.discoveryCycle &&
          ['WATCHER', 'BRAND_CONNECTOR', 'MMV_DISCOVERY'].includes(stage) &&
          backlog >= 20
        )
          [state, reason] = ['BLOCKED', 'BRAND_DISCOVERY_BACKPRESSURE'];

        candidates.set(scopeId, {
          facts: scope.facts,
          entry: {
            market: 'BR',
            brand,
            agent: stage,
            target: stage === 'WATCHER' || stage === 'BRAND_CONNECTOR' ? null : scope.target,
            priority,
            effectivePriority: priorities[Math.max(0, priorities.indexOf(priority) - promotion)]!,
            firstSeenAt: gap.firstSeenAt,
            impact: gap.impact ?? 0,
            dependsOnJobIds: active.map((job) => job.id).sort(byText),
            dependsOnPlanKeys: [],
            evidenceVersion: gap.evidenceVersion,
            ...(gap.discoveryCycle ? { discoveryCycle: true } : {}),
            ...(gap.handoffRef ? { handoffRef: gap.handoffRef } : {}),
            idempotencyKey: key,
            requiresPaidReservation: decision.requiresPaidReservation,
            state,
            reason,
            limits,
            capacityPreview: 'WAITING',
          },
        });
      }
    }
  }

  const entries = [...candidates.values()].map(({ entry, facts }): AgentWorkPlan => {
    const pending = (dependencies[entry.agent] ?? []).flatMap((stage) => {
      const upstream = candidates.get(jobScope(entry.brand, stage, entry.target))?.entry;
      if (upstream?.state === 'WAITING_REVIEW') return [upstream];
      if (
        evidenceSatisfies(stage, facts) ||
        (stage === 'FIPE_DISCOVERY' &&
          entry.agent !== 'PRODUCT_YEAR' &&
          facts.hasCanonicalModelYear)
      )
        return [];
      return upstream && upstream.state !== 'UNCHANGED' ? [upstream] : [];
    });
    if (!pending.length || entry.state === 'UNCHANGED' || entry.state === 'IN_PROGRESS')
      return entry;
    return {
      ...entry,
      dependsOnJobIds: [...new Set(pending.flatMap((upstream) => upstream.dependsOnJobIds))].sort(
        byText,
      ),
      dependsOnPlanKeys: pending.map((upstream) => upstream.idempotencyKey).sort(byText),
      ...(entry.state === 'READY'
        ? pending.some((upstream) => upstream.state === 'WAITING_REVIEW')
          ? { state: 'WAITING_REVIEW', reason: 'UPSTREAM_REVIEW_REQUIRED' }
          : { state: 'BLOCKED', reason: 'UPSTREAM_PLAN_PENDING' }
        : {}),
    };
  });
  entries.sort(compareWorkPlans);
  const grouped = new Map(
    [...brands.keys()].sort(byText).map((brand) => [brand, [] as AgentWorkPlan[]]),
  );
  for (const entry of calculateCapacity(entries, brands, snapshot))
    grouped.get(entry.brand)!.push(entry);
  return {
    mode: 'SHADOW',
    catalogCompletion: (snapshot.catalogCoverage ?? []).map(catalogCompletion),
    policyRevision: snapshot.policy.version,
    policyMode: snapshot.policy.mode,
    paused: snapshot.policy.paused,
    capturedAt: snapshot.capturedAt,
    dispatchAllowed: false,
    reservationsCreated: 0,
    brands: [...grouped].map(([brand, jobs]) => ({ brand, jobs })),
  };
}
