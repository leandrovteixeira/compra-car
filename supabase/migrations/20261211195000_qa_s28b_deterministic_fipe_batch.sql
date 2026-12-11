-- QA only. Extend the existing deterministic FIPE authorization to a bounded batch.
create function public.qa_s28_fipe_batch_open(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $$
  select coalesce(p.profiles#>>'{fipePilot,kind}'='BATCH'
    and p.profiles#>>'{fipePilot,status}'='OPEN'
    and p.profiles#>>'{fipePilot,approval}' is not null
    and exists(select from public.qa_execution_policy_revisions anchor
      where anchor.version=(select min(r.version) from public.qa_execution_policy_revisions r
        where r.profiles#>>'{fipePilot,approval}'=p.profiles#>>'{fipePilot,approval}')
        and anchor.profiles->'fipePilot'=p.profiles->'fipePilot'),false)
$$;

create function public.qa_s28_fipe_batch_ready(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $$
  select coalesce(public.qa_s28_fipe_batch_open(p) and p.mode='DISABLED' and not p.paused
    and p.global_slots=1 and p.brand_slots=1 and public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
    and exists(select from public.qa_budget_policy where singleton and not enabled),false)
$$;

create function public.qa_s28_fipe_batch_contains(p public.qa_execution_policy_revisions,p_mmv text,p_evidence text)
returns boolean language sql stable set search_path='' as $$
  select exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') item
    where item->>'mmvId'=p_mmv and item->>'evidenceVersion'=p_evidence)
$$;

create function public.qa_s28_authorize_fipe_batch(
  p_expected bigint,p_actor uuid,p_approval uuid,p_entries jsonb,p_reason text
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; v bigint; item jsonb; receipt jsonb;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_entries) is distinct from 'array'
  then raise exception 'FIPE_BATCH_INVALID'; end if;
  if jsonb_array_length(p_entries) not between 1 and 11
    or (select count(distinct e->>'mmvId') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries)
  then raise exception 'FIPE_BATCH_INVALID'; end if;
  if p.mode not in ('DISABLED','SHADOW') or not p.paused or p.global_slots<>1 or p.brand_slots<>1
    or public.qa_s28_fipe_batch_open(p)
    or not public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY',false)
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.agent_spend_reservations where budget_key like 'qa:%' and status='PENDING')
    or exists(select from public.qa_supervised_price_permits where policy_version=p.version)
    or exists(select from public.qa_execution_policy_revisions where profiles#>>'{fipePilot,approval}'=p_approval::text)
  then raise exception 'FIPE_BATCH_NOT_ISOLATED'; end if;
  for item in select value from jsonb_array_elements(p_entries) loop
    if not coalesce(item->>'mmvId' ~ '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$',false)
      or not coalesce(item->>'evidenceVersion' ~ '^[a-f0-9]{32}$',false)
    then raise exception 'FIPE_BATCH_INVALID_ENTRY'; end if;
    receipt:=public.qa_s28b_fipe_proposal((item->>'mmvId')::uuid);
    if not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false)
      or receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion'
      or receipt->>'eligibility' is distinct from 'ELIGIBLE'
      or receipt->>'reviewBlocked' is distinct from 'false'
      or nullif(btrim(receipt#>>'{target,model}'),'') is null
      or nullif(btrim(receipt#>>'{target,version}'),'') is null
    then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('fipePilot',jsonb_build_object(
      'kind','BATCH','status','OPEN','approval',p_approval,'actorId',p_actor,'entries',p_entries)),
    p_actor,btrim(p_reason)) returning version into v;
  return v;
end $$;

create or replace function public.qa_s28_fipe_pilot_current(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $$
  select coalesce(p.mode='DISABLED' and not p.paused
    and p.profiles#>>'{fipePilot,kind}' is distinct from 'BATCH'
    and public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    and (p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY')
    and exists(select from public.qa_budget_policy where singleton and not enabled)
    and p.version=(select min(r.version) from public.qa_execution_policy_revisions r
      where r.profiles#>>'{fipePilot,approval}'=p.profiles#>>'{fipePilot,approval}'),false)
$$;

create or replace function public.qa_s28_authorize_fipe_pilot(
  p_expected bigint,p_actor uuid,p_approval uuid,p_mmv uuid,p_evidence text,p_reason text
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; v bigint; receipt jsonb;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_mmv is null or not coalesce(p_evidence ~ '^[a-f0-9]{32}$',false)
    or p_reason is null or length(btrim(p_reason)) not between 8 and 500
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  if p.mode<>'DISABLED' or p.paused or p.global_slots<>1 or p.brand_slots<>1
    or public.qa_s28_fipe_batch_open(p) or public.qa_s28_fipe_pilot_current(p) or not public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY',false)
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.qa_execution_policy_revisions
      where profiles#>>'{fipePilot,approval}'=p_approval::text)
  then raise exception 'FIPE_PILOT_NOT_ISOLATED'; end if;
  receipt:=public.qa_s28b_fipe_proposal(p_mmv);
  if receipt->>'eligibility' is distinct from 'ELIGIBLE' or receipt->>'reviewBlocked' is distinct from 'false'
    or receipt->>'evidenceVersion' is distinct from p_evidence
    or nullif(btrim(receipt#>>'{target,model}'),'') is null
    or nullif(btrim(receipt#>>'{target,version}'),'') is null
  then raise exception 'FIPE_PILOT_STALE_EVIDENCE'; end if;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values (p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('fipePilot',jsonb_build_object(
      'approval',p_approval,'mmvId',p_mmv,'evidenceVersion',p_evidence)),p_actor,btrim(p_reason))
  returning version into v;
  return v;
end $$;

create or replace function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
  select public.qa_s28_agent_enabled(p.profiles,j.job_type)
    and case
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
$$;

create or replace function public.qa_s28_read_agent_control(p_agent text) returns boolean
language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions;
begin
  perform 1 from public.qa_budget_policy where singleton for update nowait;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  return public.qa_s28_controlled_agent(p_agent) is not null
    and public.qa_s28_agent_enabled(p.profiles,p_agent) and not public.qa_s28_fipe_pilot_current(p) and not public.qa_s28_fipe_batch_open(p);
end $$;

create or replace function public.qa_s28b_materialize_work(
  p_expected bigint,p_candidates jsonb,p_actor uuid,p_simulate boolean default true
)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  p public.qa_execution_policy_revisions; settings jsonb; candidate jsonb;
  scope jsonb; job public.agent_jobs; receipt jsonb; metadata jsonb;
  outcomes jsonb:='[]'; result text; mmv uuid; proposal_key text; job_id uuid;
  attempts int; max_attempts int; backoff_ms bigint; stage text; pilot boolean; batch boolean;
begin
  -- Same serialization point as the gate and 28A policy/admission RPCs.
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  settings:=p.profiles->'brandPlanner';
  if p_simulate is null or settings is null or jsonb_typeof(p_candidates) is distinct from 'array'
    or not coalesce((settings->>'maxBatchSize') ~ '^[1-9][0-9]?$',false)
    or (settings->>'maxBatchSize')::int > 20
    or jsonb_array_length(p_candidates) not between 1 and (settings->>'maxBatchSize')::int
  then raise exception 'PLANNER_BATCH_INVALID'; end if;
  batch:=public.qa_s28_fipe_batch_ready(p);
  pilot:=public.qa_s28_fipe_pilot_current(p) or batch;
  if not p_simulate and (p.mode<>'SUPERVISED' or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' is distinct from 'FIPE_DISCOVERY'
      or (case when batch then not public.qa_s28_fipe_batch_contains(p,
        p_candidates#>>'{0,target,mmvId}',p_candidates#>>'{0,evidenceVersion}')
        else p_candidates#>>'{0,target,mmvId}' is distinct from p.profiles#>>'{fipePilot,mmvId}'
          or p_candidates#>>'{0,evidenceVersion}' is distinct from p.profiles#>>'{fipePilot,evidenceVersion}' end)
    then raise exception 'PLANNER_MATERIALIZATION_DISABLED'; end if;
  end if;
  -- Prevent phantoms from legacy enqueue, catalog writes and append-only review decisions.
  -- NOWAIT leaves dispatcher claim locks and operator review transactions in control.
  lock table public.catalog_mmvs,public.catalog_mmv_model_years,
    public.catalog_mmv_fipe_mappings,public.agent_fipe_mapping_candidates,
    public.agent_fipe_model_year_candidates,public.agent_fipe_valuation_history,
    public.agent_findings,public.agent_reviews,public.agent_review_cases,public.agent_decision_events,
    public.agent_runs,public.products,public.agent_spec_source_validities,
    public.vw_current_product_public_prices in share mode nowait;
  lock table public.agent_jobs in share row exclusive mode nowait;

  for candidate in select value from jsonb_array_elements(p_candidates) loop
    stage:=candidate->>'agent';
    if not coalesce(stage in ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY',
      'PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE'),false)
      or candidate->>'market' is distinct from 'BR'
      or candidate->>'state' is distinct from 'READY'
      or nullif(btrim(candidate->>'reason'),'') is null
      or not coalesce(candidate->>'priority' in ('P0','P1','P2','P3'),false)
      or not coalesce(candidate->>'idempotencyKey' ~ '^[a-f0-9]{64}$',false)
      or not coalesce(candidate->>'evidenceVersion' ~ '^[a-f0-9]{32}$',false)
      or candidate->'dependsOnJobIds' is distinct from '[]'
      or candidate->'dependsOnPlanKeys' is distinct from '[]'
    then raise exception 'PLANNER_PROPOSAL_INVALID'; end if;
    if not public.qa_s28_agent_enabled(p.profiles,stage) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    if not coalesce(settings->'enabledStages' ? stage,false) then
      raise exception 'PLANNER_STAGE_DISABLED'; end if;
    if stage<>'FIPE_DISCOVERY' then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',
        (candidate->>'handoffRef')::uuid);
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion')::text);
      job_id:=null;
      if stage='PRICE_INTELLIGENCE' and p.mode='SUPERVISED' and not p.paused
        and scope->>'eligibility'='true' and scope->>'evidenceVersion'=candidate->>'evidenceVersion'
      then
        -- Reuse a permit already issued through 28A, for this exact product and MY.
        select j.id into job_id
        from public.qa_supervised_price_permits pp join public.agent_jobs j on j.id=pp.job_id
        where pp.policy_version=p.version and j.job_type=stage and j.market='BR'
          and upper(btrim(j.brand))=scope->>'brand' and j.status in ('QUEUED','RUNNING')
          and j.input->>'provider'='compact-match' and j.input->>'supervisedPrice'='true'
          and j.input->>'expectedRequestHash' ~ '^[a-f0-9]{64}$'
          and j.input#>'{s28Planner,target}'=scope->'target'
        order by j.id limit 1;
      end if;
      result:=case when scope is null or scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion'
        then 'STALE_EVIDENCE'
        when job_id is not null then 'EXISTING_PRICE_PERMIT_HANDOFF'
        when exists(select 1 from public.agent_jobs j where j.job_type=stage and j.market='BR'
          and upper(btrim(j.brand))=scope->>'brand'
          and j.input#>>'{s28Planner,scopeKey}'=proposal_key and j.status='COMPLETED')
        then 'ALREADY_COMPLETED'
        when exists(select 1 from public.agent_jobs j where j.job_type=stage and j.market='BR'
          and upper(btrim(j.brand))=scope->>'brand' and j.status in ('QUEUED','RUNNING')
          and (j.input#>>'{s28Planner,target,mmvId}' is null
            or j.input#>'{s28Planner,target}'=scope->'target'))
        then 'ALREADY_ACTIVE'
        else scope->>'reason' end;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object(
        'proposalKey',candidate->>'idempotencyKey','jobId',job_id,'outcome',result,'writes',false));
      continue;
    end if;
    if not coalesce(candidate#>>'{target,mmvId}' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',false)
    then raise exception 'PLANNER_PROPOSAL_INVALID'; end if;
    mmv:=(candidate#>>'{target,mmvId}')::uuid;
    scope:=public.qa_s28b_fipe_proposal(mmv);
    -- Derive the uniqueness key independently of the client correlation hash.
    proposal_key:=md5('s28b:BR:FIPE_DISCOVERY:'||mmv::text||':'||(scope->>'evidenceVersion'));
    job_id:=null;
    select * into job from public.agent_jobs
      where job_type='FIPE_DISCOVERY' and input->'s28Planner'->>'scopeKey'=proposal_key;
    if scope is null or candidate->'target' is distinct from scope->'target'
      or candidate->>'brand' is distinct from regexp_replace(upper(btrim(scope->>'brand')),'\s+',' ','g')
      or candidate->>'evidenceVersion' is distinct from scope->>'evidenceVersion'
    then result:='STALE_EVIDENCE';
    elsif nullif(btrim(scope#>>'{target,model}'),'') is null
      or nullif(btrim(scope#>>'{target,version}'),'') is null
    then result:='CANONICAL_IDENTITY_INCOMPLETE';
    elsif (scope->>'reviewBlocked')::boolean or scope->>'eligibility'<>'ELIGIBLE' then
      result:='DEPENDENCY_OR_REVIEW_BLOCKED';
    elsif job.status='COMPLETED' then result:='ALREADY_COMPLETED'; job_id:=job.id;
    elsif exists(select 1 from public.agent_jobs j
      where j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.status in ('QUEUED','RUNNING')
      and (j.input->>'mmvId'=mmv::text or (j.input->>'mmvId' is null
        and lower(btrim(j.brand))=lower(btrim(scope->>'brand')))))
    then result:='ALREADY_ACTIVE'; job_id:=job.id;
    elsif exists(select 1 from public.agent_jobs j
      where j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.status='COMPLETED'
      and j.input->>'mmvId'=mmv::text and j.completed_at>now()-interval '30 days')
    then result:='RECENT_EVIDENCE';
    else
      max_attempts:=(settings#>>'{limitsByStage,FIPE_DISCOVERY,maxAttempts}')::int;
      backoff_ms:=(settings#>>'{limitsByStage,FIPE_DISCOVERY,retryDelayMs}')::bigint;
      attempts:=coalesce((job.input#>>'{s28Planner,attempts}')::int,0);
      if coalesce(max_attempts,0)<1 or backoff_ms is null
        or coalesce((settings#>>'{limitsByStage,FIPE_DISCOVERY,maximumExposureUsd}')::numeric,-1)<>0
      then result:='LIMITS_NOT_CONFIGURED';
      elsif job.id is not null and (pilot or job.status<>'FAILED' or attempts>=max_attempts) then
        result:='RETRY_BLOCKED'; job_id:=job.id;
      elsif job.id is not null and (job.completed_at is null or
        job.completed_at+backoff_ms*interval '1 millisecond'>clock_timestamp()) then
        result:='RETRY_BACKOFF'; job_id:=job.id;
      elsif p_simulate then result:='WOULD_MATERIALIZE'; job_id:=job.id;
      else
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'idempotencyKey',candidate->>'idempotencyKey','target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'priority',candidate->>'priority','reason',left(candidate->>'reason',160),
          'attempts',attempts+1,'actorId',p_actor);
        if batch then
          metadata:=metadata||jsonb_build_object('batchApproval',p.profiles#>>'{fipePilot,approval}');
        end if;
        if job.id is null and pilot then
          insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
          values('FIPE_DISCOVERY','QUEUED','BR',scope->>'brand',jsonb_build_object(
            'mmvId',mmv,'reason','MMV_CANONICAL_FIPE_FIRST','allowMyFallback',false,'s28Planner',metadata),p_actor)
          returning id into strict job_id;
          result:='MATERIALIZED';
        elsif job.id is null then
          receipt:=public.qa_dispatch_fipe_my(scope->>'brand',mmv,false);
          if receipt->>'fipeQueued' is distinct from '1' then
            raise exception 'PLANNER_DISPATCH_REFUSED'; end if;
          update public.agent_jobs j set input=(j.input-'allowMyFallback')||
            jsonb_build_object('s28Planner',metadata),created_by=p_actor
          where j.job_type='FIPE_DISCOVERY' and j.input->>'mmvId'=mmv::text and j.status='QUEUED'
          returning j.id into strict job_id;
          result:='MATERIALIZED';
        else
          update public.agent_jobs j set status='QUEUED',claimed_at=null,completed_at=null,
            updated_at=now(),run_id=null,error=null,input=(j.input-'allowMyFallback')||
              jsonb_build_object('s28Planner',metadata||jsonb_build_object(
                'priorFailures',coalesce(job.input#>'{s28Planner,priorFailures}','[]'::jsonb)||
                  jsonb_build_array(jsonb_build_object('runId',job.run_id,'finishedAt',job.completed_at,'error',job.error))))
          where j.id=job.id and j.status='FAILED' returning j.id into strict job_id;
          result:='REQUEUED';
        end if;
      end if;
    end if;
    outcomes:=outcomes||jsonb_build_array(jsonb_build_object(
      'proposalKey',candidate->>'idempotencyKey','jobId',job_id,'outcome',result));
  end loop;
  return jsonb_build_object('policyRevision',p.version,'mode',p.mode,'simulated',p_simulate,'outcomes',outcomes);
end $$;

create or replace function public.qa_s28b_can_start_fipe(p_job uuid)
returns boolean language sql stable security invoker set search_path='' as $$
  select exists (
    select 1 from public.agent_jobs j
    cross join lateral public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid) evidence
    cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) p
    where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
      and j.market='BR' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and public.qa_s28_job_start_allowed(p,j)
      and ((p.mode='SUPERVISED' and not p.paused) or public.qa_s28_fipe_pilot_current(p) or public.qa_s28_fipe_batch_ready(p))
      and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
      and (public.qa_s28_fipe_batch_ready(p) or j.input#>>'{s28Planner,policyRevision}'=p.version::text)
      and evidence->>'brand'=j.brand
      and evidence->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'
      and nullif(btrim(evidence#>>'{target,model}'),'') is not null
      and nullif(btrim(evidence#>>'{target,version}'),'') is not null
      and evidence->>'eligibility'='ELIGIBLE' and evidence->>'reviewBlocked'='false'
  );
$$;

CREATE OR REPLACE FUNCTION public.qa_stage_fipe_review_findings(p_brand text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_run uuid:=gen_random_uuid();
 v_now timestamptz:=now();
 v_map record; v_my record; v_finding uuid;
 v_count integer:=0; v_scope uuid; v_policy public.qa_execution_policy_revisions;
begin
 if p_brand is null or length(btrim(p_brand)) not between 1 and 100 then
   raise exception 'FIPE_BRAND_REQUIRED';
 end if;
 select * into strict v_policy from public.qa_execution_policy_revisions order by version desc limit 1;
 if public.qa_s28_fipe_batch_open(v_policy) then
   select (j.input->>'mmvId')::uuid into strict v_scope
   from public.agent_jobs j where j.status='RUNNING' and j.job_type='FIPE_DISCOVERY'
     and lower(j.brand)=lower(btrim(p_brand))
     and j.input#>>'{s28Planner,batchApproval}'=v_policy.profiles#>>'{fipePilot,approval}';
 end if;
 if not exists(
   select 1 from public.agent_fipe_mapping_candidates c
   join public.catalog_mmvs m on m.id=c.mmv_id
   where lower(m.brand)=lower(btrim(p_brand)) and (v_scope is null or m.id=v_scope)
     and c.decision in ('PENDING','DEFER')
     and not exists(select 1 from public.agent_findings f
       where f.finding_type='FIPE_MAPPING_CANDIDATE'
         and f.subject->>'candidateId'=c.id::text)
 ) and not exists(
   select 1 from public.agent_fipe_model_year_candidates c
   join public.catalog_mmvs m on m.id=c.mmv_id
   join public.catalog_mmv_fipe_mappings mp on mp.mmv_id=c.mmv_id
     and mp.fipe_code=c.fipe_code and mp.status='CONFIRMED'
   where lower(m.brand)=lower(btrim(p_brand)) and (v_scope is null or m.id=v_scope)
     and c.decision in ('PENDING','DEFER')
     and not exists(select 1 from public.agent_findings f
       where f.finding_type='FIPE_MODEL_YEAR_CANDIDATE'
         and f.subject->>'candidateId'=c.id::text)
 ) then return null; end if;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,
     schema_version,started_at,completed_at,input,summary)
 values(v_run,'FIPE_DISCOVERY','COMPLETED','BR',btrim(p_brand),
   'deterministic','FIPE_REVIEW_STAGING','FIPE-REV-1',v_now,v_now,
   pg_catalog.jsonb_build_object('brand',p_brand,'mmvId',v_scope),
   pg_catalog.jsonb_build_object('aiCalls',0,'httpRequests',0,'reviewStaging',true));

 for v_map in
  select c.*,m.brand,m.model,m.official_version_label
  from public.agent_fipe_mapping_candidates c
  join public.catalog_mmvs m on m.id=c.mmv_id
  where lower(m.brand)=lower(btrim(p_brand)) and (v_scope is null or m.id=v_scope) and c.decision in ('PENDING','DEFER')
    and not exists(select 1 from public.agent_findings f
      where f.finding_type='FIPE_MAPPING_CANDIDATE'
        and f.subject->>'candidateId'=c.id::text)
  order by c.created_at,c.id
 loop
  v_finding:=gen_random_uuid();
  insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,
    title,summary,confidence,requires_review,subject,proposal,payload)
  values(v_finding,v_run,'FIPE_MAPPING_CANDIDATE',
    md5('fipe-map:'||v_map.id::text),v_map.mmv_id::text||':'||v_map.fipe_code,
    v_map.brand||' '||v_map.model||' — FIPE '||v_map.fipe_code,
    'Código FIPE candidato: '||v_map.fipe_model_label||'. Conferir identidade antes de aprovar.',
    v_map.match_confidence,true,
    pg_catalog.jsonb_build_object('candidateId',v_map.id,'mmvId',v_map.mmv_id,
      'brand',v_map.brand,'model',v_map.model,'version',v_map.official_version_label),
    pg_catalog.jsonb_build_object('action','REVIEW_FIPE_MAPPING',
      'candidateId',v_map.id,'mmvId',v_map.mmv_id,'fipeCode',v_map.fipe_code),
    pg_catalog.jsonb_build_object('source','FIPE','reviewDecision',v_map.decision,
      'sourceUrl',v_map.source_url,'provider',v_map.provider));
  insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,
    title,excerpt,evidence_fingerprint,metadata,captured_at)
  values(gen_random_uuid(),v_finding,'FIPE',
    v_map.source_url,pg_catalog.split_part(pg_catalog.split_part(v_map.source_url,'/',3),':',1),
    'Candidato código FIPE',left(v_map.fipe_model_label,900),
    md5('fipe-map:'||v_map.id::text||':'||v_map.fipe_code),
    pg_catalog.jsonb_build_object('candidateId',v_map.id,'provider',v_map.provider),v_now);
  v_count:=v_count+1;
 end loop;

 for v_my in
  select c.*,m.brand,m.model,m.official_version_label
  from public.agent_fipe_model_year_candidates c
  join public.catalog_mmvs m on m.id=c.mmv_id
  join public.catalog_mmv_fipe_mappings mp on mp.mmv_id=c.mmv_id
    and mp.fipe_code=c.fipe_code and mp.status='CONFIRMED'
  where lower(m.brand)=lower(btrim(p_brand)) and (v_scope is null or m.id=v_scope) and c.decision in ('PENDING','DEFER')
    and not exists(select 1 from public.agent_findings f
      where f.finding_type='FIPE_MODEL_YEAR_CANDIDATE'
        and f.subject->>'candidateId'=c.id::text)
  order by c.created_at,c.id
 loop
  v_finding:=gen_random_uuid();
  insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,
    title,summary,confidence,requires_review,subject,proposal,payload)
  values(v_finding,v_run,'FIPE_MODEL_YEAR_CANDIDATE',
    md5('fipe-my:'||v_my.id::text),v_my.mmv_id::text||':'||v_my.model_year::text,
    v_my.brand||' '||v_my.model||' — FIPE MY'||v_my.model_year::text,
    'Ano-modelo FIPE '||v_my.model_year::text||' para código '||v_my.fipe_code||
      '. A aprovação registra o MY, não prova comercialização atual.',
    0.90,true,
    pg_catalog.jsonb_build_object('candidateId',v_my.id,'mmvId',v_my.mmv_id,
      'brand',v_my.brand,'model',v_my.model,'modelYear',v_my.model_year),
    pg_catalog.jsonb_build_object('action','REVIEW_FIPE_MY','candidateId',v_my.id,
      'mmvId',v_my.mmv_id,'modelYear',v_my.model_year,'fipeCode',v_my.fipe_code),
    pg_catalog.jsonb_build_object('source','FIPE','priceIsMSRP',false,
      'sourceUrl',v_my.source_url,'valuationBrl',v_my.valuation_brl));
  insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,
    title,excerpt,evidence_fingerprint,metadata,captured_at)
  values(gen_random_uuid(),v_finding,'FIPE',
    v_my.source_url,pg_catalog.split_part(pg_catalog.split_part(v_my.source_url,'/',3),':',1),
    'Ano-modelo FIPE','Código '||v_my.fipe_code||'; MY '||v_my.model_year::text,
    md5('fipe-my:'||v_my.id::text||':'||v_my.model_year::text),
    pg_catalog.jsonb_build_object('candidateId',v_my.id,'provider','parallelum-v2'),v_now);
  v_count:=v_count+1;
 end loop;
 update public.agent_runs set summary=summary||
   pg_catalog.jsonb_build_object('findings',v_count,'reviewRequired',v_count)
 where id=v_run;
 return v_run;
end $function$;

-- Step the same Agent Jobs queue under the admission singleton lock held by claim.
create function public.qa_s28_advance_fipe_batch(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare
  item jsonb; receipt jsonb; proposal jsonb; response jsonb; outcomes jsonb:='[]';
  approval text:=p.profiles#>>'{fipePilot,approval}';
  actor uuid:=(p.profiles#>>'{fipePilot,actorId}')::uuid;
  prior public.agent_jobs; outcome text; scope_id text;
begin
  if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
  then return; end if;
  for item in select value from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') loop
    scope_id:=item->>'mmvId';
    select * into prior from public.agent_jobs j where j.job_type='FIPE_DISCOVERY'
      and j.input#>>'{s28Planner,batchApproval}'=approval and j.input->>'mmvId'=scope_id;
    if prior.id is not null then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'jobId',prior.id,
        'outcome',prior.status,'runId',prior.run_id,'error',prior.error));
      continue;
    end if;
    receipt:=public.qa_s28b_fipe_proposal(scope_id::uuid);
    outcome:=case
      when receipt is null or not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false) then 'SCOPE_CHANGED'
      when receipt->>'reviewBlocked' is distinct from 'false' then 'REVIEW_BLOCKED'
      when receipt->>'eligibility' is distinct from 'ELIGIBLE' then 'NO_LONGER_ELIGIBLE'
      when receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion' then 'STALE_EVIDENCE'
    end;
    if outcome is null then
      proposal:=jsonb_build_array(jsonb_build_object(
        'agent','FIPE_DISCOVERY','market','BR','state','READY','priority',
        p.profiles#>>'{brandPlanner,priorityByStage,FIPE_DISCOVERY}','reason','AUTHORIZED_FIPE_BATCH',
        'idempotencyKey',encode(sha256(convert_to('s28b:BR:FIPE_DISCOVERY:'||scope_id||':'||
          (item->>'evidenceVersion'),'UTF8')),'hex'),
        'target',receipt->'target','brand',upper(receipt->>'brand'),
        'evidenceVersion',item->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
      response:=public.qa_s28b_materialize_fipe(p.version,proposal,actor,false);
      outcome:=response#>>'{outcomes,0,outcome}';
      if outcome='MATERIALIZED' then return; end if;
      if outcome is null then raise exception 'FIPE_BATCH_MATERIALIZATION_RESULT_MISSING'; end if;
    end if;
    outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'outcome',outcome));
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    jsonb_set(p.profiles,'{fipePilot}',p.profiles->'fipePilot'||jsonb_build_object(
      'status','CLOSED','outcomes',outcomes,'closedAt',clock_timestamp())),
    actor,'FIPE determinístico: fechamento automático do escopo autorizado');
end $$;

create or replace function public.claim_next_agent_job()
returns setof public.agent_jobs language plpgsql security definer set search_path='' as $$
declare job_id uuid; p public.qa_execution_policy_revisions;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not public.qa_s28_fipe_batch_open(p) and not exists(select from public.agent_jobs where status='QUEUED')
  then return; end if;
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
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
end $$;

revoke all on function public.qa_s28_authorize_fipe_batch(bigint,uuid,uuid,jsonb,text),
  public.qa_s28_advance_fipe_batch(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28_authorize_fipe_batch(bigint,uuid,uuid,jsonb,text) to service_role;
