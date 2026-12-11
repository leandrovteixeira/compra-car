-- Read-only projection of existing Agent Jobs and 28A policy/ledger.
-- Use psql -X -qAt -v ON_ERROR_STOP=1; the handoff supplies a bounded JSON array
-- of brand/scopes, without budgets or job history, via BOOTSY_S28_BRAND_SCOPES.
\getenv brand_scopes BOOTSY_S28_BRAND_SCOPES
begin isolation level repeatable read read only;
with
  requested as (
    select upper(btrim(regexp_replace(value->>'brand', '\s+', ' ', 'g'))) as brand,
           value->'scopes' as scopes
    from jsonb_array_elements(:'brand_scopes'::jsonb)
  ),
  policy as (
    select version, mode, paused, month_usd, day_usd, agent_day_usd, global_slots, brand_slots,
           jsonb_strip_nulls(jsonb_build_object('brandPlanner', profiles->'brandPlanner',
             'agentControls', profiles->'agentControls')) as profiles
    from public.qa_execution_policy_revisions order by version desc limit 1
  ),
  qa_reservations as (
    select r.*, greatest(o.confirmed_usd, case when r.status='COMPLETED' and r.actual_cost_usd is not null
      then r.actual_cost_usd else r.amount_usd end) as charge,
      (r.status<>'COMPLETED' or r.actual_cost_usd is null) as unresolved
    from public.agent_spend_reservations r
    left join public.qa_budget_overage_evidence o on o.reservation_id=r.id
    where r.budget_key like 'qa:%'
  ),
  exposure as (
    select * from qa_reservations
    where created_at >= coalesce((select cutoff_at from public.qa_financial_baseline where singleton), '-infinity')
  ),
  active as (
    select upper(btrim(regexp_replace(j.brand, '\s+', ' ', 'g'))) as brand, count(*) as slots
    from qa_reservations r join public.agent_jobs j on j.id=r.job_id
    where r.status='PENDING' group by 1
  ),
  agent_day as (
    select model, sum(charge) as used from exposure
    where unresolved or created_at >= date_trunc('day', now(), 'UTC') group by model
  ),
  brand_budget as (
    select s.brand, jsonb_object_agg(split_part(b.budget_key, ':', 4), jsonb_build_object(
      'capUsd', b.cap_usd, 'reservedUsd', b.reserved_usd,
      'unknownReservationCount', (select count(*) from qa_reservations r
        where r.budget_key=b.budget_key and r.status='UNKNOWN')
    )) as budgets
    from requested s join public.agent_spend_budgets b
      on b.budget_key like 'qa:BR:%' and split_part(b.budget_key, ':', 3)=s.brand
    group by s.brand
  ),
  history as (
    select j.id, s.brand, j.job_type as stage, j.status,
      j.input->'s28Planner'->'target' as target,
      j.input->'s28Planner'->>'idempotencyKey' as "idempotencyKey",
      coalesce((j.input->'s28Planner'->>'attempts')::integer, 1) as attempts,
      j.completed_at as "completedAt"
    from public.agent_jobs j join requested s
      on upper(btrim(regexp_replace(j.brand, '\s+', ' ', 'g')))=s.brand
    where j.market='BR' and j.job_type in
      ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE')
      and (j.status in ('QUEUED','RUNNING') or j.input->'s28Planner'->>'idempotencyKey' is not null)
  )
select jsonb_build_object(
  'capturedAt', now(),
  'policy', (select to_jsonb(p) from policy p),
  'brands', (select coalesce(jsonb_agg(jsonb_build_object('brand', s.brand, 'scopes', s.scopes,
    'budgets', coalesce(b.budgets, '{}'::jsonb)) order by s.brand), '[]'::jsonb)
    from requested s left join brand_budget b using (brand)),
  'jobs', (select coalesce(jsonb_agg(to_jsonb(j) order by j.id), '[]'::jsonb) from history j),
  'usage', jsonb_build_object(
    'monthUsd', (select coalesce(sum(charge),0) from exposure
      where unresolved or created_at >= date_trunc('month', now(), 'UTC')),
    'dayUsd', (select coalesce(sum(charge),0) from exposure
      where unresolved or created_at >= date_trunc('day', now(), 'UTC')),
    'byAgentUsd', (select coalesce(jsonb_object_agg(model,used),'{}'::jsonb) from agent_day),
    'activePaidJobs', (select coalesce(sum(slots),0) from active),
    'activePaidByBrand', (select coalesce(jsonb_object_agg(brand,slots),'{}'::jsonb) from active)
  )
);
commit;
