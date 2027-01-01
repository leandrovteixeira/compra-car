-- Additive QA policy integration. No activation, queue, ledger or canonical write.
set local lock_timeout='5s';

create or replace function public.qa_s28b_replan_fingerprint(j public.agent_jobs)
returns text language sql stable set search_path='' as $$
  select md5(jsonb_build_array(
    p.mode,p.paused,p.profiles->'agentControls',p.profiles#>array['brandControls',upper(btrim(j.brand))],
    p.profiles->'brandPlanner',
    (select jsonb_agg(jsonb_build_array(f.id,f.fingerprint,rv.id,rv.decision) order by f.id)
      from public.agent_findings f left join lateral (
        select id,decision from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1
      ) rv on true where f.run_id=j.run_id),
    (select jsonb_agg(jsonb_build_array(pr.id,pr.model_year,
      public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',m.brand,jsonb_build_object('mmvId',m.id,'model',m.model,
        'version',m.official_version_label,'productId',pr.id::text,'modelYear',pr.model_year),null),
      public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',m.brand,jsonb_build_object('mmvId',m.id,'model',m.model,
        'version',m.official_version_label,'productId',pr.id::text,'modelYear',pr.model_year),null)) order by pr.id)
      from public.products pr join public.catalog_mmvs m on m.id=pr.mmv_id
      where m.id::text=j.input->>'mmvId' and pr.is_active)
  )::text)
  from public.qa_execution_policy_revisions p order by version desc limit 1;
$$;
revoke all on function public.qa_s28b_replan_fingerprint(public.agent_jobs) from public,anon,authenticated;
grant execute on function public.qa_s28b_replan_fingerprint(public.agent_jobs) to service_role;

CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare job_id uuid; p public.qa_execution_policy_revisions; review_job record;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  -- Consume incremental checkpoints in the existing Worker poll. No new queue.
  for review_job in
    select j.id,public.qa_s28b_replan_fingerprint(j) as checkpoint
    from public.agent_jobs j
    where j.job_type in ('PRODUCT_YEAR','FIPE_DISCOVERY') and j.status='COMPLETED'
      and j.run_id is not null and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input->>'mmvId' is not null
      and j.input#>>'{s28Planner,replanCheckpoint}' is distinct from public.qa_s28b_replan_fingerprint(j)
    order by j.updated_at,j.id limit 10 for update of j skip locked
  loop
    begin
      perform public.qa_s28b_reassess_completed_job(review_job.id);
      update public.agent_jobs set input=jsonb_set(input,'{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),updated_at=now()
        where id=review_job.id;
    exception when others then
      update public.agent_jobs set input=jsonb_set(jsonb_set(input,'{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),
        '{s28Planner,reviewReplanError}',jsonb_build_object('code',SQLSTATE,'stage','EVENT_REPLAN')),
        updated_at=now() where id=review_job.id;
    end;
  end loop;
  -- Reuse the existing materializer for bounded FIPE -> deterministic MY work.
  -- Human waits are not jobs in RUNNING and never pause independent MMVs.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')) then
    for m in
      select cm.* from public.catalog_mmvs cm
      cross join lateral (select public.qa_s28b_fipe_proposal(cm.id) as receipt) fp
      cross join lateral (select public.qa_s28b_stage_proposal('PRODUCT_YEAR',cm.brand,fp.receipt->'target',null) as receipt) yp
      where cm.market='BR' and cm.status='ACTIVE'
        and (public.qa_s28_brand_policy_reason(p,cm.brand,'FIPE_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
          or public.qa_s28_brand_policy_reason(p,cm.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
        and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=cm.id)
        and ((fp.receipt->>'eligibility'='ELIGIBLE' and not exists(select from public.agent_jobs prior
          where prior.job_type='FIPE_DISCOVERY' and prior.input->>'mmvId'=cm.id::text
            and prior.input#>>'{s28Planner,evidenceVersion}'=fp.receipt->>'evidenceVersion'))
          or (yp.receipt->>'eligibility'='true' and not exists(select from public.agent_jobs prior
            where prior.job_type='PRODUCT_YEAR' and prior.input->>'mmvId'=cm.id::text
              and prior.input#>>'{s28Planner,evidenceVersion}'=yp.receipt->>'evidenceVersion')))
      order by cm.updated_at,cm.id limit 10
    loop
      foreach plan_stage in array array['FIPE_DISCOVERY','PRODUCT_YEAR'] loop
        if not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? plan_stage,false)
          or public.qa_s28_brand_policy_reason(p,m.brand,plan_stage,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
          then continue; end if;
        scope:=public.qa_s28b_fipe_proposal(m.id);
        if plan_stage='PRODUCT_YEAR' then scope:=public.qa_s28b_stage_proposal(plan_stage,m.brand,scope->'target',null); end if;
        if scope is null or (plan_stage='FIPE_DISCOVERY' and scope->>'eligibility'<>'ELIGIBLE')
          or (plan_stage='PRODUCT_YEAR' and scope->>'eligibility'<>'true')
          or exists(select from public.agent_jobs prior where prior.job_type=plan_stage
            and prior.input->>'mmvId'=m.id::text and (prior.status in ('RUNNING','QUEUED')
              or prior.input#>>'{s28Planner,evidenceVersion}'=scope->>'evidenceVersion'))
          then continue; end if;
        proposal:=jsonb_build_array(jsonb_build_object('agent',plan_stage,'market','BR','brand',upper(btrim(m.brand)),
          'target',scope->'target','state','READY','reason','INCREMENTAL_CANONICAL_EVIDENCE',
          'priority',coalesce(p.profiles#>>array['brandPlanner','priorityByStage',plan_stage],'P2'),
          'evidenceVersion',scope->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,
          'idempotencyKey',encode(sha256(convert_to(jsonb_build_array(plan_stage,scope->'target',scope->>'evidenceVersion')::text,'UTF8')),'hex')));
        begin
          dispatch:=public.qa_s28b_materialize_work(p.version,proposal,p.actor_id,false);
        exception when lock_not_available then
          exit;
        end;
        if exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')) then exit; end if;
      end loop;
      if exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')) then exit; end if;
    end loop;
  end if;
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
end $function$;


create or replace function public.qa_s28_flight_brands() returns jsonb
language sql stable security definer set search_path='' as $$
  with names as (
    select upper(btrim(brand)) as key,min(btrim(brand)) as name
    from (select brand from public.catalog_mmvs where market='BR'
      union all select brand from public.brand_connector_targets) b
    where nullif(btrim(brand),'') is not null group by upper(btrim(brand))
  ) select coalesce(jsonb_agg(jsonb_build_object('key',n.key,'name',n.name,
    'lastDiscovery',(select max(updated_at) from public.brand_connector_targets t where upper(btrim(t.brand))=n.key),
    'lastExecution',(select max(coalesce(completed_at,created_at)) from public.agent_jobs j where upper(btrim(j.brand))=n.key),
    'pending',(select count(*) from public.agent_jobs j where upper(btrim(j.brand))=n.key and status in ('QUEUED','RUNNING')),
    'completed',(select count(*) from public.agent_jobs j where upper(btrim(j.brand))=n.key and status='COMPLETED'),
    'reviews',(select count(distinct c.id) from public.agent_review_cases c
      left join public.agent_findings f on c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text
      left join public.agent_runs r on r.id=f.run_id
      left join public.agent_spec_source_validities sv on sv.source_review_case_id=c.id
      left join public.catalog_mmvs m on m.id=sv.mmv_id
      where c.status='WAITING' and upper(btrim(coalesce(r.brand,m.brand)))=n.key)
  ) order by n.key),'[]'::jsonb) from names n;
$$;

create or replace function public.qa_s28_edit_brand_control(
  p_expected bigint,p_actor uuid,p_brand text,p_enabled boolean,p_mode text,p_agents text[]
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; k text:=upper(btrim(p_brand)); cfg jsonb; prior jsonb; v bigint;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_enabled is null or p_mode is null or p_mode not in ('DISABLED','SHADOW','WATCH','SUPERVISED','AUTONOMOUS')
    or p_agents is null or exists(select from unnest(p_agents) a where a is null or public.qa_s28_controlled_agent(a) is distinct from a)
    or not exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b where b->>'key'=k)
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  select jsonb_build_object('enabled',p_enabled,'mode',p_mode,'agents',coalesce(jsonb_object_agg(a,a=any(p_agents)),'{}'::jsonb)) into cfg
    from unnest(array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) a;
  prior:=p.profiles#>array['brandControls',k];
  if prior=cfg then return p.version; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
    values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
      p.profiles||jsonb_build_object('brandControls',coalesce(p.profiles->'brandControls','{}'::jsonb)||jsonb_build_object(k,cfg),
        'operationalChange',jsonb_build_object('previousRevision',p.version,'brand',k,'before',prior,'after',cfg)),
      p_actor,'Flight Control: configuração de marca confirmada na UX') returning version into v;
  return v;
end $$;

-- Returns an explicit reason; financial admission remains a separate, mandatory check.
create or replace function public.qa_s28_brand_policy_reason(
  p public.qa_execution_policy_revisions,p_brand text,p_agent text,p_paid boolean
) returns text language plpgsql stable set search_path='' as $$
declare b jsonb:=p.profiles#>array['brandControls',upper(btrim(p_brand))];
begin
  if p.paused then return 'GLOBAL_PAUSED'; end if;
  if p.mode='DISABLED' then return 'GLOBAL_DISABLED'; end if;
  if p.mode='SHADOW' then return 'SHADOW_PLAN_ONLY'; end if;
  if b is null or b->>'enabled' is distinct from 'true' then return 'BRAND_DISABLED'; end if;
  if b->>'mode' in ('DISABLED','SHADOW') or b->>'mode' is null then return 'BRAND_PLAN_ONLY'; end if;
  if not public.qa_s28_agent_enabled(p.profiles,p_agent) then return 'AGENT_DISABLED'; end if;
  if b#>>array['agents',p_agent] is distinct from 'true' then return 'BRAND_AGENT_DISABLED'; end if;
  if b->>'mode'='WATCH' and p_paid then return 'WATCH_DETERMINISTIC_ONLY'; end if;
  return 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
end $$;

revoke all on function public.qa_s28_flight_brands() from public,anon,authenticated;
revoke all on function public.qa_s28_edit_brand_control(bigint,uuid,text,boolean,text,text[]) from public,anon,authenticated;
revoke all on function public.qa_s28_brand_policy_reason(public.qa_execution_policy_revisions,text,text,boolean) from public,anon,authenticated;
grant execute on function public.qa_s28_flight_brands(),public.qa_s28_edit_brand_control(bigint,uuid,text,boolean,text,text[]),public.qa_s28_brand_policy_reason(public.qa_execution_policy_revisions,text,text,boolean) to service_role;

-- Preserve deployed 28B implementations; integrate policy precedence at existing boundaries.
CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select not exists(select from public.agent_jobs running where running.status='RUNNING' and running.id<>j.id)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or public.qa_s28_brand_policy_reason(p,j.brand,public.qa_s28_controlled_agent(j.job_type),
        not coalesce((j.job_type='FIPE_DISCOVERY' or j.input->>'provider' in ('reused-evidence','source-first')),false))
        ='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
    and public.qa_s28_agent_enabled(p.profiles,j.job_type)
    and case
    when p.profiles#>>'{priceBatch,status}'='OPEN' then public.qa_s28_price_batch_job_allowed(p,j)
    when j.input ? 'priceBatchApproval' then false
    when public.qa_s28_fipe_batch_open(p) then coalesce(public.qa_s28_fipe_batch_ready(p)
      and (j.job_type='FIPE_DISCOVERY' or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
        or (j.job_type in ('PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') and j.input->>'provider'='source-first'))
      and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        where coalesce(e->>'agent','FIPE_DISCOVERY')=j.job_type and e->>'mmvId'=j.input->>'mmvId')
      and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') or j.input->>'allowMyFallback'='false')
      and (j.job_type='SPEC_INTELLIGENCE' or public.qa_s28_fipe_batch_contains(p,j.input->>'mmvId',j.input#>>'{s28Planner,evidenceVersion}'))
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') or j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(j.input#>>'{s28Planner,evidenceVersion}')))
      and (j.job_type<>'PRICE_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'hash'=j.input->>'expectedRequestHash'
          and e->>'wire'=j.input#>>'{frozenPrice,wire}' and e->'target'=j.input#>'{s28Planner,target}'
          and r->>'eligibility'='true' and r->>'evidenceVersion'=e->>'evidenceVersion'))
      and (j.job_type<>'SPEC_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'wire'=j.input#>>'{frozenSpec,wire}'
          and e->>'hash'=j.input->>'expectedRequestHash' and e->'target'=j.input#>'{s28Planner,target}'
          and public.qa_s28b_spec_source_entry_valid(e,true) and r->>'eligibility'='true'
          and r->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'))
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
      then coalesce(not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
        and j.input#>>'{s28Planner,evidenceVersion}'=public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid)->>'evidenceVersion',false)
    else true end
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_materialize_work(p_expected bigint, p_candidates jsonb, p_actor uuid, p_simulate boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.qa_execution_policy_revisions; settings jsonb; candidate jsonb;
  scope jsonb; job public.agent_jobs; receipt jsonb; metadata jsonb;
  outcomes jsonb:='[]'; result text; mmv uuid; proposal_key text; job_id uuid;
  attempts int; max_attempts int; backoff_ms bigint; stage text; pilot boolean; batch boolean; frozen_entry jsonb;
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
  if not p_simulate and (p.mode not in ('SUPERVISED','AUTONOMOUS') or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' not in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE')
      or (case when p_candidates#>>'{0,agent}'='SPEC_INTELLIGENCE' then
        not (batch and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
          where e->>'agent'='SPEC_INTELLIGENCE' and e->'target'=p_candidates#>'{0,target}'
            and public.qa_s28b_spec_source_entry_valid(e,true)))
        when batch then not public.qa_s28_fipe_batch_contains(p,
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
    -- New discovery only. Already materialized work is never held by brand backlog.
    if stage in ('WATCHER','BRAND_CONNECTOR') and candidate->>'discoveryCycle'='true'
      and exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b
        where b->>'key'=upper(btrim(candidate->>'brand'))
          and (b->>'pending')::int+(b->>'reviews')::int>=20) then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('outcome','BRAND_DISCOVERY_BACKPRESSURE','writes',false));
      continue;
    end if;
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
    if not pilot and public.qa_s28_brand_policy_reason(p,candidate->>'brand',stage,
      stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR') and candidate->>'provider' is distinct from 'source-first')
        <> 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('proposalKey',candidate->>'idempotencyKey','writes',false,
        'outcome',public.qa_s28_brand_policy_reason(p,candidate->>'brand',stage,
          stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR') and candidate->>'provider' is distinct from 'source-first')));
      continue;
    end if;
    if not public.qa_s28_agent_enabled(p.profiles,stage) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    if not coalesce(settings->'enabledStages' ? stage,false) then
      raise exception 'PLANNER_STAGE_DISABLED'; end if;



    if stage='SPEC_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target';
      proposal_key:=CASE WHEN (frozen_entry->>'wire')::jsonb->>'extractionRevision'='JEEP_RASTER_V1' THEN md5(jsonb_build_array(stage,scope->'brand',scope->'target',(frozen_entry->>'wire')::jsonb->>'technicalSha256',(frozen_entry->>'wire')::jsonb->>'pdfSha256','JEEP_RASTER_V1')::text) ELSE md5(jsonb_build_array(stage,scope->'brand',scope->'target',(frozen_entry->>'wire')::jsonb->>'technicalSha256',(frozen_entry->>'wire')::jsonb->>'pdfSha256')::text) END;
      select * into job from public.agent_jobs where job_type=stage and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion'
          or not public.qa_s28b_spec_source_entry_valid(frozen_entry,true) then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,SPEC_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' AND (frozen_entry->>'wire')::jsonb->>'extractionRevision'='JEEP_RASTER_V1'
          AND NOT EXISTS(SELECT FROM public.agent_spend_reservations sr WHERE sr.job_id=job.id)
          AND EXISTS(SELECT FROM public.agent_runs ar WHERE ar.id=job.id AND ar.status='COMPLETED'
            AND ar.run_mode='OFFICIAL_RASTER_SPEC_DOCUMENT'
            AND ar.summary->>'claimsHash'=(frozen_entry->>'wire')::jsonb->>'rasterClaimsHash'
            AND ar.summary->'rasterClaims'=public.qa_s28b_jeep_raster_manifest((scope#>>'{target,productId}')::integer)->'claims'
            AND ar.input->>'pdfSha256'=(frozen_entry->>'wire')::jsonb->>'pdfSha256')
          THEN 'RECOVER_PERSISTED_RESULT'
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status in ('UNKNOWN','PENDING') and q.job_type=stage and q.input#>>'{s28Planner,target,productId}'=scope#>>'{target,productId}')
          then 'PRIOR_SPEC_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result='RECOVER_PERSISTED_RESULT' then
        UPDATE public.agent_jobs SET status='QUEUED',run_id=job.id,claimed_at=null,completed_at=null,error=null,updated_at=now(),
          input=input||jsonb_build_object('s28Planner',(input->'s28Planner')||jsonb_build_object(
            'policyRevision',p.version,'batchApproval',p.profiles#>>'{fipePilot,approval}','evidenceVersion',scope->>'evidenceVersion',
            'canonicalRecovery',true,'priorFailures',coalesce(input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('error',job.error,'completedAt',job.completed_at,'runId',job.id,
                'diagnosis','SQLSTATE_42501_REDUNDANT_FINANCIAL_ROW_LOCK'))))
          WHERE id=job.id AND status='FAILED' RETURNING id INTO job_id;
      end if;
      if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,'target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,'batchApproval',p.profiles#>>'{fipePilot,approval}',
          'priority',candidate->>'priority','attempts',1,'actorId',p_actor,'reason','SPEC_SOURCE_FIRST_ZERO_PROVIDER');
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR','Jeep',jsonb_build_object('provider','source-first','mmvId',scope#>>'{target,mmvId}',
          'specSourceFirst',true,'specSourceValidityId',(frozen_entry->>'wire')::jsonb->>'sourceValidityId',
          'expectedRequestHash',frozen_entry->>'hash','frozenSpec',jsonb_build_object('wire',frozen_entry->>'wire'),'s28Planner',metadata),p_actor)
        returning id into job_id;
      end if;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('jobId',job_id,'outcome',result));
      continue;
    end if;

    if stage='PRICE_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target'
          and value->>'evidenceVersion'=candidate->>'evidenceVersion';
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion',frozen_entry->>'hash')::text);
      select * into job from public.agent_jobs where job_type=stage
        and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion' or frozen_entry is null then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,PRICE_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' and job.run_id is null
          and job.input->>'provider'='source-first'
          and job.input#>>'{s28Planner,attempts}'='1'
          and settings#>>'{limitsByStage,PRICE_INTELLIGENCE,maxAttempts}'='2'
          and job.error->>'code' in ('PRICE_UNEXPECTED_ERROR','COST_POLICY_NOT_ACTIVE')
          and job.error#>>'{diagnostic,stage}'='SETUP'
          and job.error#>>'{diagnostic,sendState}'='NOT_STARTED'
          and job.error#>>'{diagnostic,resultState}'='NOT_PERSISTED'
          and not (job.input ? 'priceRecoveryBundle')
          and not exists(select from public.agent_spend_reservations r where r.job_id=job.id)
          and not exists(select from public.qa_openai_send_decisions d where d.job_id=job.id and d.result='ALLOWED')
          and not exists(select from public.agent_runs r where r.input->>'jobId'=job.id::text)
          then case when p_simulate then 'WOULD_RECOVER' else 'SAFE_CONTEXT_RECOVERY' end
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status='UNKNOWN' and q.input#>>'{frozenPrice,productId}'=scope#>>'{target,productId}') then 'PRIOR_PRICE_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result in ('MATERIALIZED','SAFE_CONTEXT_RECOVERY') then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'target',scope->'target','evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'batchApproval',p.profiles#>>'{fipePilot,approval}','priority',candidate->>'priority',
          'attempts',coalesce((job.input#>>'{s28Planner,attempts}')::int,0)+1,'actorId',p_actor,'reason','PRICE_SOURCE_FIRST_ZERO_PROVIDER');
        if result='SAFE_CONTEXT_RECOVERY' then
          metadata:=metadata||jsonb_build_object('priorFailures',
            coalesce(job.input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('approval',job.input#>>'{s28Planner,batchApproval}',
                'completedAt',job.completed_at,'error',job.error,'runId',job.run_id)));
          update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
            updated_at=now(),input=jsonb_set(jsonb_set(input,'{s28Planner}',metadata),
              '{frozenPrice}',input->'frozenPrice'||jsonb_build_object('policyRevision',p.version))
            where id=job.id and status='FAILED' returning id into strict job_id;
          result:='MATERIALIZED';
        else
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),
          jsonb_build_object('provider','source-first','mmvId',scope#>>'{target,mmvId}',
            'expectedRequestHash',frozen_entry->>'hash','persistFindings',true,'s28Planner',metadata,
            'frozenPrice',(scope->'target')||jsonb_build_object('wire',frozen_entry->>'wire','policyRevision',p.version,
              'evidenceVersion',scope->>'evidenceVersion')),p_actor) returning id into job_id;
        end if;
      end if;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('jobId',job_id,'outcome',result));
      continue;
    end if;
    if stage='PRODUCT_YEAR' then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion')::text);
      select * into job from public.agent_jobs where job_type=stage
        and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case
        when scope is null or candidate->'target' is distinct from scope->'target'
          or candidate->>'brand' is distinct from scope->>'brand'
          or candidate->>'evidenceVersion' is distinct from scope->>'evidenceVersion' then 'STALE_EVIDENCE'
        when scope->>'eligibility' is distinct from 'true' then scope->>'reason'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' and job.run_id is null
          and job.input#>>'{s28Planner,attempts}'='1'
          and settings#>>'{limitsByStage,PRODUCT_YEAR,maxAttempts}'='2'
          and job.error#>>'{diagnostic,stage}'='SOURCE_RESEARCH'
          and job.error#>>'{diagnostic,sendState}'='NOT_STARTED'
          and job.error#>>'{diagnostic,resultState}'='NOT_PERSISTED'
          and job.error->>'code' in ('AGENT_UNEXPECTED_ERROR','MODEL_YEAR_CONTEXT_PERMISSION_DENIED')
          and not (job.input ? 'agentRecoveryBundle')
          and not exists(select from public.agent_spend_reservations r where r.job_id=job.id)
          and not exists(select from public.qa_openai_send_decisions d where d.job_id=job.id and d.result='ALLOWED')
          then 'SAFE_CONTEXT_RECOVERY'
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_jobs a where a.job_type=stage and a.market='BR'
          and a.status in ('RUNNING','QUEUED') and a.input->>'mmvId'=scope#>>'{target,mmvId}') then 'ALREADY_ACTIVE'
        when coalesce((settings#>>'{limitsByStage,PRODUCT_YEAR,maximumExposureUsd}')::numeric,-1)<>0
          or settings#>>'{limitsByStage,PRODUCT_YEAR,maxAttempts}' not in ('1','2')
          then 'LIMITS_NOT_CONFIGURED'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result in ('MATERIALIZED','SAFE_CONTEXT_RECOVERY') then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'idempotencyKey',candidate->>'idempotencyKey','target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'priority',candidate->>'priority','reason','MY_REUSE_EXISTING_EVIDENCE','attempts',coalesce((job.input#>>'{s28Planner,attempts}')::int,0)+1,'actorId',p_actor);
        if batch then metadata:=metadata||jsonb_build_object('batchApproval',p.profiles#>>'{fipePilot,approval}'); end if;
        if result='SAFE_CONTEXT_RECOVERY' then
          metadata:=metadata||jsonb_build_object('priorFailures',
            coalesce(job.input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('approval',job.input#>>'{s28Planner,batchApproval}',
                'completedAt',job.completed_at,'error',job.error,'runId',job.run_id)));
          update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
            updated_at=now(),input=jsonb_set(input,'{s28Planner}',metadata)
            where id=job.id and status='FAILED' returning id into strict job_id;
          result:='MATERIALIZED';
        else
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),
          jsonb_build_object('mmvId',scope#>>'{target,mmvId}','provider','reused-evidence','s28Planner',metadata),p_actor)
        returning id into job_id;
        end if;
      end if;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('proposalKey',candidate->>'idempotencyKey',
        'jobId',job_id,'outcome',result));
      continue;
    end if;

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
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_stage_proposal(p_agent text, p_brand text, p_target jsonb, p_handoff uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  mmv uuid; product bigint; my int; canonical jsonb; evidence jsonb; receipt jsonb;
  reason text; eligible boolean:=false; scope_brand text:=upper(btrim(p_brand)); target jsonb:=coalesce(p_target,'null'::jsonb);
  stage_reviews jsonb; stage_blocked boolean;
begin
  if p_agent in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') then
    mmv:=(p_target->>'mmvId')::uuid;
    canonical:=public.qa_s28b_fipe_proposal(mmv);
    if canonical is null or upper(btrim(canonical->>'brand')) is distinct from scope_brand
      or canonical#>>'{target,model}' is distinct from p_target->>'model'
      or canonical#>>'{target,version}' is distinct from p_target->>'version'
      or nullif(btrim(p_target->>'version'),'') is null then return null; end if;
    if p_agent='FIPE_DISCOVERY' then return canonical; end if;
  end if;

  if p_agent in ('WATCHER','BRAND_CONNECTOR') then
    if jsonb_typeof(target) is distinct from 'null' then return null; end if;
    -- An approved Watcher case must carry its scoped brand receipt.
    select jsonb_build_array(c.id,c.revision,c.source_snapshot_fingerprint,d.id) into receipt
    from public.agent_review_cases c
    join public.agent_decision_events d on d.case_id=c.id and d.prior_case_revision=c.revision-1
    where c.id=p_handoff and c.source_kind='WATCHER' and c.status='APPROVED'
      and d.resulting_status='APPROVED' and d.snapshot_fingerprint=c.source_snapshot_fingerprint
      and d.effect_receipt->>'market'='BR' and upper(btrim(d.effect_receipt->>'brand'))=scope_brand;
    evidence:=receipt;
    eligible:=receipt is not null;
    reason:=case when not eligible then 'WATCHER_REVIEW_RECEIPT_REQUIRED'
      when p_agent='WATCHER' then 'EXISTING_WATCHER_HANDOFF' else 'BRAND_PAID_AUTHORIZATION_REQUIRED' end;
  elsif p_agent='MMV_DISCOVERY' then
    if nullif(btrim(p_target->>'model'),'') is null or nullif(btrim(p_target->>'version'),'') is null
      or p_target->>'mmvId' is not null or p_target->>'productId' is not null or p_target->>'modelYear' is not null
    then return null; end if;
    select jsonb_build_array(f.id,f.fingerprint,r.id,r.decision) into receipt
    from public.agent_findings f join public.agent_runs ar on ar.id=f.run_id
    left join lateral (
      select id,decision from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1
    ) r on true
    where f.id=p_handoff and ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED'
      and ar.market='BR' and upper(btrim(ar.brand))=scope_brand
      and not exists(select 1 from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM'
        and c.source_ref=f.id::text and c.status<>'APPROVED');
    evidence:=jsonb_build_array(receipt,(select jsonb_agg(m.id order by m.id) from public.catalog_mmvs m
      where m.market='BR' and m.status='ACTIVE' and upper(btrim(m.brand))=scope_brand
        and upper(btrim(m.model))=upper(btrim(p_target->>'model'))
        and upper(btrim(m.official_version_label))=upper(btrim(p_target->>'version'))));
    eligible:=receipt->>3='ACCEPT' and evidence->>1 is null;
    reason:=case when evidence->>1 is not null then 'CANONICAL_MMV_EXISTS'
      when eligible then 'MMV_PAID_AUTHORIZATION_REQUIRED' else 'BRAND_REVIEW_RECEIPT_REQUIRED' end;
  elsif p_agent='PRODUCT_YEAR' then
    if p_target is distinct from canonical->'target' then return null; end if;
    -- A completed, scoped FIPE job must actually have attempted a query.
    select jsonb_build_array(j.id,j.completed_at,ar.id,ar.summary) into receipt
    from public.agent_jobs j join public.agent_runs ar on ar.id=j.run_id
    where j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.status='COMPLETED'
      and j.input->>'mmvId'=mmv::text and j.completed_at>now()-interval '30 days'
      and ar.status='COMPLETED' and ar.provider='parallelum-v2'
      and case when jsonb_typeof(ar.summary->'requests')='number'
        then (ar.summary->>'requests')::numeric>0 else false end
    order by j.completed_at desc,j.id desc limit 1;
    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));
    eligible:=receipt is not null and canonical->>'eligibility'='ELIGIBLE' and canonical->>'reviewBlocked'='false';
    reason:=case when canonical->>'eligibility'='HAS_CANONICAL_MY' then 'CANONICAL_MY_EXISTS'
      when canonical->>'reviewBlocked'='true' or canonical->>'eligibility' in ('FIPE_MY_PENDING','FIPE_MAPPING_PENDING')
        then 'DEPENDENCY_OR_REVIEW_BLOCKED'
      when canonical->>'eligibility'='FIPE_MY_AVAILABLE' then 'FIPE_MY_AVAILABLE'
      when eligible then 'MY_FALLBACK_AUTHORIZATION_REQUIRED' else 'FIPE_FIRST_NOT_RESOLVED' end;
  elsif p_agent in ('PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') then
    product:=(p_target->>'productId')::bigint;
    my:=(p_target->>'modelYear')::int;
    select jsonb_build_array(pr.id,pr.updated_at,y.id,y.updated_at) into receipt
    from public.products pr join public.catalog_mmv_model_years y on y.mmv_id=pr.mmv_id and y.model_year=pr.model_year
    where pr.id=product and pr.mmv_id=mmv and pr.model_year=my and pr.is_active
    order by y.id limit 1;
    if receipt is null then return null; end if;
    -- MY reviews block only their own year. Identity reviews remain MMV-wide.
    canonical:=jsonb_set(canonical,'{reviewBlocked}',to_jsonb(coalesce((
      select bool_or(case when c.id is not null then c.status<>'APPROVED'
        else coalesce(rv.decision,'WAITING')<>'ACCEPT' end)
      from public.agent_findings uf join public.agent_runs ur on ur.id=uf.run_id
      left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=uf.id::text
      left join lateral (select decision from public.agent_reviews where finding_id=uf.id
        order by created_at desc,id desc limit 1) rv on true
      where uf.requires_review and ur.agent_type not in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
        and (uf.subject->>'mmvId'=mmv::text or uf.subject_key=mmv::text)
        and (ur.agent_type not in ('PRODUCT_YEAR','MODEL_YEAR')
          or uf.subject->>'modelYear'=my::text)
    ),false)));
    select jsonb_agg(jsonb_build_array(f.id,f.fingerprint,c.id,c.revision,c.status,r.id,r.decision)
      order by f.id,c.id),coalesce(bool_or(case when c.id is not null then c.status<>'APPROVED'
        else coalesce(r.decision,'WAITING')<>'ACCEPT' end),false)
    into stage_reviews,stage_blocked
    from public.agent_findings f join public.agent_runs ar on ar.id=f.run_id
    left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text
    left join lateral (
      select id,decision from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1
    ) r on true
    where f.requires_review and ar.agent_type=p_agent
    and NOT (p_agent='SPEC_INTELLIGENCE' and f.finding_type='UNMATCHED_SPEC')
    and (
      f.subject->>'productId'=product::text or (f.subject->>'mmvId'=mmv::text
        and (f.subject->>'modelYear' is null or f.subject->>'modelYear'=my::text))
    );
    if p_agent='PRICE_INTELLIGENCE' then
      evidence:=(select jsonb_agg(to_jsonb(v) order by v.id)
        from public.vw_current_product_public_prices v where v.product_id=product);
      eligible:=not stage_blocked and canonical->>'reviewBlocked'='false' and evidence is null;
      reason:=case when evidence is not null then 'CURRENT_PUBLIC_PRICE_EXISTS'
        when eligible then 'PRICE_COMPACT_PERMIT_REQUIRED' else 'DEPENDENCY_OR_REVIEW_BLOCKED' end;
    else
      evidence:=(select jsonb_agg(to_jsonb(v) order by v.id)
        from public.agent_spec_source_validities v
        join public.agent_review_cases c on c.id=v.source_review_case_id and c.status='APPROVED'
        where v.mmv_id=mmv and v.market='BR' and v.status='VERIFIED'
          and my between v.valid_from_my and least(v.checked_through_my,coalesce(v.valid_until_my,v.checked_through_my)));
      eligible:=not stage_blocked and canonical->>'reviewBlocked'='false' and evidence is not null;
      reason:=case when stage_blocked or canonical->>'reviewBlocked'='true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when eligible then 'SPEC_PAID_AUTHORIZATION_REQUIRED' else 'SPEC_SOURCE_NOT_APPLICABLE' end;
    end if;
    -- Price and Spec do not share downstream evidence; a change in one does not invalidate the other.
    evidence:=jsonb_build_array(receipt,canonical->'reviewBlocked',stage_reviews,evidence);
  else
    return null;
  end if;
  return jsonb_build_object('target',target,'brand',scope_brand,'eligibility',coalesce(eligible,false),
    'reason',reason,'evidenceVersion',md5(jsonb_build_array(p_agent,scope_brand,target,p_handoff,evidence)::text));
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_edit_flight_policy(p_expected bigint, p_actor uuid, p_reason text, p_changes jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  current_policy public.qa_execution_policy_revisions;
  admission_enabled boolean;
  next_mode text;
  next_paused boolean;
  next_gate boolean;
  next_month numeric;
  next_day numeric;
  next_agent_day numeric;
  next_slots numeric;
  next_version bigint;
  violated_constraint text;
begin
  select enabled into strict admission_enabled from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id = p_actor and status = 'active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;

  select * into strict current_policy from public.qa_execution_policy_revisions order by version desc limit 1;
  if current_policy.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_changes) is distinct from 'object' then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  next_mode := current_policy.mode;
  next_paused := current_policy.paused;
  next_gate := admission_enabled;
  next_month := current_policy.month_usd;
  next_day := current_policy.day_usd;
  next_agent_day := current_policy.agent_day_usd;
  next_slots := current_policy.global_slots;

  if p_changes ? 'mode' and p_changes ? 'paused'
    and p_changes - array['mode','paused','aiGate'] = '{}'::jsonb then
    next_mode := p_changes->>'mode';
    if next_mode is null or next_mode not in ('DISABLED','SHADOW','SUPERVISED','AUTONOMOUS') then
      raise exception 'COST_POLICY_MODE_DENIED';
    end if;
    if jsonb_typeof(p_changes->'paused') is distinct from 'boolean' then
      raise exception 'COST_POLICY_EDIT_INVALID';
    end if;
    next_paused := (p_changes->>'paused')::boolean;
    if p_changes ? 'aiGate' then
      if jsonb_typeof(p_changes->'aiGate') is distinct from 'boolean' then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
      next_gate:=(p_changes->>'aiGate')::boolean;
    end if;
  elsif p_changes ?& array['monthUsd','dayUsd','agentDayUsd','globalSlots']
    and p_changes - array['monthUsd','dayUsd','agentDayUsd','globalSlots'] = '{}'::jsonb then
    if exists (select 1 from jsonb_each(p_changes) e where jsonb_typeof(e.value) <> 'number') then
      raise exception 'COST_POLICY_EDIT_INVALID';
    end if;
    if admission_enabled then raise exception 'COST_POLICY_EDIT_LOCKED'; end if;
    next_month := (p_changes->>'monthUsd')::numeric;
    next_day := (p_changes->>'dayUsd')::numeric;
    next_agent_day := (p_changes->>'agentDayUsd')::numeric;
    next_slots := (p_changes->>'globalSlots')::numeric;
  else
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  if next_month>10 or next_day>1 or next_agent_day>0.5 or next_slots<>1 then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;
  -- Check input precision before the column casts could round it.
  if next_slots <> trunc(next_slots)
    or next_month <> trunc(next_month,6) or next_day <> trunc(next_day,6)
    or next_agent_day <> trunc(next_agent_day,6) then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  begin
    insert into public.qa_execution_policy_revisions(
      mode, paused, month_usd, day_usd, agent_day_usd, global_slots, brand_slots, profiles, actor_id, reason
    ) values (
      next_mode, next_paused, next_month, next_day, next_agent_day, next_slots::integer,
      current_policy.brand_slots, current_policy.profiles||jsonb_build_object('operationalChange',
        jsonb_build_object('previousRevision',current_policy.version,'before',jsonb_build_object('mode',current_policy.mode,'paused',current_policy.paused,'aiGate',admission_enabled),
          'after',jsonb_build_object('mode',next_mode,'paused',next_paused,'aiGate',next_gate))), p_actor, btrim(p_reason)
    ) returning version into next_version;
  exception
    when numeric_value_out_of_range then raise exception 'COST_POLICY_EDIT_INVALID';
    when check_violation then
      get stacked diagnostics violated_constraint = CONSTRAINT_NAME;
      if violated_constraint = 'qa_execution_policy_revisions_admin_envelope_check' then
        raise exception 'COST_POLICY_EDIT_INVALID';
      end if;
      raise;
  end;
  update public.qa_budget_policy set enabled=next_gate where singleton;
  return next_version;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_edit_agent_control(p_expected bigint, p_actor uuid, p_reason text, p_agent text, p_enabled boolean)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; v bigint; cfg jsonb; before_value boolean;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if public.qa_s28_controlled_agent(p_agent) is distinct from p_agent or p_agent is null
    or p_enabled is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  before_value:=public.qa_s28_agent_enabled(p.profiles,p_agent);
  if before_value=p_enabled then return p.version; end if;
  cfg:=coalesce(p.profiles->'agentControls','{}'::jsonb)||jsonb_build_object(p_agent,p_enabled);
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values (p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('agentControls',cfg,'agentControlChange',
      jsonb_build_object('previousRevision',p.version,'agent',p_agent,'before',before_value,'after',p_enabled)),
    p_actor,btrim(p_reason)) returning version into v;
  return v;
end $function$;

