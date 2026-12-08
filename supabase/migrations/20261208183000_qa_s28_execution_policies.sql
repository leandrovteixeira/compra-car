-- QA only. A new revision is immutable; the latest reviewed revision is current.
create table public.qa_execution_policy_revisions (
  version bigint generated always as identity primary key,
  mode text not null check(mode in ('DISABLED','SHADOW','SUPERVISED','AUTONOMOUS')),
  paused boolean not null,
  month_usd numeric(12,6) not null check(month_usd>0 and month_usd<=100),
  day_usd numeric(12,6) not null check(day_usd>0 and day_usd<=3),
  agent_day_usd numeric(12,6) not null check(agent_day_usd>0 and agent_day_usd<=1),
  global_slots integer not null check(global_slots between 1 and 3),
  brand_slots integer not null check(brand_slots=1),
  profiles jsonb not null check(jsonb_typeof(profiles)='object'),
  actor_id uuid references public.profiles(id),
  reason text not null check(length(btrim(reason)) between 8 and 500),
  created_at timestamptz not null default now()
);
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,
  global_slots,brand_slots,profiles,reason)
values('DISABLED',true,100,3,1,3,1,'{}','Initial disabled QA policy');
alter table public.qa_execution_policy_revisions enable row level security;
revoke all on public.qa_execution_policy_revisions from public,anon,authenticated,service_role;
grant select on public.qa_execution_policy_revisions to service_role;

create function public.qa_s28_record_policy(p_expected bigint,p_profile jsonb,p_actor uuid,p_reason text)
returns bigint language plpgsql security definer set search_path='' as $$
declare current_version bigint; next_version bigint;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select max(version) into current_version from public.qa_execution_policy_revisions;
  if p_expected is distinct from current_version then raise exception 'COST_POLICY_STALE'; end if;
  -- Review-only until activation and runtime profile consumption are verified.
  if jsonb_typeof(p_profile) is distinct from 'object' then raise exception 'COST_POLICY_PROFILE_INVALID'; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,
    global_slots,brand_slots,profiles,actor_id,reason)
  values('SHADOW',true,100,3,1,3,1,p_profile,p_actor,p_reason) returning version into next_version;
  return next_version;
end $$;
revoke all on function public.qa_s28_record_policy(bigint,jsonb,uuid,text) from public,anon,authenticated;
grant execute on function public.qa_s28_record_policy(bigint,jsonb,uuid,text) to service_role;

create table public.qa_execution_authorizations (
  job_id uuid primary key references public.agent_jobs(id),
  reservation_id uuid not null unique references public.agent_spend_reservations(id),
  policy_version bigint not null references public.qa_execution_policy_revisions(version),
  request_hash text not null check(request_hash ~ '^[a-f0-9]{64}$'),
  maximum_usd numeric(12,6) not null check(maximum_usd>0),
  attempted_at timestamptz not null default now()
);
alter table public.qa_execution_authorizations enable row level security;
revoke all on public.qa_execution_authorizations from public,anon,authenticated,service_role;
grant select on public.qa_execution_authorizations to service_role;

create function public.qa_s28_authorize_request(p_job uuid,p_version bigint,p_hash text,p_usd numeric)
returns void language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; r public.agent_spend_reservations;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') or p.version<>p_version
    then raise exception 'COST_POLICY_NOT_ACTIVE'; end if;
  select * into strict r from public.agent_spend_reservations
    where job_id=p_job and status='PENDING' and budget_key like 'qa:%' for update;
  if p_usd is null or p_usd<=0 or p_usd>least(r.amount_usd,p.agent_day_usd)
    then raise exception 'COST_ENVELOPE_NOT_RESERVED'; end if;
  insert into public.qa_execution_authorizations values(p_job,r.id,p_version,p_hash,p_usd,now())
    on conflict(job_id) do nothing;
  if not found then raise exception 'COST_REQUEST_ALREADY_ATTEMPTED'; end if;
end $$;
revoke all on function public.qa_s28_authorize_request(uuid,bigint,text,numeric) from public,anon,authenticated;
grant execute on function public.qa_s28_authorize_request(uuid,bigint,text,numeric) to service_role;

create function public.qa_s28_admit_compact_request(p_job uuid,p_claimed timestamptz,p_version bigint,
  p_hash text,p_model text,p_input integer,p_output integer,p_usd numeric)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; j public.agent_jobs; profile jsonb; result jsonb;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.paused or p.mode<>'SUPERVISED' or p.version<>p_version
    then raise exception 'COST_POLICY_NOT_ACTIVE'; end if;
  if not exists(select 1 from public.qa_supervised_price_permits
    where job_id=p_job and policy_version=p_version)
    then raise exception 'COST_JOB_NOT_PERMITTED'; end if;
  select * into strict j from public.agent_jobs where id=p_job for update;
  if j.status<>'RUNNING' or p_claimed is null or j.claimed_at is distinct from p_claimed
    or j.market<>'BR' or j.job_type<>'PRICE_INTELLIGENCE'
    or j.input->>'provider' is distinct from 'compact-match'
  then raise exception 'COST_JOB_LEASE_INVALID'; end if;
  if p_hash is distinct from j.input->>'expectedRequestHash'
    then raise exception 'COST_PREVIEW_HASH_MISMATCH'; end if;
  profile:=p.profiles->'priceCompact';
  if profile is null or p_model is distinct from 'gpt-5.6-luna'
    or p_model is distinct from profile->>'model' or p_input is null or p_output is null
    or (profile->>'inputTokens')::integer is null
    or (profile->>'outputTokens')::integer is null
    or (profile->>'maximumUsd')::numeric is null
    or (profile->>'inputUsdPerMillion')::numeric is null
    or (profile->>'inputUsdPerMillion')::numeric<1
    or (profile->>'outputUsdPerMillion')::numeric is null
    or (profile->>'outputUsdPerMillion')::numeric<2.4
    or p_input not between 1 and least(20000,(profile->>'inputTokens')::integer)
    or p_output not between 1 and least(1100,(profile->>'outputTokens')::integer)
    or p_usd is null or p_usd<=0 or not coalesce(p_usd<=least(.03,(profile->>'maximumUsd')::numeric)
      and p_usd=ceil(p_input*(profile->>'inputUsdPerMillion')::numeric+
        p_output*(profile->>'outputUsdPerMillion')::numeric)/1000000,false)
  then raise exception 'COST_REQUEST_OUTSIDE_ENVELOPE'; end if;
  if not exists(select 1 from public.qa_budget_policy where singleton and enabled)
    then raise exception 'COST_POLICY_NOT_ACTIVE'; end if;
  result:=public.qa_s28_admit_job(j.id,concat('qa:BR:',regexp_replace(upper(btrim(j.brand)),'\s+',' ','g'),
    ':PRICE_INTELLIGENCE'),'PRICE_INTELLIGENCE',p_usd);
  if result ? 'blocked' then return result; end if;
  perform public.qa_s28_authorize_request(j.id,p_version,p_hash,p_usd);
  return result;
end $$;
revoke all on function public.qa_s28_admit_compact_request(uuid,timestamptz,bigint,text,text,integer,integer,numeric)
  from public,anon,authenticated;
grant execute on function public.qa_s28_admit_compact_request(uuid,timestamptz,bigint,text,text,integer,integer,numeric)
  to service_role;
