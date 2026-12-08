-- QA-only opt-in extension of the existing job ledger.
create table public.qa_budget_policy (
  singleton boolean primary key default true check(singleton),
  pilot_brand text,
  enabled boolean not null default false,
  check(not enabled or nullif(btrim(pilot_brand),'') is not null)
);
insert into public.qa_budget_policy default values;
create table public.qa_budget_admission_events (
  id bigint generated always as identity primary key,
  job_id uuid not null references public.agent_jobs(id),
  reservation_id uuid references public.agent_spend_reservations(id),
  reason text not null,
  created_at timestamptz not null default now()
);
alter table public.qa_budget_policy enable row level security;
alter table public.qa_budget_admission_events enable row level security;
revoke all on public.qa_budget_policy,public.qa_budget_admission_events from public,anon,authenticated,service_role;
grant select on public.qa_budget_policy,public.qa_budget_admission_events to service_role;

-- Overage evidence never rewrites the original reservation or its UNKNOWN state.
create table public.qa_budget_overage_evidence (
  reservation_id uuid primary key references public.agent_spend_reservations(id),
  confirmed_usd numeric(12,6) not null check(confirmed_usd>0),
  external_reference text not null unique check(length(btrim(external_reference)) between 8 and 300),
  attested_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.qa_budget_overage_evidence enable row level security;
revoke all on public.qa_budget_overage_evidence from public,anon,authenticated,service_role;
grant select on public.qa_budget_overage_evidence to service_role;

create function public.qa_s28_attest_overage(p_id uuid,p_usd numeric,p_reference text,p_actor uuid)
returns void language plpgsql security definer set search_path='' as $$
declare existing public.qa_budget_overage_evidence;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_ATTESTATION_DENIED'; end if;
  if not exists(select 1 from public.agent_spend_reservations where id=p_id
    and budget_key like 'qa:%' and p_usd>amount_usd)
  then raise exception 'COST_OVERAGE_INVALID'; end if;
  insert into public.qa_budget_overage_evidence(reservation_id,confirmed_usd,external_reference,attested_by)
    values(p_id,p_usd,btrim(p_reference),p_actor) on conflict(reservation_id) do nothing;
  select * into strict existing from public.qa_budget_overage_evidence where reservation_id=p_id;
  if existing.confirmed_usd is distinct from p_usd or existing.external_reference is distinct from btrim(p_reference)
    or existing.attested_by is distinct from p_actor then raise exception 'COST_OVERAGE_CONFLICT'; end if;
end $$;
revoke all on function public.qa_s28_attest_overage(uuid,numeric,text,uuid) from public,anon,authenticated;
grant execute on function public.qa_s28_attest_overage(uuid,numeric,text,uuid) to service_role;

create function public.qa_s28_admit_job(p_job_id uuid,p_budget_key text,p_model text,p_max_amount_usd numeric)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  policy public.qa_budget_policy;
  job public.agent_jobs;
  day_start timestamptz;
  month_start timestamptz;
  day_used numeric; month_used numeric; agent_used numeric;
  active_jobs bigint; active_brand bigint;
  available numeric; reason text; result jsonb; limits jsonb;
begin
  select * into strict policy from public.qa_budget_policy where singleton for update;
  if not policy.enabled then
    return public.qa_agent_spend_admit_job(p_job_id,p_budget_key,p_model,p_max_amount_usd);
  end if;
  select * into strict job from public.agent_jobs where id=p_job_id for update;
  if job.status<>'RUNNING' or p_model is distinct from job.job_type
    or p_max_amount_usd is null or p_max_amount_usd<=0 or p_max_amount_usd>2
  then raise exception 'COST_INVALID_SCOPE'; end if;
  day_start:=date_trunc('day',clock_timestamp(),'UTC');
  month_start:=date_trunc('month',day_start,'UTC');
  -- Closed costs use admission date. Unresolved exposure carries forward.
  -- The provider ledger is a separate accounting view of potentially the same usage.
  with exposure as (
    select r.*,greatest(o.confirmed_usd,case when r.status='COMPLETED' and r.actual_cost_usd is not null
      then r.actual_cost_usd else r.amount_usd end) charge,
      r.status<>'COMPLETED' or r.actual_cost_usd is null unresolved
    from public.agent_spend_reservations r left join public.qa_budget_overage_evidence o on o.reservation_id=r.id
    where r.budget_key like 'qa:%'
      and r.created_at>=coalesce((select cutoff_at from public.qa_financial_baseline where singleton),'-infinity'::timestamptz)
  )
  select coalesce(sum(charge) filter(where unresolved or created_at>=day_start),0),
    coalesce(sum(charge) filter(where unresolved or created_at>=month_start),0),
    coalesce(sum(charge) filter(where model=p_model and (unresolved or created_at>=day_start)),0)
  into day_used,month_used,agent_used from exposure;
  select count(*),count(*) filter(where upper(btrim(j.brand))=upper(btrim(job.brand)))
    into active_jobs,active_brand from public.agent_spend_reservations r
    join public.agent_jobs j on j.id=r.job_id
    where r.budget_key like 'qa:%' and r.status='PENDING';
  select to_jsonb(p) into limits from public.qa_execution_policy_revisions p
    order by version desc limit 1;
  if limits is null or limits->>'mode' is distinct from 'SUPERVISED'
    or limits->>'paused' is distinct from 'false'
  then raise exception 'COST_POLICY_NOT_ACTIVE'; end if;
  available:=least((limits->>'day_usd')::numeric-day_used,
    (limits->>'month_usd')::numeric-month_used,(limits->>'agent_day_usd')::numeric-agent_used);
  reason:=case
    when exists(select 1 from public.agent_spend_reservations where job_id=p_job_id) then 'COST_JOB_ALREADY_ADMITTED'
    when upper(btrim(job.brand))<>upper(btrim(policy.pilot_brand)) then 'COST_PILOT_SCOPE_DENIED'
    when available<p_max_amount_usd then 'COST_BUDGET_EXHAUSTED'
    when active_jobs>=(limits->>'global_slots')::integer
      or active_brand>=(limits->>'brand_slots')::integer then 'COST_CONCURRENCY_LIMIT'
  end;
  if reason is null then
    begin
      result:=public.qa_agent_spend_admit_job(p_job_id,p_budget_key,p_model,p_max_amount_usd);
      if (result->>'reservedUsd')::numeric<p_max_amount_usd then
        raise exception 'COST_BUDGET_EXHAUSTED';
      end if;
    exception when raise_exception then
      if sqlerrm not in ('COST_BUDGET_EXHAUSTED','COST_BUDGET_NOT_CONFIGURED','COST_JOB_ALREADY_ADMITTED') then raise; end if;
      reason:=sqlerrm;
      result:=null;
    end;
  end if;
  insert into public.qa_budget_admission_events(job_id,reservation_id,reason)
    values(p_job_id,(result->>'id')::uuid,coalesce(reason,'ADMITTED'));
  return coalesce(result,jsonb_build_object('blocked',reason));
end $$;
revoke all on function public.qa_s28_admit_job(uuid,text,text,numeric) from public,anon,authenticated;
grant execute on function public.qa_s28_admit_job(uuid,text,text,numeric) to service_role;

-- An explicit job owns its receipt. Only uniquely owned runs can supply legacy receipts.
create or replace view public.qa_agent_job_cost_observability
with (security_invoker=true) as
select j.id job_id,j.job_type agent_type,j.brand,j.market,j.status,
  j.claimed_at,j.completed_at,j.run_id,
  coalesce(u.input_tokens,0)::bigint input_tokens,
  coalesce(u.output_tokens,0)::bigint output_tokens,
  coalesce(u.web_searches,0)::bigint web_searches,
  coalesce(u.estimated_usd,0)::numeric(20,9) estimated_usd,
  r.id reservation_id,r.amount_usd reserved_max_usd,
  r.status reservation_status,r.actual_cost_usd settled_job_usd
from public.agent_jobs j
left join lateral (
  select sum(e.input_tokens) input_tokens,sum(e.output_tokens) output_tokens,
    sum(e.web_search_count) web_searches,sum(e.estimated_cost_usd) estimated_usd
  from public.agent_ai_usage_events e
  where e.job_id=j.id or (
    e.job_id is null and j.run_id is not null
    and j.run_id=coalesce(e.run_id,e.intended_run_id)
    and not exists(select 1 from public.agent_jobs other where other.run_id=j.run_id and other.id<>j.id)
  )
) u on true
left join public.agent_spend_reservations r on r.job_id=j.id;
