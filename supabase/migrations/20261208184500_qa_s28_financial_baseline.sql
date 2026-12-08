-- QA only. Creating the contract does not create a financial cutoff.
create table public.qa_financial_baseline (
  singleton boolean primary key default true check(singleton),
  cut_key uuid not null unique,
  cutoff_at timestamptz not null,
  actor_id uuid not null references public.profiles(id),
  policy_version bigint not null references public.qa_execution_policy_revisions(version),
  reason text not null check(length(btrim(reason)) between 8 and 500),
  preflight jsonb not null,
  legacy_reservations jsonb not null
);
create table public.qa_supervised_price_permits (
  job_id uuid primary key references public.agent_jobs(id),
  policy_version bigint not null references public.qa_execution_policy_revisions(version),
  actor_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.qa_financial_baseline enable row level security;
alter table public.qa_supervised_price_permits enable row level security;
revoke all on public.qa_financial_baseline,public.qa_supervised_price_permits from public,anon,authenticated,service_role;
grant select on public.qa_financial_baseline,public.qa_supervised_price_permits to service_role;

create function public.qa_s28_baseline_preflight()
returns jsonb language sql stable security invoker set search_path='' as $$
  select jsonb_build_object(
    'openJobs',(select count(*) from public.agent_jobs where status in ('QUEUED','RUNNING')),
    'pendingReservations',(select count(*) from public.agent_spend_reservations
      where budget_key like 'qa:%' and status='PENDING'),
    'unknownCount',count(*) filter(where status='UNKNOWN'),
    'unknownUsd',coalesce(sum(amount_usd) filter(where status='UNKNOWN'),0),
    'ledgerFingerprint',md5(coalesce(jsonb_agg(to_jsonb(r) order by id)::text,'[]')))
  from public.agent_spend_reservations r where r.budget_key like 'qa:%';
$$;

create function public.qa_s28_record_baseline(p_key uuid,p_version bigint,p_fingerprint text,
  p_actor uuid,p_reason text,p_workers_quiesced boolean)
returns timestamptz language plpgsql security definer set search_path='' as $$
declare b public.qa_financial_baseline; p public.qa_execution_policy_revisions; state jsonb;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into b from public.qa_financial_baseline where singleton;
  if found then
    if b.cut_key=p_key and b.policy_version=p_version and b.actor_id=p_actor
      and b.reason=p_reason and b.preflight->>'ledgerFingerprint'=p_fingerprint
    then return b.cutoff_at; end if;
    raise exception 'COST_BASELINE_ALREADY_RECORDED';
  end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_version or not p.paused or p.mode not in ('DISABLED','SHADOW')
    or p_workers_quiesced is distinct from true then raise exception 'COST_BASELINE_NOT_READY'; end if;
  lock table public.agent_jobs,public.agent_spend_budgets,public.agent_spend_reservations
    in share row exclusive mode nowait;
  state:=public.qa_s28_baseline_preflight();
  if state->>'openJobs'<>'0' or state->>'pendingReservations'<>'0'
    or state->>'ledgerFingerprint' is distinct from p_fingerprint
  then raise exception 'COST_BASELINE_NOT_READY'; end if;
  insert into public.qa_financial_baseline(cut_key,cutoff_at,actor_id,policy_version,reason,preflight,legacy_reservations)
  select p_key,clock_timestamp(),p_actor,p_version,p_reason,state,
    coalesce(jsonb_agg(to_jsonb(r) order by id),'[]')
    from public.agent_spend_reservations r where r.budget_key like 'qa:%'
  returning * into b;
  return b.cutoff_at;
end $$;
revoke all on function public.qa_s28_baseline_preflight(),
  public.qa_s28_record_baseline(uuid,bigint,text,uuid,text,boolean) from public,anon,authenticated;
grant execute on function public.qa_s28_baseline_preflight(),
  public.qa_s28_record_baseline(uuid,bigint,text,uuid,text,boolean) to service_role;

create function public.qa_s28_permit_price(p_job uuid,p_expected bigint,p_actor uuid,p_reason text)
returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; j public.agent_jobs; v bigint;
  b public.qa_financial_baseline; profile jsonb; held numeric;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  select * into strict b from public.qa_financial_baseline where singleton;
  select * into strict j from public.agent_jobs where id=p_job for update;
  if p.version is distinct from p_expected or p.mode<>'SHADOW' or not p.paused
    or j.status<>'QUEUED' or j.market<>'BR' or j.job_type<>'PRICE_INTELLIGENCE'
    or j.input->>'provider' is distinct from 'compact-match'
    or j.input->>'supervisedPrice' is distinct from 'true'
    or coalesce(j.input->>'expectedRequestHash','') !~ '^[a-f0-9]{64}$'
    or not exists(select 1 from public.qa_budget_policy where enabled
      and upper(btrim(pilot_brand))=upper(btrim(j.brand)))
    or exists(select 1 from public.qa_supervised_price_permits where job_id=p_job)
  then raise exception 'COST_SUPERVISION_NOT_READY'; end if;
  profile:=p.profiles->'priceCompact';
  if not coalesce(profile->>'model'='gpt-5.6-luna'
    and (profile->>'inputTokens')::integer=20000 and (profile->>'outputTokens')::integer=1100
    and (profile->>'marginBasisPoints')::integer=2000
    and (profile->>'inputUsdPerMillion')::numeric>=1
    and (profile->>'outputUsdPerMillion')::numeric>=2.4
    and (profile->>'maximumUsd')::numeric between .02264 and .03,false)
  then raise exception 'COST_EXECUTION_POLICY_INVALID'; end if;
  select coalesce(sum(r.amount_usd),0) into held from public.agent_spend_reservations r
    where r.budget_key like 'qa:%' and r.created_at>=b.cutoff_at;
  -- Conservative activation gate. Final day/month/type and slot checks are
  -- repeated by admission against the effective policy and actual envelope.
  if held+(profile->>'maximumUsd')::numeric>least(p.month_usd,p.day_usd,p.agent_day_usd)
    or not exists(select 1 from public.agent_spend_budgets where
      budget_key=concat('qa:BR:',regexp_replace(upper(btrim(j.brand)),'\s+',' ','g'),':PRICE_INTELLIGENCE')
      and cap_usd-reserved_usd>=(profile->>'maximumUsd')::numeric)
  then raise exception 'COST_BUDGET_EXHAUSTED'; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,
    global_slots,brand_slots,profiles,actor_id,reason)
  values('SUPERVISED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles,p_actor,p_reason) returning version into v;
  insert into public.qa_supervised_price_permits(job_id,policy_version,actor_id) values(p_job,v,p_actor);
  return v;
end $$;
revoke all on function public.qa_s28_permit_price(uuid,bigint,uuid,text) from public,anon,authenticated;
grant execute on function public.qa_s28_permit_price(uuid,bigint,uuid,text) to service_role;

create function public.qa_s28_pause_admissions(p_expected bigint,p_actor uuid,p_reason text)
returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; v bigint;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,
    global_slots,brand_slots,profiles,actor_id,reason)
  values('SHADOW',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles,p_actor,p_reason) returning version into v;
  return v;
end $$;
revoke all on function public.qa_s28_pause_admissions(bigint,uuid,text) from public,anon,authenticated;
grant execute on function public.qa_s28_pause_admissions(bigint,uuid,text) to service_role;
