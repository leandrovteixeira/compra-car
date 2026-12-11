-- QA only. Use the existing versioned policy, Agent Jobs, permits and claim loop.
create function public.qa_s28_price_batch_entry_valid(item jsonb)
returns boolean language plpgsql stable set search_path='' as $$
declare target jsonb:=item->'target'; receipt jsonb; wire text:=item->>'wire';
begin
  if target->>'modelYear' is distinct from '2027' or target->>'model' is distinct from 'Niro'
    or not coalesce((target->>'productId',target->>'mmvId',target->>'version') in
      (('1234','14964f81-910d-4aa6-95af-1e6db5d059f7','EX'),
       ('1233','9670764e-ea37-46e0-a24d-9d20da73d9f9','SX PRESTIGE')),false)
    or not coalesce(length(wire) between 1 and 20000,false)
    or encode(sha256(convert_to(wire,'UTF8')),'hex') is distinct from item->>'hash'
    or not coalesce(item->>'countHash' ~ '^[a-f0-9]{64}$',false)
    or not coalesce(item->>'evidenceVersion' ~ '^[a-f0-9]{32}$',false)
  then return false; end if;
  receipt:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','KIA',target,null);
  return coalesce(receipt->>'eligibility'='true' and receipt->>'reason'='PRICE_COMPACT_PERMIT_REQUIRED'
    and receipt->>'evidenceVersion'=item->>'evidenceVersion',false);
end $$;

create function public.qa_s28_authorize_price_batch(
  p_expected bigint,p_actor uuid,p_approval uuid,p_entries jsonb,p_reason text
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; version_open bigint; capacity numeric;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_entries) is distinct from 'array'
  then raise exception 'PRICE_BATCH_INVALID'; end if;
  if jsonb_array_length(p_entries)<>2 or
    (select count(distinct e#>>'{target,productId}') from jsonb_array_elements(p_entries) e)<>2
    or exists(select from jsonb_array_elements(p_entries) e where not public.qa_s28_price_batch_entry_valid(e))
  then raise exception 'PRICE_BATCH_STALE_SCOPE'; end if;
  if p.mode<>'DISABLED' or not p.paused or p.global_slots<>1 or p.brand_slots<>1
    or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5
    or public.qa_s28_fipe_batch_open(p)
    or not public.qa_s28_agent_enabled(p.profiles,'PRICE_INTELLIGENCE')
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or not exists(select from public.qa_financial_baseline where singleton)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.agent_spend_reservations where budget_key like 'qa:%' and status='PENDING')
    or exists(select from public.qa_execution_policy_revisions where profiles#>>'{priceBatch,approval}'=p_approval::text)
  then raise exception 'PRICE_BATCH_NOT_ISOLATED'; end if;
  select least(p.day_usd-u.day_used,p.month_usd-u.month_used,p.agent_day_usd-u.agent_used,
    coalesce(public.qa_s28_key_available('qa:BR:KIA:PRICE_INTELLIGENCE'),0))
    into capacity from public.qa_s28_window_usage('PRICE_INTELLIGENCE') u;
  if capacity<.022640 then raise exception 'COST_BUDGET_EXHAUSTED'; end if;

  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('SUPERVISED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object(
      'priceCompact',jsonb_build_object('model','gpt-5.6-luna','inputTokens',20000,'outputTokens',1100,
        'inputUsdPerMillion',1,'outputUsdPerMillion',2.4,'marginBasisPoints',2000,'maximumUsd',.022640),
      'priceBatch',jsonb_build_object('status','OPEN','approval',p_approval,'actorId',p_actor,
        'entries',p_entries,'expiresAt',clock_timestamp()+interval '15 minutes',
        'previousPriceCompact',p.profiles->'priceCompact',
        'previousPilotBrand',(select pilot_brand from public.qa_budget_policy where singleton))),
    p_actor,btrim(p_reason)) returning version into version_open;
  update public.qa_budget_policy set enabled=true,pilot_brand='KIA' where singleton;
  return version_open;
end $$;

create function public.qa_s28_price_batch_job_allowed(
  p public.qa_execution_policy_revisions,j public.agent_jobs,require_permit boolean default true
)
returns boolean language sql stable set search_path='' as $$
  select coalesce(p.mode='SUPERVISED' and not p.paused
    and p.profiles#>>'{priceBatch,status}'='OPEN'
    and (p.profiles#>>'{priceBatch,expiresAt}')::timestamptz>statement_timestamp()
    and public.qa_s28_agent_enabled(p.profiles,'PRICE_INTELLIGENCE')
    and exists(select from public.qa_budget_policy where singleton and enabled and pilot_brand='KIA')
    and j.job_type='PRICE_INTELLIGENCE' and j.market='BR' and j.brand='KIA'
    and j.input->>'provider'='compact-match' and j.input->>'supervisedPrice'='true'
    and j.input->>'priceBatchApproval'=p.profiles#>>'{priceBatch,approval}'
    and j.input#>>'{frozenPrice,policyRevision}'=p.version::text
    and j.created_by::text=p.profiles#>>'{priceBatch,actorId}'
    and (not require_permit or exists(
      select from public.qa_supervised_price_permits q where q.job_id=j.id and q.policy_version=p.version))
    and exists(select from jsonb_array_elements(p.profiles#>'{priceBatch,entries}') item
      where item->>'hash'=j.input->>'expectedRequestHash'
        and item->>'wire'=j.input#>>'{frozenPrice,wire}'
        and item->>'countHash'=j.input->>'priceCountHash'
        and item#>>'{target,productId}'=j.input#>>'{frozenPrice,productId}'
        and item#>>'{target,mmvId}'=j.input#>>'{frozenPrice,mmvId}'
        and item#>>'{target,modelYear}'=j.input#>>'{frozenPrice,modelYear}'
        and item#>>'{target,model}'=j.input#>>'{frozenPrice,model}'
        and item#>>'{target,version}'=j.input#>>'{frozenPrice,version}'
        and item->>'evidenceVersion'=j.input#>>'{frozenPrice,evidenceVersion}'
        and public.qa_s28_price_batch_entry_valid(item)),false);
$$;

create function public.qa_s28_advance_price_batch(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare
  item jsonb; target jsonb; previous public.agent_jobs; job_id uuid;
  batch jsonb:=p.profiles->'priceBatch'; actor uuid:=(batch->>'actorId')::uuid;
  outcomes jsonb:='[]'; closure text; outcome text; profiles_closed jsonb;
begin
  if p.mode<>'SUPERVISED' or p.paused or not public.qa_s28_agent_enabled(p.profiles,'PRICE_INTELLIGENCE')
    or not exists(select from public.qa_budget_policy where singleton and enabled and pilot_brand='KIA')
  then closure:='POLICY_STOPPED';
  elsif (batch->>'expiresAt')::timestamptz<=statement_timestamp() then closure:='EXPIRED'; end if;

  if closure is null and (
    exists(select from public.agent_jobs where status='RUNNING')
    or exists(select from public.agent_spend_reservations r join public.agent_jobs j on j.id=r.job_id
      where r.status='PENDING' and j.input->>'priceBatchApproval'=batch->>'approval')
  ) then return; end if;
  if closure is null and exists(
    select from public.agent_jobs j where j.input->>'priceBatchApproval'=batch->>'approval'
      and j.status not in ('RUNNING','QUEUED','COMPLETED')
      and exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')
  ) then closure:='SEND_OUTCOME_UNCERTAIN'; end if;

  for item in select value from jsonb_array_elements(batch->'entries') loop
    target:=item->'target';
    select * into previous from public.agent_jobs j
      where j.input->>'priceBatchApproval'=batch->>'approval'
        and j.input#>>'{frozenPrice,productId}'=target->>'productId';
    if previous.id is not null then
      if previous.status='QUEUED' then
        if closure is null and public.qa_s28_price_batch_job_allowed(p,previous) then return; end if;
        update public.agent_jobs set status='FAILED',completed_at=now(),updated_at=now(),
          error=jsonb_build_object('code',coalesce(closure,'PRICE_BATCH_STALE_SCOPE')) where id=previous.id;
        previous.status:='FAILED';
      end if;
      outcome:=previous.status;
    elsif closure is not null then outcome:=closure;
    elsif exists(select from public.agent_jobs j where j.job_type='PRICE_INTELLIGENCE'
      and j.input->>'expectedRequestHash'=item->>'hash') then outcome:='DUPLICATE_REQUEST';
    elsif not public.qa_s28_price_batch_entry_valid(item) then outcome:='STALE_EVIDENCE';
    elsif exists(select from public.agent_jobs where status='QUEUED') then
      closure:='QUEUE_NOT_ISOLATED'; outcome:=closure;
    else
      insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
      values ('PRICE_INTELLIGENCE','QUEUED','BR','KIA',jsonb_build_object(
        'provider','compact-match','supervisedPrice',true,'persistFindings',true,
        'priceBatchApproval',batch->>'approval','expectedRequestHash',item->>'hash',
        'priceCountHash',item->>'countHash',
        'frozenPrice',jsonb_build_object('wire',item->>'wire','productId',target->>'productId',
          'mmvId',target->>'mmvId','modelYear',(target->>'modelYear')::int,'policyRevision',p.version,
          'model',target->>'model','version',target->>'version','evidenceVersion',item->>'evidenceVersion')),
        actor) returning id into job_id;
      insert into public.qa_supervised_price_permits(job_id,policy_version,actor_id)
        values(job_id,p.version,actor);
      return;
    end if;
    outcomes:=outcomes||jsonb_build_array(jsonb_build_object('productId',target->>'productId',
      'jobId',previous.id,'runId',previous.run_id,'outcome',outcome));
  end loop;
  profiles_closed:=jsonb_set(p.profiles,'{priceBatch}',batch||jsonb_build_object(
    'status','CLOSED','reason',coalesce(closure,'TERMINAL'),'outcomes',outcomes,'closedAt',clock_timestamp()));
  if batch->'previousPriceCompact'='null'::jsonb then profiles_closed:=profiles_closed-'priceCompact';
  else profiles_closed:=jsonb_set(profiles_closed,'{priceCompact}',batch->'previousPriceCompact'); end if;
  update public.qa_budget_policy set enabled=false,pilot_brand=batch->>'previousPilotBrand' where singleton;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    profiles_closed,actor,'Price compacto: fechamento automático do escopo autorizado');
end $$;

revoke all on function public.qa_s28_authorize_price_batch(bigint,uuid,uuid,jsonb,text),
  public.qa_s28_price_batch_entry_valid(jsonb),
  public.qa_s28_price_batch_job_allowed(public.qa_execution_policy_revisions,public.agent_jobs,boolean),
  public.qa_s28_advance_price_batch(public.qa_execution_policy_revisions)
  from public,anon,authenticated,service_role;
grant execute on function public.qa_s28_authorize_price_batch(bigint,uuid,uuid,jsonb,text) to service_role;

CREATE OR REPLACE FUNCTION public.qa_s28_guard_agent_job()
returns trigger language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions;
begin
  if new.status not in ('QUEUED','RUNNING') then return new; end if;
  if tg_op='UPDATE' then
    if new.status=old.status and new.job_type=old.job_type then return new; end if;
  end if;
  perform 1 from public.qa_budget_policy where singleton for update nowait;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  -- The permit FK is populated immediately after this first insertion by the claim loop.
  if tg_op='INSERT' and new.status='QUEUED'
    and public.qa_s28_price_batch_job_allowed(p,new,false)
    and not exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')
      or input->>'expectedRequestHash'=new.input->>'expectedRequestHash')
  then return new; end if;
  if not public.qa_s28_job_start_allowed(p,new) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
  return new;
end $$;

CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select public.qa_s28_agent_enabled(p.profiles,j.job_type)
    and case
    when p.profiles#>>'{priceBatch,status}'='OPEN' then public.qa_s28_price_batch_job_allowed(p,j)
    when j.input ? 'priceBatchApproval' then false
    when public.qa_s28_fipe_batch_open(p) then coalesce(public.qa_s28_fipe_batch_ready(p)
      and j.job_type='FIPE_DISCOVERY'
      and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'
      and j.input->>'allowMyFallback'='false'
      and public.qa_s28_fipe_batch_contains(p,j.input->>'mmvId',j.input#>>'{s28Planner,evidenceVersion}')
      and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(j.input#>>'{s28Planner,evidenceVersion}'))
      and not exists(select from public.agent_jobs other
        where other.id is distinct from j.id and other.status in ('QUEUED','RUNNING')),false)
    when j.input#>>'{s28Planner,batchApproval}' is not null then false
    when public.qa_s28_fipe_pilot_current(p) then coalesce(
      j.job_type='FIPE_DISCOVERY' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,policyRevision}'=p.version::text
      and j.input->>'mmvId'=p.profiles#>>'{fipePilot,mmvId}'
      and j.input#>>'{s28Planner,evidenceVersion}'=p.profiles#>>'{fipePilot,evidenceVersion}'
      and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(p.profiles#>>'{fipePilot,evidenceVersion}'))
      and j.input->>'allowMyFallback'='false',false)
    when j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.job_type='FIPE_DISCOVERY'
      then coalesce(not p.paused and p.mode='SUPERVISED'
        and j.input#>>'{s28Planner,policyRevision}'=p.version::text,false)
    else true end
$function$
;

CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare job_id uuid; p public.qa_execution_policy_revisions;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' and not exists(select from public.agent_jobs where status='QUEUED')
  then return; end if;
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.profiles#>>'{priceBatch,status}'='OPEN' then
    perform public.qa_s28_advance_price_batch(p);
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  end if;
  if public.qa_s28_fipe_batch_open(p) then
    if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status='RUNNING')
    then return; end if;
    perform public.qa_s28_advance_fipe_batch(p);
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if not public.qa_s28_fipe_batch_ready(p) then return; end if;
  end if;
  select j.id into job_id from public.agent_jobs j
  where j.status='QUEUED' and public.qa_s28_job_start_allowed(p,j)
  order by j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28_gate_openai_send(p_agent text, p_job uuid, p_scope text, p_hash text, p_count boolean DEFAULT false)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; decision text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
  decision:=case
    when p.version is null then 'POLICY_UNAVAILABLE'
    when p.paused or p.mode='DISABLED' then 'OFF'
    when p.mode='SHADOW' then 'SHADOW'
    when not public.qa_s28_agent_enabled(p.profiles,p_agent) then 'AGENT_DISABLED'
    when p.mode<>'SUPERVISED' then 'DISPATCHER_UNAVAILABLE'
    when p.profiles#>>'{priceBatch,status}'='OPEN' and not exists(
      select from public.agent_jobs j where j.id=p_job and j.status='RUNNING'
        and j.job_type=p_agent and public.qa_s28_price_batch_job_allowed(p,j)
    ) then 'AUTHORIZATION_REQUIRED'
    when p_count and p.profiles#>>'{priceBatch,status}'='OPEN' and not exists(
      select from public.agent_jobs j where j.id=p_job and j.input->>'priceCountHash'=p_hash
    ) then 'AUTHORIZATION_REQUIRED'
    when p_count and p.profiles#>>'{priceBatch,status}'='OPEN' and exists(
      select from public.qa_openai_send_decisions where job_id=p_job and result='COUNT_ALLOWED'
    ) then 'ALREADY_ATTEMPTED'
    when not p_count and p.profiles#>>'{priceBatch,status}'='OPEN' and not exists(
      select from public.qa_openai_send_decisions where job_id=p_job and result='COUNT_ALLOWED'
        and policy_version=p.version
    ) then 'AUTHORIZATION_REQUIRED'
    when p_count then case when exists (
      select 1 from public.qa_supervised_price_permits permit
      join public.agent_jobs j on j.id=permit.job_id and j.status='RUNNING'
      where permit.job_id=p_job and permit.policy_version=p.version
        and j.job_type='PRICE_INTELLIGENCE' and p_agent=j.job_type
    ) then 'COUNT_ALLOWED' else 'AUTHORIZATION_REQUIRED' end
    when not exists (
      select 1 from public.qa_execution_authorizations a
      join public.qa_supervised_price_permits permit on permit.job_id=a.job_id and permit.policy_version=p.version
      join public.agent_jobs j on j.id=a.job_id and j.status='RUNNING'
      join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
        and r.status='PENDING' and r.budget_key like 'qa:%'
      where a.job_id=p_job and a.policy_version=p.version and a.request_hash=p_hash
        and j.job_type=p_agent and a.maximum_usd<=r.amount_usd
    ) then 'AUTHORIZATION_REQUIRED'
    when exists(select 1 from public.qa_openai_send_decisions where job_id=p_job and result='ALLOWED')
      then 'ALREADY_ATTEMPTED'
    else 'ALLOWED'
  end;
  insert into public.qa_openai_send_decisions(agent,job_id,policy_version,scope,result)
  values(left(coalesce(p_agent,'UNKNOWN'),80),p_job,p.version,left(coalesce(p_scope,''),240),decision);
  return case when decision='COUNT_ALLOWED' then 'ALLOWED' else decision end;
end $function$
;
