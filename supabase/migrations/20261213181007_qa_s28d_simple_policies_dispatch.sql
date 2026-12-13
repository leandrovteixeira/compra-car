-- QA only; no activation, budget alteration, queue or financial authorization.
set local lock_timeout='5s';
create or replace function public.qa_s28_toggle_flight_control(
  p_expected bigint,p_actor uuid,p_kind text,p_key text,p_enabled boolean
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; cfg jsonb; agents text[]; mode text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_enabled is null or p_key is null or p_kind is null then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  if p_kind='agent' then
    return public.qa_s28_edit_agent_control(p_expected,p_actor,'Flight Control: switch de agente salvo diretamente',p_key,p_enabled);
  elsif p_kind='brand' then
    cfg:=p.profiles#>array['brandControls',upper(btrim(p_key))];
    select array_agg(a) into agents from unnest(array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) a
      where cfg#>>array['agents',a]='true';
    -- A previously unconfigured/off-only form is not an invisible second OFF switch.
    if agents is null then agents:=array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']; end if;
    mode:=coalesce(cfg->>'mode','SUPERVISED');
    if mode in ('DISABLED','SHADOW') then mode:='SUPERVISED'; end if;
    return public.qa_s28_edit_brand_control(p_expected,p_actor,p_key,p_enabled,mode,agents);
  end if;
  raise exception 'COST_POLICY_EDIT_INVALID';
end $$;
revoke all on function public.qa_s28_toggle_flight_control(bigint,uuid,text,text,boolean) from public,anon,authenticated;
grant execute on function public.qa_s28_toggle_flight_control(bigint,uuid,text,text,boolean) to service_role;

-- A read projection of real queued jobs, not a second queue or synthetic job state.
create or replace function public.qa_s28_flight_job_blocks(p_jobs uuid[]) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_object_agg(j.id::text,case
    when public.qa_s28_job_start_allowed(latest.p,j) then null
    when (latest.p).paused then 'GLOBAL_PAUSED'
    when (latest.p).mode='DISABLED' then 'GLOBAL_DISABLED'
    when (latest.p).mode='SHADOW' then 'SHADOW_PLAN_ONLY'
    when not public.qa_s28_agent_enabled((latest.p).profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end) then 'AGENT_DISABLED'
    when (latest.p).profiles#>>array['brandControls',upper(btrim(j.brand)),'enabled'] is distinct from 'true' then 'BRAND_DISABLED'
    when (latest.p).profiles#>>array['brandControls',upper(btrim(j.brand)),'agents',case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end] is distinct from 'true' then 'BRAND_AGENT_DISABLED'
    when not exists(select from public.qa_budget_policy where singleton and enabled)
      and j.job_type not in ('FIPE_DISCOVERY','SOURCE_MONITOR') and j.input->>'provider' is distinct from 'reused-evidence'
      and j.input->>'provider' is distinct from 'source-first' then 'AI_GATE_OFF'
    else 'DEPENDENCY_OR_ADMISSION_REQUIRED' end),'{}'::jsonb)
  from public.agent_jobs j cross join lateral (select p from public.qa_execution_policy_revisions p order by version desc limit 1) latest
  where j.id=any(p_jobs) and j.status='QUEUED';
$$;
revoke all on function public.qa_s28_flight_job_blocks(uuid[]) from public,anon,authenticated;
grant execute on function public.qa_s28_flight_job_blocks(uuid[]) to service_role;
CREATE OR REPLACE FUNCTION public.qa_s28b_fipe_proposal(p_mmv uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'target',jsonb_build_object('mmvId',m.id,'model',m.model,'version',m.official_version_label,
      'modelYear',null,'productId',null),
    'brand',m.brand,'eligibility',e.eligibility,
    'reviewBlocked',reviews.blocked,
    'evidenceVersion',md5(jsonb_build_array(to_jsonb(m),e.eligibility,reviews.evidence,
      (select jsonb_agg(to_jsonb(y) order by y.id) from public.catalog_mmv_model_years y where y.mmv_id=m.id),
      (select jsonb_agg(to_jsonb(f) order by f.fipe_code) from public.catalog_mmv_fipe_mappings f where f.mmv_id=m.id)
    )::text)
  )
  from public.catalog_mmvs m
  join public.agent_my_launch_eligibility e on e.mmv_id=m.id
  cross join lateral (
    select coalesce(bool_or(
        case when c.id is not null then c.status<>'APPROVED'
          else coalesce(r.decision,'WAITING')<>'ACCEPT' end),false) as blocked,
      jsonb_agg(jsonb_build_array(f.id,f.fingerprint,c.id,c.revision,c.status,r.id,r.decision)
        order by f.id,c.id) as evidence
    from public.agent_findings f
    join public.agent_runs source_run on source_run.id=f.run_id
    left join lateral (
      select ar.id,ar.decision from public.agent_reviews ar
      where ar.finding_id=f.id order by ar.created_at desc,ar.id desc limit 1
    ) r on true
    left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text
    where f.requires_review and source_run.agent_type not in ('PRODUCT_YEAR','MODEL_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and (
      f.subject->>'mmvId'=m.id::text or f.subject_key=m.id::text
    )
  ) reviews
  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';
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
    -- The eight agentControls switches own admission; enabledStages is legacy planning metadata.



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
          else 'ADMISSION_REQUIRED' end);
        if receipt->>'eligibility'='true' and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
          and public.qa_s28_agent_enabled(p.profiles,stage)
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

CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select not exists(select from public.agent_jobs running where running.status='RUNNING' and running.id<>j.id)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or public.qa_s28_brand_policy_reason(p,j.brand,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end,
        not coalesce((j.job_type in ('FIPE_DISCOVERY','SOURCE_MONITOR') or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence') or (j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and j.input->>'provider'='source-first')),false))
        ='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
    and public.qa_s28_agent_enabled(p.profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or j.job_type in ('FIPE_DISCOVERY','SOURCE_MONITOR')
      or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
      or (j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and j.input->>'provider'='source-first')
      or (exists(select from public.qa_budget_policy where singleton and enabled)
        and exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status='PENDING'
          and r.amount_usd>0 and r.amount_usd<=p.agent_day_usd)))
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

CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare job_id uuid; p public.qa_execution_policy_revisions; review_job record;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb; connector record; monitor public.agent_jobs;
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
      update public.agent_jobs set input=jsonb_set(
        case when input#>'{s28Planner,reviewReplanError}' is not null then
          jsonb_set(input,'{s28Planner,replanHistory}',coalesce(input#>'{s28Planner,replanHistory}','[]'::jsonb)||
            jsonb_build_array((input#>'{s28Planner,reviewReplanError}')||jsonb_build_object('resolvedAt',now())))
            #- '{s28Planner,reviewReplanError}'
          else input end,
        '{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),updated_at=now()
        where id=review_job.id;
    exception when others then
      update public.agent_jobs set input=jsonb_set(jsonb_set(input,'{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),
        '{s28Planner,reviewReplanError}',jsonb_build_object('code',SQLSTATE,'stage','EVENT_REPLAN','checkpoint',review_job.checkpoint,'at',now())),
        updated_at=now() where id=review_job.id;
    end;
  end loop;
  -- Reuse the existing materializer for bounded FIPE -> deterministic MY work.
  -- Human waits are not jobs in RUNNING and never pause independent MMVs.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then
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
        if public.qa_s28_brand_policy_reason(p,m.brand,plan_stage,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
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
        if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then exit; end if;
      end loop;
      if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then exit; end if;
    end loop;
  end if;

  -- Incremental deterministic Brand work uses the existing SOURCE_MONITOR transport.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then
    select t.brand,c.id,c.fingerprint into connector
      from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
      where c.status='ACTIVE' and t.market='BR'
        and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR'
          and upper(btrim(j.brand))=upper(btrim(t.brand))
          and (j.status in ('RUNNING','QUEUED') or (j.created_at>now()-interval '24 hours'
            and j.input#>>'{s28Planner,evidenceVersion}'=c.fingerprint)))
      order by t.brand,c.id limit 1;
    if found then
      monitor:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
      update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
        'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER',
        'evidenceVersion',connector.fingerprint,'policyRevision',p.version,'attempts',1,'priority','P2',
        'connectorId',connector.id)) where id=monitor.id;
    end if;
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
  order by case j.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 when 'P2' then 2 else 3 end,j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $function$;

CREATE OR REPLACE FUNCTION public.enqueue_ai_jobs_for_source_changes(p_monitor_job_id uuid, p_brand text, p_created_by uuid, p_change_count integer)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare confirmed_count integer := 0;
begin
  -- A zero-provider source observation cannot implicitly open paid research.
  if exists(select from public.agent_jobs j where j.id=p_monitor_job_id
    and j.input#>>'{s28Planner,reason}'='BRAND_SOURCE_MONITOR_ZERO_PROVIDER') then return 0; end if;
  select count(*) into confirmed_count from public.agent_source_change_events
   where consumed_by_job_id is null and market='BR'
    and lower(btrim(brand))=lower(btrim(p_brand))
    and confirmation_status='CONFIRMED' and change_type<>'FIRST_OBSERVATION';
  if confirmed_count<=0 or p_change_count<=0 then return 0; end if;
  update public.agent_source_change_events set consumed_by_job_id=p_monitor_job_id
    where consumed_by_job_id is null and market='BR'
      and lower(btrim(brand))=lower(btrim(p_brand))
      and confirmation_status='CONFIRMED' and change_type<>'FIRST_OBSERVATION';
  update public.agent_mmv_launch_watch q set next_check_at=now(),updated_at=now()
    from public.catalog_mmvs m
    where q.mmv_id=m.id and m.market='BR' and q.enabled
      and q.launch_state='AWAITING_LAUNCH' and lower(btrim(m.brand))=lower(btrim(p_brand));
  return public.qa_enqueue_due_mmv_launch_checks(12);
end $function$;

