-- Preserve prior replan failures while separating active incidents from resolved history.
set local lock_timeout='5s';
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

