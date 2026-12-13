-- Correct the existing batch guard; Spec still requires its exact zero-provider frozen scope.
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



    if stage='SPEC_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target';
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',(frozen_entry->>'wire')::jsonb->>'technicalSha256',(frozen_entry->>'wire')::jsonb->>'pdfSha256')::text);
      select * into job from public.agent_jobs where job_type=stage and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion'
          or not public.qa_s28b_spec_source_entry_valid(frozen_entry,true) then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,SPEC_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status in ('UNKNOWN','PENDING') and q.job_type=stage and q.input#>>'{s28Planner,target,productId}'=scope#>>'{target,productId}')
          then 'PRIOR_SPEC_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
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
end $function$
;
