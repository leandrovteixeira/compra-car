import { createHash } from 'node:crypto';
import type {
  PlannerV2ReadPort,
  PlannerV2Snapshot,
  PlannerV1Observation,
} from '@compra-car/contracts';
import {
  plannerEntityKey,
  type PlannerCapability,
  type PlannerCoverage,
  type PlannerEntityRef,
  type PlannerGoal,
  type PlannerTarget,
} from '@compra-car/core/planner-v2';
import { assertLegacyServerRuntime } from './client';

export const PLANNER_V2_QA_PROJECT = 'shfsjyjxmgwnlexmdkcs' as const;
/** One MVCC statement; no planning/domain RPC, DDL, locks, claims or financial preflight. */
export const PLANNER_V2_SHADOW_SELECT = `
with policy as materialized (
 select * from public.qa_execution_policy_revisions order by version desc limit 1
), brands as materialized (
 select key as brand from policy, jsonb_each(profiles->'brandControls') where value->>'enabled'='true'
), models as materialized (
 select m.id,m.brand,m.market,m.model from public.catalog_models m join brands b on public.qa_s28f_key(m.brand)=b.brand
 where m.status='ACTIVE' and m.market='BR'
), mmvs as materialized (
 select m.id,m.model_id,m.brand,m.market,m.model,m.official_version_label
 from public.catalog_mmvs m join brands b on public.qa_s28f_key(m.brand)=b.brand where m.status='ACTIVE' and m.market='BR'
), products as materialized (
 select p.id,p.brand,p.model,p.version,p.model_year,p.mmv_id,p.is_public,
 (select md5(coalesce(string_agg((to_jsonb(s)-'created_at'-'updated_at')::text,'' order by (to_jsonb(s)-'created_at'-'updated_at')::text),''))
  from public.product_specs s where s.product_id=p.id) as spec_values_revision
 from public.products p join brands b on public.qa_s28f_key(p.brand)=b.brand where p.is_active
), years as materialized (
 select y.id,y.mmv_id,y.model_year,y.source_finding_id,y.last_confirmed_finding_id
 from public.catalog_mmv_model_years y join mmvs m on m.id=y.mmv_id where y.status='ACTIVE'
), jobs as materialized (
 select j.id,j.job_type,j.status,j.brand,j.input->>'productId' as product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') as mmv_id,
 coalesce(j.input->>'scope',j.input->>'evidenceVersion') as evidence_revision,
 j.created_at,j.completed_at,j.error->>'code' as error_code
 from public.agent_jobs j join brands b on public.qa_s28f_key(j.brand)=b.brand
 where j.input->>'productId' in (select id::text from products)
 or coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') in (select id::text from mmvs)
), relevant_jobs as materialized (
 select * from (select j.*,row_number() over(partition by job_type,product_id,mmv_id order by created_at desc,id) as rn from jobs j) x where rn<=5
)
select jsonb_build_object(
 'version','PLANNER_V2_QA_READ_V1','projectId','shfsjyjxmgwnlexmdkcs','capturedAt',statement_timestamp(),
 'policy',(select jsonb_build_object('version',version,'hash',md5(row_to_json(policy)::text),'paused',paused,'mode',mode,
  'dayUsd',day_usd,'monthUsd',month_usd,'globalSlots',global_slots,
  'agents',profiles->'agentControls','schedules',profiles->'agentSchedules','limits',profiles#>'{brandPlanner,limitsByStage}') from policy),
 'brands',coalesce((select jsonb_agg(brand order by brand) from brands),'[]'),
 'models',coalesce((select jsonb_agg(to_jsonb(m) order by id) from models m),'[]'),
 'mmvs',coalesce((select jsonb_agg(to_jsonb(m) order by id) from mmvs m),'[]'),
 'years',coalesce((select jsonb_agg(to_jsonb(y) order by id) from years y),'[]'),
 'fipe',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'mmv_id',f.mmv_id,'fipe_code',f.fipe_code,
  'reference_period',f.reference_period,'source_kind',f.source_kind,'source_finding_id',f.source_finding_id) order by f.id)
  from public.catalog_mmv_fipe_mappings f join mmvs m on m.id=f.mmv_id where f.status='CONFIRMED'),'[]'),
 'products',coalesce((select jsonb_agg(to_jsonb(p) order by id) from products p),'[]'),
 'prices',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'product_id',v.product_id,'starts_on',v.starts_on,'ends_on',v.ends_on,
  'next_starts_on',v.next_starts_on,'is_current',coalesce(c.is_current,false),
  'value_revision',md5(jsonb_build_object('amount',v.amount,'currency',v.currency_code,'source',v.source,'terms',v.commercial_terms)::text)) order by v.id)
  from public.vw_product_public_price_periods v join products p on p.id=v.product_id
  left join public.vw_current_product_public_prices c on c.id=v.id),'[]'),
 'spec',coalesce((select jsonb_agg(jsonb_build_object('product_id',c.product_id,'model_year',c.model_year,'status',c.status,'reason',c.status_reason,
  'confirmed',c.confirmed_count,'pending',c.pending_count,'inherited',c.inherited_count) order by c.product_id)
  from public.agent_spec_coverage c join products p on p.id=c.product_id and p.model_year=c.model_year),'[]'),
 'opportunities',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'brand',c.brand,'market',c.market,'model',c.model_hint,'status',c.status) order by c.id)
  from public.watcher_candidates c join brands b on public.qa_s28f_key(c.brand)=b.brand where c.market='BR'),'[]'),
 'v1Products',coalesce((select jsonb_agg(jsonb_build_object('product_id',o.product_id,'policy_version',o.policy_version,'checked_at',o.checked_at,'stages',o.stages) order by o.product_id)
  from public.qa_autonomy_gap_owners o join products p on p.id=o.product_id),'[]'),
 'v1Models',coalesce((select jsonb_agg(jsonb_build_object('id',c.model_id,'status',c.status,'next_at',c.next_at) order by c.model_id)
  from public.qa_canonical_model_checks c join models m on m.id=c.model_id),'[]'),
 'v1Mmvs',coalesce((select jsonb_agg(jsonb_build_object('id',c.mmv_id,'next_at',c.next_at,'attempts',c.attempts,'receipt',c.receipt) order by c.mmv_id)
  from public.qa_legacy_mmv_dependency_checks c join mmvs m on m.id=c.mmv_id),'[]'),
 'jobs',coalesce((select jsonb_agg(to_jsonb(j) order by id) from relevant_jobs j),'[]'),
 'reservations',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'job_id',r.job_id,'status',r.status,'actual_cost_usd',r.actual_cost_usd) order by r.id)
  from public.agent_spend_reservations r join relevant_jobs j on j.id=r.job_id),'[]'),
 'controls',jsonb_build_object('jobs',(select count(*) from public.agent_jobs),'reservations',(select count(*) from public.agent_spend_reservations),
  'unknown',(select count(*) from public.agent_spend_reservations where status='UNKNOWN'),
  'financialHistoryHash',(select md5(coalesce(string_agg(row_to_json(r)::text,'' order by id),'')) from public.agent_spend_reservations r),
  'catalogHash',(select md5(coalesce(string_agg(to_jsonb(p)::text,'' order by id),'')) from products p))
) as snapshot`;

type Row = Record<string, unknown>;
function object(v: unknown): Row {
  if (!v || typeof v !== 'object' || Array.isArray(v))
    throw new Error('PLANNER_V2_INVALID_READ_OBJECT');
  return v as Row;
}
function rows(v: unknown): Row[] {
  if (!Array.isArray(v)) throw new Error('PLANNER_V2_INVALID_READ_ARRAY');
  return v.map(object);
}
function text(v: unknown): string {
  if ((typeof v !== 'string' && typeof v !== 'number') || String(v).length === 0)
    throw new Error('PLANNER_V2_INVALID_READ_VALUE');
  return String(v);
}
function count(v: unknown): number {
  const n = Number(v);
  if (v === null || v === undefined || !Number.isSafeInteger(n) || n < 0)
    throw new Error('PLANNER_V2_INVALID_READ_COUNT');
  return n;
}
function stable(v: unknown): string {
  if (Array.isArray(v)) return `[${v.map(stable).sort().join(',')}]`;
  if (v && typeof v === 'object')
    return `{${Object.entries(v)
      .sort(([a], [b]) => a.localeCompare(b, 'en'))
      .map(([k, x]) => `${JSON.stringify(k)}:${stable(x)}`)
      .join(',')}}`;
  return JSON.stringify(v);
}
function revision(v: unknown): string {
  return createHash('sha256').update(stable(v)).digest('hex');
}
const AGENTS: Record<PlannerGoal, string> = {
  DISCOVER_MODELS: 'BRAND_CONNECTOR',
  DISCOVER_MMVS: 'MMV_DISCOVERY',
  RESOLVE_IDENTITY: 'MMV_DISCOVERY',
  MM: 'BRAND_CONNECTOR',
  MMV: 'MMV_DISCOVERY',
  FIPE: 'FIPE_DISCOVERY',
  MY: 'PRODUCT_YEAR',
  PRICE: 'PRICE_INTELLIGENCE',
  SPEC: 'SPEC_INTELLIGENCE',
  PRICE_RESEARCH: 'PRICE_INTELLIGENCE',
  SPEC_RESEARCH: 'SPEC_INTELLIGENCE',
};
/** Versioned capability inventory, not a promise that an adapter can accept a new scope. */
export const PLANNER_V2_M1_CAPABILITIES: readonly PlannerCapability[] = [
  {
    id: 'existing-brand',
    version: 'V1',
    goal: 'DISCOVER_MODELS',
    scopes: ['BRAND'],
    available: true,
    requiresProduct: false,
    requiresCanonicalMy: false,
    financialClass: 'PREFLIGHT_REQUIRED',
  },
  {
    id: 'existing-mmv',
    version: 'V1',
    goal: 'DISCOVER_MMVS',
    scopes: ['MM'],
    available: true,
    requiresProduct: false,
    requiresCanonicalMy: false,
    financialClass: 'PREFLIGHT_REQUIRED',
  },
  {
    id: 'existing-fipe',
    version: 'V1',
    goal: 'FIPE',
    scopes: ['MMV', 'PRODUCT'],
    available: true,
    requiresProduct: false,
    requiresCanonicalMy: false,
    financialClass: 'ZERO_PROVIDER',
  },
  {
    id: 'existing-my',
    version: 'V1',
    goal: 'MY',
    scopes: ['MMV', 'PRODUCT'],
    available: true,
    requiresProduct: false,
    requiresCanonicalMy: false,
    financialClass: 'PREFLIGHT_REQUIRED',
  },
  {
    id: 'existing-price',
    version: 'V1',
    goal: 'PRICE_RESEARCH',
    scopes: ['PRODUCT'],
    available: true,
    requiresProduct: true,
    requiresCanonicalMy: true,
    financialClass: 'PREFLIGHT_REQUIRED',
  },
  {
    id: 'existing-spec',
    version: 'V1',
    goal: 'SPEC_RESEARCH',
    scopes: ['PRODUCT'],
    available: true,
    requiresProduct: true,
    requiresCanonicalMy: true,
    financialClass: 'ZERO_PROVIDER',
  },
];

/** Interpret existing canonical facts, not raw page contents. Never verifies a new publication. */
export function normalizePlannerV2Snapshot(input: unknown): PlannerV2Snapshot {
  const raw = object(input);
  if (raw.version !== 'PLANNER_V2_QA_READ_V1' || raw.projectId !== PLANNER_V2_QA_PROJECT)
    throw new Error('PLANNER_V2_QA_ONLY');
  const capturedAt = text(raw.capturedAt);
  if (!Number.isFinite(Date.parse(capturedAt))) throw new Error('PLANNER_V2_INVALID_CAPTURE_TIME');
  const policy = object(raw.policy),
    agents = object(policy.agents),
    limits = object(policy.limits);
  if (typeof policy.paused !== 'boolean') throw new Error('PLANNER_V2_INVALID_POLICY');
  const brands = raw.brands;
  if (!Array.isArray(brands) || brands.some((b) => typeof b !== 'string'))
    throw new Error('PLANNER_V2_INVALID_BRANDS');
  const models = rows(raw.models),
    mmvs = rows(raw.mmvs),
    years = rows(raw.years),
    products = rows(raw.products),
    fipe = rows(raw.fipe),
    prices = rows(raw.prices),
    specs = rows(raw.spec),
    opportunities = rows(raw.opportunities);
  const jobs = rows(raw.jobs),
    reservations = rows(raw.reservations);
  // These dimensions are semantic fact inputs. Observed_at, V1 owner checks and poll timestamps are excluded.
  const targets: PlannerTarget[] = [];
  const v1: PlannerV1Observation[] = [];
  function validity(reference: string) {
    if (!reference.startsWith('published_current_price:'))
      return { validFrom: null, validUntil: null };
    const p = prices.find((p) => `published_current_price:${text(p.id)}` === reference);
    if (!p) throw new Error('PLANNER_V2_PRICE_PROOF_SCOPE_INVALID');
    const end = p.ends_on ? Date.parse(`${text(p.ends_on)}T00:00:00-03:00`) + 86400000 : null;
    const next = p.next_starts_on ? Date.parse(`${text(p.next_starts_on)}T00:00:00-03:00`) : null;
    const boundaries = [end, next].filter((d): d is number => d !== null);
    return {
      validFrom: `${text(p.starts_on)}T00:00:00-03:00`,
      validUntil: boundaries.length ? new Date(Math.min(...boundaries)).toISOString() : null,
    };
  }
  function add(
    entity: PlannerEntityRef,
    goal: PlannerGoal,
    identity: PlannerTarget['identity'],
    facts: unknown,
    proofRefs: string[] = [],
    coverageState?: PlannerCoverage['state'],
    confirmed = 0,
    obligationOwner?: PlannerEntityRef,
  ) {
    const factsRevision = revision(facts),
      entityKey = plannerEntityKey(entity);
    const coverage: PlannerCoverage = {
      state: coverageState ?? (proofRefs.length ? 'VERIFIED' : 'MISSING'),
      proofs: proofRefs.map((reference) => ({
        reference,
        entityKey,
        goal,
        verifier: 'EXISTING_CANONICAL_FACT_V1',
        factRevision: factsRevision,
        ...validity(reference),
      })),
      confirmed,
      required: null,
      notApplicableBasis: null,
    };
    const agent = AGENTS[goal],
      agentLimit = object(limits[agent]);
    const matching = jobs.filter(
      (j) =>
        j.job_type === agent &&
        (entity.kind === 'PRODUCT'
          ? String(j.product_id) === entity.id
          : entity.kind === 'MMV'
            ? j.product_id === null && j.mmv_id === entity.id
            : false),
    );
    targets.push({
      entity,
      obligationOwner,
      goal,
      factsRevision,
      // Missing semantic mapping is explicit and must not turn unrelated fact edits into new paid work.
      evidenceRevision: 'UNMAPPED',
      identity,
      coverage,
      evidence: [],
      // Snapshots existing in a brand do not establish an authorized/applicable source for this goal.
      sourceAvailable: null,
      attempts: matching.map((j) => {
        const linked = reservations.filter((r) => r.job_id === j.id);
        const status = text(j.status);
        if (!['QUEUED', 'RUNNING', 'COMPLETED', 'FAILED'].includes(status))
          throw new Error('PLANNER_V2_UNSUPPORTED_JOB_STATUS');
        return {
          id: text(j.id),
          evidenceRevision: `V1:${j.evidence_revision ?? 'UNMAPPED'}`,
          status: status as PlannerTarget['attempts'][number]['status'],
          outcome: 'UNKNOWN',
          paidSendRecorded: linked.some(
            (r) => r.status === 'COMPLETED' && Number(r.actual_cost_usd) > 0,
          ),
          unknownReservation: linked.some((r) => r.status === 'UNKNOWN'),
          retryAt: null,
          leaseValidUntil: null,
        };
      }),
      policy: {
        version: count(policy.version),
        enabled: !policy.paused && agents[agent] === true,
        maximumAttempts: count(agentLimit.maxAttempts),
        schedule: 'UNKNOWN',
        nextWindowAt: null,
      },
      budget: 'UNKNOWN',
      budgetRetryAt: null,
      capabilities: PLANNER_V2_M1_CAPABILITIES,
      review: null,
    });
  }
  const brandKey = (value: unknown) =>
    text(value).trim().toUpperCase() === 'VW' ? 'VOLKSWAGEN' : text(value).trim().toUpperCase();
  const ref = (kind: PlannerEntityRef['kind'], id: unknown, brand: unknown): PlannerEntityRef => ({
    kind,
    id: text(id),
    brand: brandKey(brand),
    market: 'BR',
  });
  for (const brand of brands)
    add(
      ref('BRAND', brand, brand),
      'DISCOVER_MODELS',
      { mm: false, mmv: false, canonicalMy: false, product: false },
      models.filter((m) => brandKey(m.brand) === brand),
      [],
      'UNKNOWN',
    );
  for (const model of models) {
    add(
      ref('MM', model.id, model.brand),
      'PRICE_RESEARCH',
      { mm: true, mmv: false, canonicalMy: false, product: false },
      model,
      [],
      'UNKNOWN',
    );
    const related = mmvs.filter((m) => m.model_id === model.id);
    add(
      ref('MM', model.id, model.brand),
      'DISCOVER_MMVS',
      { mm: true, mmv: false, canonicalMy: false, product: false },
      [model, related],
      [],
      related.length ? 'PARTIAL' : 'MISSING',
    );
    add(
      ref('MM', model.id, model.brand),
      'SPEC_RESEARCH',
      { mm: true, mmv: false, canonicalMy: false, product: false },
      model,
      [],
      'UNKNOWN',
    );
  }
  for (const m of mmvs) {
    const ys = years.filter((y) => y.mmv_id === m.id),
      fs = fipe.filter((f) => f.mmv_id === m.id);
    const identity = {
      mm: m.model_id !== null && models.some((x) => x.id === m.model_id),
      mmv: true,
      canonicalMy: false,
      product: false,
    };
    for (const goal of ['FIPE', 'MY', 'PRICE_RESEARCH', 'SPEC_RESEARCH'] as const) {
      const proofs =
        goal === 'FIPE'
          ? fs.map((f) => `catalog_mmv_fipe_mappings:${text(f.id)}`)
          : goal === 'MY'
            ? ys.map((y) => `catalog_mmv_model_years:${text(y.id)}`)
            : [];
      add(
        ref('MMV', m.id, m.brand),
        goal,
        identity,
        [m, goal === 'FIPE' ? fs : goal === 'MY' ? ys : []],
        proofs,
      );
    }
    for (const y of ys) {
      const linked = products.filter((p) => p.mmv_id === m.id && p.model_year === y.model_year);
      const pp = prices.filter((p) => linked.some((l) => l.id === p.product_id)),
        current = pp.filter((p) => p.is_current === true);
      const spec = specs.find((s) =>
        linked.some((p) => p.id === s.product_id && p.model_year === s.model_year),
      );
      for (const goal of ['PRICE', 'SPEC'] as const) {
        const proofs =
          goal === 'PRICE' && linked.length === 1
            ? current.map((p) => `published_current_price:${text(p.id)}`)
            : [];
        add(
          ref('MMV_MY', `${text(m.id)}:${text(y.model_year)}`, m.brand),
          goal,
          { ...identity, canonicalMy: true, product: linked.length === 1 },
          [m, y, linked, goal === 'PRICE' ? pp : (spec ?? null)],
          proofs,
          linked.length > 1
            ? 'CONFLICTING'
            : goal === 'SPEC'
              ? spec && count(spec.confirmed) > 0
                ? 'PARTIAL'
                : 'MISSING'
              : proofs.length
                ? 'VERIFIED'
                : pp.length
                  ? 'STALE'
                  : 'MISSING',
          goal === 'SPEC' && spec ? count(spec.confirmed) : 0,
        );
      }
    }
  }
  for (const p of products) {
    const m = mmvs.find((m) => m.id === p.mmv_id && brandKey(m.brand) === brandKey(p.brand)),
      model =
        models.find((x) => m && x.id === m.model_id && brandKey(x.brand) === brandKey(p.brand)) ??
        models.find(
          (x) =>
            brandKey(x.brand) === brandKey(p.brand) &&
            text(x.model).toUpperCase() === text(p.model).toUpperCase(),
        );
    const y = m ? years.filter((y) => y.mmv_id === p.mmv_id && y.model_year === p.model_year) : [],
      fs = m ? fipe.filter((f) => f.mmv_id === p.mmv_id) : [];
    const pp = prices.filter((x) => x.product_id === p.id),
      current = pp.filter((x) => x.is_current === true);
    const spec = specs.find((x) => x.product_id === p.id && x.model_year === p.model_year);
    const identity = { mm: !!model, mmv: !!m, canonicalMy: y.length > 0, product: true };
    const entity = ref('PRODUCT', p.id, p.brand);
    for (const goal of [
      'MM',
      'MMV',
      'FIPE',
      'MY',
      'PRICE',
      'SPEC',
      'PRICE_RESEARCH',
      'SPEC_RESEARCH',
    ] as const) {
      const proofs =
        goal === 'MM' && model
          ? [`catalog_models:${text(model.id)}`]
          : goal === 'MMV' && m
            ? [`catalog_mmvs:${text(m.id)}`]
            : goal === 'FIPE'
              ? fs.map((f) => `catalog_mmv_fipe_mappings:${text(f.id)}`)
              : goal === 'MY'
                ? y.map((x) => `catalog_mmv_model_years:${text(x.id)}`)
                : goal === 'PRICE'
                  ? current.map((x) => `published_current_price:${text(x.id)}`)
                  : [];
      const state: PlannerCoverage['state'] =
        goal === 'SPEC'
          ? spec && count(spec.confirmed) > 0
            ? 'PARTIAL'
            : 'MISSING'
          : goal === 'PRICE' && !current.length && pp.length
            ? 'STALE'
            : proofs.length
              ? 'VERIFIED'
              : 'MISSING';
      add(
        entity,
        goal,
        identity,
        [
          p,
          goal,
          model?.id ?? null,
          m?.id ?? null,
          y,
          goal === 'FIPE' ? fs : goal === 'PRICE' ? pp : goal === 'SPEC' ? (spec ?? null) : null,
        ],
        proofs,
        state,
        goal === 'SPEC' && spec ? count(spec.confirmed) : 0,
        m && ['FIPE', 'PRICE_RESEARCH', 'SPEC_RESEARCH'].includes(goal)
          ? ref('MMV', m.id, m.brand)
          : m && y.length && ['PRICE', 'SPEC'].includes(goal)
            ? ref('MMV_MY', `${text(m.id)}:${text(p.model_year)}`, m.brand)
            : undefined,
      );
    }
  }
  for (const c of opportunities)
    add(
      ref('SOURCE_OPPORTUNITY', c.id, c.brand),
      'RESOLVE_IDENTITY',
      { mm: false, mmv: false, canonicalMy: false, product: false },
      c,
      [],
      'UNKNOWN',
    );
  for (const o of rows(raw.v1Products)) {
    const p = products.find((p) => p.id === o.product_id);
    if (!p) continue;
    for (const [goal, state] of Object.entries(object(o.stages))) {
      const s = object(state);
      v1.push({
        entityKey: plannerEntityKey(ref('PRODUCT', p.id, p.brand)),
        goal,
        state: text(s.state),
        reason: text(s.reason),
        checkedAt: o.checked_at === null ? null : text(o.checked_at),
        source: `qa_autonomy_gap_owners@policy:${text(o.policy_version)}`,
      });
    }
  }
  for (const c of rows(raw.v1Models)) {
    const m = models.find((m) => m.id === c.id);
    if (m)
      v1.push({
        entityKey: plannerEntityKey(ref('MM', m.id, m.brand)),
        goal: 'DISCOVER_MMVS',
        state: text(c.status),
        reason: 'EXISTING_MODEL_CHECK',
        checkedAt: null,
        source: 'qa_canonical_model_checks',
      });
  }
  for (const c of rows(raw.v1Mmvs)) {
    const m = mmvs.find((m) => m.id === c.id);
    if (m)
      for (const goal of ['FIPE', 'MY'])
        v1.push({
          entityKey: plannerEntityKey(ref('MMV', m.id, m.brand)),
          goal,
          state: 'CHECKPOINT_ONLY',
          reason: 'NO_PER_GOAL_OUTCOME_IN_CHECKPOINT',
          checkedAt: null,
          source: 'qa_legacy_mmv_dependency_checks',
        });
  }
  return {
    version: 'PLANNER_V2_SNAPSHOT_V1',
    environment: 'QA',
    projectId: PLANNER_V2_QA_PROJECT,
    capturedAt,
    policyVersion: count(policy.version),
    policyHash: text(policy.hash),
    targets,
    v1,
    limitations: [
      'M1 obligations are computed in memory only; no ledger/outbox exists.',
      'Stored V1 observations are not a re-execution of mutating planning functions.',
      'Source authorization/applicability and effective scheduling require pure read contracts; existence of a snapshot is not proof.',
      'Current live review validation is not invoked; no cached review is promoted to actionable.',
      'Spec required-field denominator is not defined; confirmed/partial never implies complete.',
      'Evidence semantic scope and legacy retry/lease outcomes require versioned adapters; UNMAPPED revisions never authorize replay.',
      'At most five latest jobs per exact stored scope are observed; older financial exposure needs the authoritative preflight, never inferred available.',
      'MMV_MY roll-up uses exact existing links only; multiple products for one scope are conflicting, never merged.',
    ],
  };
}

export function createPlannerV2ShadowReader(transport: {
  readonly projectId: string;
  readonly select: (statement: typeof PLANNER_V2_SHADOW_SELECT) => Promise<unknown>;
}): PlannerV2ReadPort {
  assertLegacyServerRuntime();
  if (transport.projectId !== PLANNER_V2_QA_PROJECT) throw new Error('PLANNER_V2_QA_ONLY');
  return {
    async readSnapshot() {
      return normalizePlannerV2Snapshot(await transport.select(PLANNER_V2_SHADOW_SELECT));
    },
  };
}
