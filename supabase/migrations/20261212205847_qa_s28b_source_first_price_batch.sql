-- QA: add source-first Price to the existing zero-provider batch. No financial admission is bypassed: provider calls and USD ceiling are exactly zero.
CREATE OR REPLACE FUNCTION public.qa_s28_authorize_fipe_batch(p_expected bigint, p_actor uuid, p_approval uuid, p_entries jsonb, p_reason text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; v bigint; item jsonb; receipt jsonb; stage text;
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
    stage:=coalesce(item->>'agent','FIPE_DISCOVERY');
    if stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE')
      or not public.qa_s28_agent_enabled(p.profiles,stage)
      or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false)
    then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    receipt:=public.qa_s28b_fipe_proposal((item->>'mmvId')::uuid);
    if stage='PRICE_INTELLIGENCE' then
      if p.profiles#>>'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maximumExposureUsd}' is distinct from '0'
        or p.profiles#>>'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maxInputTokens}' is distinct from '0'
        or p.profiles#>>'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maxOutputTokens}' is distinct from '0'
        or (item->>'hash') is distinct from encode(sha256(convert_to(item->>'wire','UTF8')),'hex')
        or (item->>'wire')::jsonb->>'kind' is distinct from 'PRICE_SOURCE_FIRST'
        or (item->>'wire')::jsonb->>'maximumProviderCalls' is distinct from '0'
        or (item->>'wire')::jsonb->>'maximumUsd' is distinct from '0'
        or (item->>'wire')::jsonb->'target' is distinct from item->'target'
      then raise exception 'PRICE_SOURCE_FIRST_ENVELOPE_INVALID'; end if;
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',item->'target',null);
      if receipt->>'eligibility' is distinct from 'true' then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
      receipt:=receipt||jsonb_build_object('eligibility','ELIGIBLE','reviewBlocked',false);
    end if;
    if stage='PRODUCT_YEAR' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',receipt->'target',null);
      if receipt->>'eligibility' is distinct from 'true' then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
      receipt:=receipt||jsonb_build_object('eligibility','ELIGIBLE','reviewBlocked',false);
    end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_advance_fipe_batch(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  item jsonb; receipt jsonb; proposal jsonb; response jsonb; outcomes jsonb:='[]';
  approval text:=p.profiles#>>'{fipePilot,approval}';
  actor uuid:=(p.profiles#>>'{fipePilot,actorId}')::uuid;
  prior public.agent_jobs; recover public.agent_jobs; outcome text; scope_id text; stage text;
begin
  if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
  then return; end if;
  for item in select value from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') loop
    scope_id:=item->>'mmvId';
    stage:=coalesce(item->>'agent','FIPE_DISCOVERY');
    select * into prior from public.agent_jobs j where j.job_type=stage
      and j.input#>>'{s28Planner,batchApproval}'=approval and j.input->>'mmvId'=scope_id;
    if prior.id is not null then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'jobId',prior.id,
        'outcome',prior.status,'runId',prior.run_id,'error',prior.error));
      continue;
    end if;
    receipt:=public.qa_s28b_fipe_proposal(scope_id::uuid);
    if stage='PRICE_INTELLIGENCE' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',item->'target',null);
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility',
        case when receipt->>'eligibility'='true' then 'ELIGIBLE' else receipt->>'reason' end);
    end if;
    if stage='PRODUCT_YEAR' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',receipt->'target',null);
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility',
        case when receipt->>'eligibility'='true' then 'ELIGIBLE' else receipt->>'reason' end);
    end if;
    outcome:=case
      when receipt is null or not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false) then 'SCOPE_CHANGED'
      when receipt->>'reviewBlocked' is distinct from 'false' then 'REVIEW_BLOCKED'
      when receipt->>'eligibility' is distinct from 'ELIGIBLE' then 'NO_LONGER_ELIGIBLE'
      when receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion' then 'STALE_EVIDENCE'
    end;
    if outcome is null and stage in ('PRODUCT_YEAR','PRICE_INTELLIGENCE') then
      proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','state','READY',
        'priority','P1','reason','AUTHORIZED_EXISTING_EVIDENCE_REUSE',
        'idempotencyKey',encode(sha256(convert_to('s28b:BR:'||stage||':'||scope_id||':'||
          (item->>'evidenceVersion'),'UTF8')),'hex'),'target',receipt->'target','brand',upper(receipt->>'brand'),
        'evidenceVersion',item->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
      response:=public.qa_s28b_materialize_work(p.version,proposal,actor,false);
      outcome:=response#>>'{outcomes,0,outcome}';
      if outcome='MATERIALIZED' then return; end if;
    end if;
    if outcome is null then
      -- Reuse the same job for at most one recovery across approved batches.
      -- Generic errors and already recorded runs cannot be safely replayed.
      select j.* into recover from public.agent_jobs j
      where j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.status='FAILED' and j.run_id is null
        and j.input->>'allowMyFallback'='false'
        and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
        and j.input#>>'{s28Planner,attempts}'='1'
        and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||scope_id||':'||(item->>'evidenceVersion'))
        and j.error->>'code' in ('FIPE_HTTP_502','FIPE_HTTP_503','FIPE_HTTP_504','FIPE_REQUEST_TIMEOUT','FIPE_NETWORK_TRANSIENT')
        and exists(select from public.qa_execution_policy_revisions old
          cross join lateral jsonb_array_elements(old.profiles#>'{fipePilot,outcomes}') as previous(entry)
          where old.profiles#>>'{fipePilot,approval}'=j.input#>>'{s28Planner,batchApproval}'
            and old.profiles#>>'{fipePilot,status}'='CLOSED'
            and previous.entry->>'jobId'=j.id::text and previous.entry->>'outcome'='FAILED')
        and not exists(select from public.agent_spend_reservations a where a.job_id=j.id)
        and not exists(select from public.agent_runs ar where ar.input->>'jobId'=j.id::text)
      for update;
      if found then
        update public.agent_jobs j set status='QUEUED',claimed_at=null,completed_at=null,updated_at=now(),
          error=null,input=jsonb_set(j.input,'{s28Planner}',(j.input->'s28Planner')||jsonb_build_object(
            'batchApproval',approval,'policyRevision',p.version,'attempts',2,'actorId',actor,
            'recovery',jsonb_build_object('previousApproval',j.input#>>'{s28Planner,batchApproval}',
              'failedAt',j.completed_at,'error',j.error)))
        where j.id=recover.id;
        return;
      end if;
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
    actor,'FIPE/MY/Price source-first: fechamento automático do escopo autorizado');
end $function$;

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
      and (j.job_type='FIPE_DISCOVERY' or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
        or (j.job_type='PRICE_INTELLIGENCE' and j.input->>'provider'='source-first'))
      and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        where coalesce(e->>'agent','FIPE_DISCOVERY')=j.job_type and e->>'mmvId'=j.input->>'mmvId')
      and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE') or j.input->>'allowMyFallback'='false')
      and public.qa_s28_fipe_batch_contains(p,j.input->>'mmvId',j.input#>>'{s28Planner,evidenceVersion}')
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE') or j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(j.input#>>'{s28Planner,evidenceVersion}')))
      and (j.job_type<>'PRICE_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'hash'=j.input->>'expectedRequestHash'
          and e->>'wire'=j.input#>>'{frozenPrice,wire}' and e->'target'=j.input#>'{s28Planner,target}'
          and r->>'eligibility'='true' and r->>'evidenceVersion'=e->>'evidenceVersion'))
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
  if not p_simulate and (p.mode<>'SUPERVISED' or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' not in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE')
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


    if stage='PRICE_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target'
          and value->>'evidenceVersion'=candidate->>'evidenceVersion';
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion',frozen_entry->>'hash')::text);
      job_id:=null;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion' or frozen_entry is null then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,PRICE_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when exists(select from public.agent_jobs q where q.job_type=stage and q.input#>>'{s28Planner,scopeKey}'=proposal_key) then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status='UNKNOWN' and q.input#>>'{frozenPrice,productId}'=scope#>>'{target,productId}') then 'PRIOR_PRICE_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'target',scope->'target','evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'batchApproval',p.profiles#>>'{fipePilot,approval}','priority',candidate->>'priority',
          'attempts',1,'actorId',p_actor,'reason','PRICE_SOURCE_FIRST_ZERO_PROVIDER');
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),
          jsonb_build_object('provider','source-first','mmvId',scope#>>'{target,mmvId}',
            'expectedRequestHash',frozen_entry->>'hash','persistFindings',true,'s28Planner',metadata,
            'frozenPrice',(scope->'target')||jsonb_build_object('wire',frozen_entry->>'wire','policyRevision',p.version,
              'evidenceVersion',scope->>'evidenceVersion')),p_actor) returning id into job_id;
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

CREATE OR REPLACE FUNCTION public.qa_s28b_reassess_completed_job(p_job uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs; m public.catalog_mmvs; p public.qa_execution_policy_revisions;
  next_stages jsonb:='[]'; pr record; receipt jsonb; stage text; decision text; actor uuid;
  proposal jsonb; dispatch jsonb; year_scope int; review_receipt jsonb;
begin
  select * into strict j from public.agent_jobs where id=p_job for update;
  if j.status<>'COMPLETED' or j.job_type not in ('PRODUCT_YEAR','FIPE_DISCOVERY','PRICE_INTELLIGENCE')
    or j.run_id is null then raise exception 'AGENT_COMPLETED_JOB_REQUIRED'; end if;
  select * into strict m from public.catalog_mmvs where id=(j.input->>'mmvId')::uuid;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if j.job_type='PRODUCT_YEAR' then
    select (f.subject->>'modelYear')::int,ar.decision,ar.reviewed_by,
      jsonb_build_object('id',ar.id,'findingId',f.id,'decision',ar.decision)
      into year_scope,decision,actor,review_receipt
    from public.agent_findings f left join lateral (
      select ar0.id,ar0.decision,ar0.reviewed_by from public.agent_reviews ar0 where ar0.finding_id=f.id
      order by ar0.created_at desc,ar0.id desc limit 1
    ) ar on true where f.run_id=j.run_id and f.subject->>'mmvId'=m.id::text
    order by f.created_at desc,f.id desc limit 1;
  end if;
  if j.job_type='PRICE_INTELLIGENCE' then
    year_scope:=(j.input#>>'{frozenPrice,modelYear}')::int; actor:=j.created_by;
  end if;
  if decision in ('REJECT','DEFER') then
    next_stages:=jsonb_build_array(jsonb_build_object('mmvId',m.id,'modelYear',year_scope,
      'reason',case decision when 'REJECT' then 'UPSTREAM_REVIEW_REJECTED' else 'UPSTREAM_REVIEW_POSTPONED' end,
      'materialized',false));
  else
    for pr in select id,model_year from public.products where mmv_id=m.id and is_active
      and (j.job_type='FIPE_DISCOVERY' or model_year=year_scope) order by id loop
      foreach stage in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
        receipt:=public.qa_s28b_stage_proposal(stage,m.brand,jsonb_build_object(
          'mmvId',m.id,'model',m.model,'version',m.official_version_label,
          'productId',pr.id::text,'modelYear',pr.model_year),null);
        dispatch:=jsonb_build_object('outcome',case
          when not public.qa_s28_agent_enabled(p.profiles,stage) then 'AGENT_DISABLED'
          when p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') then 'OPERATIONAL_MODE_PAUSED'
          when not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false) then 'PLANNER_STAGE_DISABLED'
          else 'ADMISSION_REQUIRED' end);
        if receipt->>'eligibility'='true' and p.mode='SUPERVISED' and not p.paused
          and public.qa_s28_agent_enabled(p.profiles,stage)
          and coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false)
          and actor is not null then
          proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','brand',upper(m.brand),
            'state','READY','priority',p.profiles#>>array['brandPlanner','priorityByStage',stage],
            'reason','CANONICAL_MY_REVIEW_APPLIED','target',receipt->'target',
            'evidenceVersion',receipt->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,
            'idempotencyKey',encode(sha256(convert_to(jsonb_build_array(stage,receipt->'target',
              receipt->>'evidenceVersion')::text,'UTF8')),'hex')));
          dispatch:=public.qa_s28b_materialize_work(p.version,proposal,actor,false);
        end if;
        next_stages:=next_stages||jsonb_build_array(coalesce(receipt,'{}'::jsonb)||
          jsonb_build_object('agent',stage,'dispatch',dispatch));
      end loop;
    end loop;
    if next_stages='[]'::jsonb then next_stages:=jsonb_build_array(jsonb_build_object(
      'reason','CANONICAL_MY_REVIEW_REQUIRED','mmvId',m.id,'materialized',false)); end if;
  end if;
  if j.input#>'{s28Planner,downstream}' is distinct from next_stages then
    update public.agent_jobs set input=jsonb_set(input,'{s28Planner,downstream}',next_stages) where id=j.id;
  end if;
  if review_receipt->>'id' is not null and j.input#>'{s28Planner,reviewReceipt}' is distinct from review_receipt then
    update public.agent_jobs set input=jsonb_set(input,'{s28Planner,reviewReceipt}',review_receipt) where id=j.id;
  end if;
  return next_stages;
end $function$;
