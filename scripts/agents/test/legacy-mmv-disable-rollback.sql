-- QA ONLY. Restore pre-hotfix functions, remove hooks, retain all audit records and links.
-- Stop the reconciliation path; do NOT undo reviewed canonical decisions or product data.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare replan_revision text; replan_stage text; replan_state text; replan_context text; checkpoint text; job_id uuid; p public.qa_execution_policy_revisions; review_job public.agent_jobs;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb; connector record; monitor public.agent_jobs; handoff record;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') then
    perform public.qa_s28e_tick(p);
    if exists(select from public.qa_s28e_windows where agent='WATCHER' and scanned_at=now()) then
      perform public.watcher_enqueue_schedule_job('motor1-br-pilot',last_at)
        from (select distinct last_at from public.qa_s28e_windows where agent='WATCHER' and scanned_at=now()) slots;
    end if;
  end if;
  if (p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS')) and not public.qa_s28_fipe_batch_open(p)
    and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  perform public.qa_s28g_reconcile(p);
  -- A running job owns the single slot. Its completion wakes the next pass.
  if exists(select from public.agent_jobs where status='RUNNING') then return;end if;
  if exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
  if not p.paused and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then
    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j)) then return; end if;
    perform public.qa_s28k_dependencies(p);
    perform public.qa_s28h_hour(p);
  end if;
  -- Bound selection BEFORE evaluating complex fingerprints. Metadata is not an input revision.
  replan_revision:=public.qa_s28l_replan_revision(p);
  for review_job in
    select j.* from public.agent_jobs j
    where j.job_type in ('PRODUCT_YEAR','FIPE_DISCOVERY') and j.status='COMPLETED'
      and j.run_id is not null and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input->>'mmvId' is not null
      and p.profiles#>>array['brandControls',upper(btrim(j.brand)),'enabled']='true'
      and j.input#>>'{s28Planner,replanInputRevision}' is distinct from replan_revision
      and coalesce((j.input#>>'{s28Planner,replanRetryAt}')::timestamptz,'-infinity'::timestamptz)<=now()
    order by coalesce((j.input#>>'{s28Planner,replanCheckedAt}')::timestamptz,j.created_at),j.id
    limit 1 for update of j skip locked
  loop
    begin
      checkpoint:=null;
      replan_stage:='REPLAN_FINGERPRINT';
      checkpoint:=public.qa_s28b_replan_fingerprint(review_job);
      if review_job.input#>>'{s28Planner,replanCheckpoint}' is distinct from checkpoint then
        replan_stage:='REPLAN_REASSESS';
        perform public.qa_s28b_reassess_completed_job(review_job.id);
      end if;
      update public.agent_jobs set input=jsonb_set(input,'{s28Planner}',
        ((input->'s28Planner') - 'reviewReplanError' - 'replanRetryAt') ||
        jsonb_build_object('replanCheckpoint',checkpoint,'replanInputRevision',replan_revision,
          'replanCheckedAt',now(),'replanHistory',coalesce(input#>'{s28Planner,replanHistory}','[]'::jsonb) ||
          case when input#>'{s28Planner,reviewReplanError}' is not null then
            jsonb_build_array((input#>'{s28Planner,reviewReplanError}')||jsonb_build_object('resolvedAt',now()))
            else '[]'::jsonb end)),updated_at=now() where id=review_job.id;
    exception when query_canceled or others then
      get stacked diagnostics replan_state=returned_sqlstate,replan_context=pg_exception_context;
      -- Keep the last successful checkpoint; failed work remains retryable and moves behind peers.
      update public.agent_jobs set input=jsonb_set(input,'{s28Planner}',
        (input->'s28Planner')||jsonb_build_object('replanCheckedAt',now(),'replanRetryAt',now()+interval '1 minute',
          'reviewReplanError',jsonb_build_object('code',replan_state,'stage',replan_stage,
            'checkpoint',checkpoint,'at',now()))),updated_at=now() where id=review_job.id;
      raise log 'QA_PLANNER_STAGE_FAILED sqlstate=% stage=% job=%',replan_state,replan_stage,review_job.id;
    end;
  end loop;
  -- Do not reuse the per-job fingerprint as the whole-planner checkpoint.
  checkpoint:=public.qa_s28e_checkpoint(p);
  -- Changes to the connector or the scheduled Brand refresh authorize an official read.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs where status='RUNNING') then
    if public.qa_s28_brand_policy_reason(p,'Ford','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and not exists(select from public.agent_jobs j where j.input->>'fordConfigurator'='true'
        and (j.status in ('QUEUED','RUNNING') or j.created_at>=coalesce((select w.last_at from public.qa_s28e_windows w
          where w.agent='BRAND_CONNECTOR' and w.brand='FORD' and w.scanned_at is not null),'-infinity'::timestamptz))) then
      select ar.id into handoff from public.agent_runs ar
        where ar.agent_type='BRAND_CONNECTOR' and ar.brand='Ford' and ar.market='BR' and ar.status='COMPLETED'
          and ar.input->>'classificationRevision' is null and exists(select from public.agent_findings f where f.run_id=ar.id
            and f.finding_type in ('NEW_BRAND_CONNECTOR','CONNECTOR_DRIFT','CONNECTOR_HEALTHY'))
        order by ar.completed_at desc limit 1;
      if found then
        insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
        values('BRAND_CONNECTOR','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
          'brandIdentitySourceRunId',handoff.id,'fordConfigurator',true,'s28Planner',jsonb_build_object(
          'origin','S28B_BRAND_PLANNER','priority','P1','policyRevision',p.version,
          'reason','FORD_CONFIGURATOR','maximumProviderCalls',0,'maximumUsd',0)));
      end if;
    end if;
    perform public.qa_s28e_ford_price(p);
    perform public.qa_s28e_verified_specs(p);
  end if;
  -- Official classified evidence uses the same queue, switches and Worker poll.
  -- No connector activation or per-URL human approval is required within an already approved official origin.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs a where a.status='RUNNING' or
      (a.status='QUEUED' and public.qa_s28_job_start_allowed(p,a) and (public.qa_s28e_open(p,a) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    select r.id,r.input->>'classificationFingerprint' as evidence,'MMV_DISCOVERY'::text as kind
      into handoff from public.agent_runs r
      where r.agent_type='BRAND_CONNECTOR' and r.status='COMPLETED' and r.brand='Ford' and r.market='BR'
        and r.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
        and public.qa_s28_brand_policy_reason(p,r.brand,'MMV_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY')
        and not exists(select from public.agent_jobs prior where prior.job_type='MMV_DISCOVERY'
          and prior.input->>'provider'='classified-sources'
          and prior.input#>>'{s28Planner,evidenceVersion}'=r.input->>'classificationFingerprint')
      order by r.completed_at desc,r.id limit 1;
    if found then
      insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
      values('MMV_DISCOVERY','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
        'classifiedBrandRunId',handoff.id,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
          'reason','OFFICIAL_CLASSIFIED_BRAND_HANDOFF','evidenceVersion',handoff.evidence,
          'policyRevision',p.version,'priority','P1','maximumProviderCalls',0,'maximumUsd',0)));
    elsif public.qa_s28_brand_policy_reason(p,'Ford','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR') then
      select r.id into handoff from public.agent_runs r
      where r.agent_type='BRAND_CONNECTOR' and r.status='COMPLETED' and r.brand='Ford' and r.market='BR'
        and case when r.summary->>'productPagesVerified' ~ '^[0-9]{1,6}$' then (r.summary->>'productPagesVerified')::integer>0 else false end
        and r.input->>'classificationRevision' is null
        and not exists(select from public.agent_jobs prior where prior.job_type='BRAND_CONNECTOR'
          and prior.input->>'brandIdentitySourceRunId'=r.id::text and prior.input->>'provider'='classified-sources')
      order by r.completed_at desc,r.id limit 1;
      if found then
        insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
        values('BRAND_CONNECTOR','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
          'brandIdentitySourceRunId',handoff.id,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
            'reason','CLASSIFY_EXISTING_OFFICIAL_SOURCES','policyRevision',p.version,'priority','P1',
            'maximumProviderCalls',0,'maximumUsd',0)));
      end if;
    end if;
  end if;
  -- Reuse the existing materializer for bounded FIPE -> deterministic MY work.
  -- Human waits are not jobs in RUNNING and never pause independent MMVs.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    for m in
      select cm.* from public.catalog_mmvs cm
      cross join lateral (select public.qa_s28b_fipe_proposal(cm.id) as receipt) fp
      cross join lateral (select public.qa_s28b_stage_proposal('PRODUCT_YEAR',cm.brand,fp.receipt->'target',null) as receipt) yp
      where cm.market='BR' and cm.status='ACTIVE'
        and (public.qa_s28_brand_policy_reason(p,cm.brand,'FIPE_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
          or public.qa_s28_brand_policy_reason(p,cm.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
        and (not exists(select from public.catalog_mmv_model_years y where y.mmv_id=cm.id) or not exists(select from public.catalog_mmv_fipe_mappings map where map.mmv_id=cm.id and map.status='CONFIRMED') or public.qa_s28g_has_new_year(cm.id)
         or fp.receipt->>'monitorConfirmed'='true')
        and ((fp.receipt->>'eligibility'='ELIGIBLE' and fp.receipt->>'reviewBlocked'='false' and not exists(select from public.agent_jobs recent where recent.job_type='FIPE_DISCOVERY' and recent.status='COMPLETED' and recent.input->>'mmvId'=cm.id::text and recent.completed_at>=coalesce((fp.receipt->>'fipeWindow')::timestamptz,now()-interval '30 days')) and not exists(select from public.agent_jobs prior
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
        if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then exit; end if;
      end loop;
      if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then exit; end if;
    end loop;
  end if;

  -- Incremental deterministic Brand work uses the existing SOURCE_MONITOR transport.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    select t.brand,c.id,c.fingerprint into connector
      from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
      where c.status='ACTIVE' and t.market='BR'
        and exists(select from public.qa_s28e_windows w where w.agent='BRAND_CONNECTOR'
          and w.brand=upper(btrim(t.brand)) and now()<w.scanned_at+interval '1 hour' and w.scanned_at is not null
          and not exists(select from public.agent_jobs done where done.job_type='SOURCE_MONITOR'
            and upper(done.brand)=w.brand and done.created_at>=w.last_at))
        and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR'
          and upper(btrim(j.brand))=upper(btrim(t.brand))
          and (j.status in ('RUNNING','QUEUED') or (j.created_at>now()-interval '6 hours'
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

  perform public.qa_s28f_plan(p);
  if checkpoint is not null and not exists(select from public.agent_jobs where updated_at>=now()) then
    update public.qa_s28e_windows set planner_checkpoint=checkpoint where planner_checkpoint is distinct from checkpoint;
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
  where j.status='QUEUED' and public.qa_s28_job_start_allowed(p,j) and (public.qa_s28e_open(p,j) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false))
  order by case j.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 when 'P2' then 2 else 3 end,j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_review_state(kind text, ref uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.qa_review_archive_batches;entry public.qa_review_archive_entries;f public.agent_findings;
 r public.agent_runs;ctx public.qa_review_assessment_contexts;ev text[];known text[];cond text;
 c public.agent_review_cases;fc public.agent_fipe_mapping_candidates;finger text;
begin
 select * into b from public.qa_review_archive_batches where status='APPLIED' order by archived_at desc,id desc limit 1;
 if b.id is null then return '{"state":"ACTIVE","reason":"NO_BASELINE"}';end if;
 select e.* into entry from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED'
 where e.entity_kind=kind and e.entity_id=ref order by z.archived_at desc limit 1;
 if found then return jsonb_build_object('state',entry.operational_state,'reason',case when entry.operational_state='ARCHIVED' then 'QA_PILOT_BASELINE_RESET' else entry.exclusion_reason end,'batchId',entry.batch_id,'archivedAt',(select archived_at from public.qa_review_archive_batches where id=entry.batch_id));end if;
 if kind='FINDING' then
  select * into f from public.agent_findings where id=ref;
  if not found then return '{"state":"EXCLUDED","reason":"NOT_FOUND"}';end if;
  select * into r from public.agent_runs where id=f.run_id;
  select * into ctx from public.qa_review_assessment_contexts where finding_id=ref;
  if r.started_at<b.archived_at or ctx.finding_id is null then return '{"state":"SUPPRESSED","reason":"EVALUATION_BEFORE_BASELINE"}';end if;
  if r.status<>'COMPLETED' then return '{"state":"SUPPRESSED","reason":"EVALUATION_NOT_COMPLETE"}';end if;
  if ctx.canonical_resolved then return '{"state":"RESOLVED","reason":"CANONICAL_OBLIGATION_ALREADY_APPLIED"}';end if;
  if coalesce(f.payload->>'reasonCode','') ~ '(RETROACTIVE|SUPERSEDED|OBSOLETE)' then return '{"state":"RESOLVED","reason":"OBSOLETE_OR_FORWARD_ONLY"}';end if;
  cond:=ctx.condition_key;ev:=public.qa_review_evidence(f);
  if not exists(select from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED' where e.entity_kind='FINDING' and e.condition_key=cond)
  then return '{"state":"ACTIVE","reason":"NEW_CONDITION"}';end if;
  select coalesce(array_agg(distinct x),'{}') into known from public.qa_review_archive_entries e
   join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED' cross join lateral unnest(e.evidence_fingerprints)x
   where e.entity_kind='FINDING' and e.condition_key=cond;
  if cardinality(ev)>0 and not ev<@known then return '{"state":"ACTIVE","reason":"NEW_RELEVANT_EVIDENCE"}';end if;
  if not exists(select from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED'
    where e.entity_kind='FINDING' and e.condition_key=cond and e.canonical_fingerprint=ctx.canonical_fingerprint)
   and r.status='COMPLETED' and ctx.justification is not null
  then return '{"state":"ACTIVE","reason":"CANONICAL_CONTEXT_CHANGED"}';end if;
  if r.status='COMPLETED' and length(ctx.justification)>=20
   and exists(select from public.agent_jobs j where j.run_id=r.id and j.created_at>b.archived_at and j.status='COMPLETED')
   and not exists(select from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED'
    where e.entity_kind='FINDING' and e.condition_key=cond and e.proposal_fingerprint is not distinct from ctx.proposal_fingerprint)
   and exists(select from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED'
    where e.entity_kind='FINDING' and e.condition_key=cond and not e.canonical_resolved
    )
  then return '{"state":"ACTIVE","reason":"DOCUMENTED_OPEN_GAP_REASSESSMENT"}';end if;
  return '{"state":"SUPPRESSED","reason":"UNCHANGED_BASELINE_EVIDENCE"}';
 elsif kind='CASE' then
  select * into c from public.agent_review_cases where id=ref;
  if not found then return '{"state":"EXCLUDED","reason":"NOT_FOUND"}';end if;
  if exists(select from public.agent_findings where id::text=c.source_ref) then return public.qa_review_state('FINDING',c.source_ref::uuid);end if;
  if exists(select from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED'
   where e.entity_kind='CASE' and e.condition_key=md5(jsonb_build_array(c.case_kind,c.source_kind,c.source_ref)::text)
    and e.fingerprint=c.source_snapshot_fingerprint) then return '{"state":"SUPPRESSED","reason":"UNCHANGED_BASELINE_EVIDENCE"}';end if;
  return '{"state":"ACTIVE","reason":"NEW_CASE_EVIDENCE"}';
 elsif kind='FIPE' then
  select * into fc from public.agent_fipe_mapping_candidates where id=ref;
  if not found then return '{"state":"EXCLUDED","reason":"NOT_FOUND"}';end if;
  if exists(select from public.catalog_mmv_fipe_mappings m where m.mmv_id=fc.mmv_id and m.fipe_code=fc.fipe_code and m.status='CONFIRMED')
  then return '{"state":"RESOLVED","reason":"FIPE_MAPPING_ALREADY_CONFIRMED"}';end if;
  cond:=md5(jsonb_build_array(fc.mmv_id,fc.fipe_code)::text);
  finger:=md5(public.qa_review_stable_json(jsonb_build_array(fc.fipe_code,fc.fipe_model_label,fc.source_url,fc.evidence))::text);
  if exists(select from public.qa_review_archive_entries e join public.qa_review_archive_batches z on z.id=e.batch_id and z.status='APPLIED'
   where e.entity_kind='FIPE' and e.condition_key=cond and e.fingerprint=finger)
  then return '{"state":"SUPPRESSED","reason":"UNCHANGED_BASELINE_EVIDENCE"}';end if;
  return '{"state":"ACTIVE","reason":"NEW_FIPE_EVIDENCE"}';
 end if;
 raise exception 'INVALID_REVIEW_ENTITY_KIND';
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when j.input->>'provider' in ('official-panel','fipe-reference') then coalesce(
   current_user=pg_get_userbyid((select proowner from pg_proc where oid='public.claim_next_agent_job()'::regprocedure))
   and j.market='BR' and ((j.input->>'provider'='official-panel' and j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'))
    or (j.input->>'provider'='fipe-reference' and j.job_type='PRODUCT_YEAR'
      and exists(select from public.qa_s28k_fipe_years() q where q.mid::text=j.input->>'mmvId' and q.brand=j.brand
       and q.candidate::text=j.input->>'candidateId' and q.yr::text=j.input->>'modelYear'
       and q.history_id::text=j.input->>'historyId')))
   and j.created_by=p.actor_id and j.input#>>'{s28Planner,policyRevision}'=p.version::text
   and j.input#>>'{s28Planner,maximumProviderCalls}'='0' and j.input#>>'{s28Planner,maximumUsd}'='0'
   and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and public.qa_s28e_open(p,j) and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
   and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
   and not exists(select from public.agent_jobs where status='RUNNING')
   and not exists(select from public.watcher_schedule_jobs where status='RUNNING'),false)
 when j.input->>'provider'='semantic-evidence' then public.qa_s28g_job_allowed(p,j)
 else public.qa_s28g_previous_job_start_allowed(p,j) end
$function$
;
drop trigger if exists qa_legacy_mmv_dirty_product on public.products;
drop trigger if exists qa_legacy_mmv_dirty_canonical on public.catalog_mmvs;
drop trigger if exists qa_legacy_mmv_dirty_my on public.catalog_mmv_model_years;
drop trigger if exists qa_legacy_mmv_dirty_fipe on public.catalog_mmv_fipe_mappings;
drop trigger if exists qa_legacy_mmv_dirty_finding on public.agent_findings;
drop trigger if exists qa_legacy_mmv_dirty_evidence on public.agent_evidence;
drop trigger if exists qa_legacy_mmv_dirty_review on public.agent_reviews;
drop trigger if exists qa_legacy_mmv_dirty_identity_review on public.agent_mmv_identity_reviews;
drop trigger if exists qa_legacy_mmv_review_guard on public.agent_reviews;
drop trigger if exists qa_legacy_mmv_identity_review_guard on public.agent_mmv_identity_reviews;
CREATE OR REPLACE FUNCTION public.qa_s28g_reconcile(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare e record; parent record; existing public.agent_jobs; created public.agent_jobs; connector record; block text;
begin

 if not exists(select from public.agent_jobs where status='RUNNING') then
  for existing in select j.* from public.agent_jobs j where j.job_type='FIPE_DISCOVERY' and j.status='FAILED'
   and j.market='BR' and j.error->>'code'='AGENT_JOB_EXECUTION_FAILED' and j.run_id is null
   and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.input#>>'{s28Planner,attempts}'='1'
   and not (j.input->'s28Planner' ? 'preflightRecovery')
   and not exists(select from public.agent_spend_reservations where job_id=j.id)
   and ((j.created_at between '2026-12-23 18:46:00+00' and '2026-12-23 18:47:20+00'
     and j.input#>>'{s28Planner,policyRevision}'=p.version::text
     and j.completed_at<=now()-interval '1 millisecond'*coalesce((p.profiles#>>'{brandPlanner,limitsByStage,FIPE_DISCOVERY,retryDelayMs}')::bigint,60000)
     and not exists(select from public.agent_jobs other where other.job_type=j.job_type
      and other.input->>'mmvId'=j.input->>'mmvId' and (other.status in ('QUEUED','RUNNING') or other.created_at>j.created_at)))
   or exists(select from public.agent_runs r join public.agent_jobs upstream on upstream.run_id=r.id
    where r.agent_type='MMV_DISCOVERY' and r.provider='semantic-evidence' and r.schema_version='28G.1'
     and r.status='COMPLETED' and upstream.status='COMPLETED' and upstream.market=j.market and upstream.brand=j.brand
     and r.summary->'matchedMmvs' ? (j.input->>'mmvId') and upstream.completed_at<=j.created_at
     and upstream.completed_at>now()-interval '1 hour'))
   and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id::text=j.input->>'mmvId' and c.created_at>=j.claimed_at)
   and not exists(select from public.agent_runs r where r.id=j.id or r.input->>'jobId'=j.id::text)
   order by j.created_at limit 1 loop
   if public.qa_s28_job_start_allowed(p,existing) and public.qa_s28e_open(p,existing)
    and existing.input#>>'{s28Planner,evidenceVersion}'=public.qa_s28b_fipe_proposal((existing.input->>'mmvId')::uuid)->>'evidenceVersion' then
    update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
     input=jsonb_set(input,'{s28Planner}',(input->'s28Planner')||jsonb_build_object('preflightRecovery',
      jsonb_build_object('at',now(),'code','READ_ONLY_GUARD_PERMISSION_42501','previousError',existing.error,
       'previousClaimedAt',existing.claimed_at,'previousCompletedAt',existing.completed_at,'providerStarted',false)))
     where id=existing.id;
   end if;
  end loop;
 end if;
 -- Resume interrupted deterministic work with the same input/job ID after policy allows it.

 if not exists(select from public.agent_jobs where status='RUNNING') then
  for existing in select * from public.agent_jobs where status='FAILED'
   and error->>'code' in ('SEMANTIC_INTERRUPTED','SOURCE_MONITOR_INTERRUPTED') order by created_at limit 20 loop
   if public.qa_s28_job_start_allowed(p,existing) and public.qa_s28e_open(p,existing) then
    update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null where id=existing.id;
   end if;
  end loop;
 end if;
 -- One recovery read per connector revision for incomplete column captures.
 if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')
 and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true' then
  for connector in select t.brand,c.id,c.fingerprint from public.brand_connector_targets t
   join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
   where t.enabled and t.market='BR'
   and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR' and j.brand=t.brand
    and (j.created_at>now()-interval '5 minutes' or j.input#>>'{s28Planner,columnRecovery}'=c.fingerprint)
    and (j.input#>>'{s28Planner,columnRecovery}' is distinct from c.fingerprint
      or j.status<>'COMPLETED' or j.completed_at>now()-interval '5 minutes'
      or exists(select from public.agent_jobs again where again.brand=t.brand
        and again.job_type='SOURCE_MONITOR' and again.input#>>'{s28Planner,columnConfirmation}'=c.fingerprint)))
   and exists(select from jsonb_array_elements(c.source_entries) entry
    cross join lateral (select * from public.agent_source_snapshots ss where ss.brand=t.brand and ss.market=t.market
      and ss.source_url=entry->>'url' order by observed_at desc,id desc limit 1) s
    cross join lateral jsonb_array_elements(s.semantic_document->'vehicles') v
    join public.products pr on upper(pr.model)=upper(v->>'model') and upper(pr.version)=upper(v->>'version')
    where entry->>'type'='MODEL_PAGE' and s.http_status=200 and pr.brand=t.brand and pr.is_active
     and pr.mmv_id is not null and v->>'locator' like 'price-heading:%' and (not (v ? 'rows') or (jsonb_array_length(v->'rows')>0
       and exists(select from public.agent_source_change_events ev where ev.current_snapshot_id=s.id and ev.confirmation_status='PENDING'
          and ev.detected_at<=now()-interval '5 minutes')
       and exists(select from public.agent_jobs initial where initial.brand=t.brand and initial.job_type='SOURCE_MONITOR'
         and initial.status='COMPLETED' and initial.input#>>'{s28Planner,columnRecovery}'=c.fingerprint
         and s.observed_at between initial.claimed_at and initial.completed_at)))
     and not exists(select from public.product_specs ps where ps.product_id=pr.id))
   order by t.brand limit 1 loop
    created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
    update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
     'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
     'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'columnRecovery',connector.fingerprint,
     'columnConfirmation',case when exists(select from public.agent_jobs first_read
       where first_read.brand=connector.brand and first_read.job_type='SOURCE_MONITOR'
       and first_read.input#>>'{s28Planner,columnRecovery}'=connector.fingerprint)
      then connector.fingerprint end))
    where id=created.id;
  end loop;
 end if;
 -- An operator-enabled brand gets one natural initial read. No schedule/policy mutation.
 if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
 and not exists(select from public.agent_jobs where status='RUNNING') then
  for connector in select t.brand,c.id,c.fingerprint from public.brand_connector_targets t
   join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
   where t.market='BR' and t.enabled
   and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true'
   and not exists(select from public.agent_jobs j where upper(btrim(j.brand))=upper(btrim(t.brand)) and j.job_type='SOURCE_MONITOR' and (j.status in ('QUEUED','RUNNING') or j.created_at>=coalesce(public.qa_s28g_enabled_since(t.brand),'-infinity'::timestamptz)))
   order by t.brand limit 1 loop
   created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
   update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
    'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'bootstrap',true)) where id=created.id;
  end loop;
 end if;
 for e in select ev.*,s.semantic_document from public.agent_source_change_events ev
  join public.agent_source_snapshots s on s.id=ev.current_snapshot_id
  where ev.confirmation_status='CONFIRMED' and ev.consumed_by_job_id is null
   and ev.handoff_status not in ('BASELINE','DISCARDED','EQUIVALENT')
   order by case ev.handoff_status when 'WAITING' then 0 when 'FORWARDED' then 1 else 2 end,ev.detected_at,ev.id limit 100
 loop
  if e.semantic_state='UNCLASSIFIED' then
   update public.agent_source_change_events set semantic_state=case when change_type='FIRST_OBSERVATION' then 'BASELINE' else 'UNKNOWN' end,
    semantic_reason=case when change_type='FIRST_OBSERVATION' then 'HISTORICAL_FIRST_OBSERVATION_BASELINE' else 'HISTORICAL_CONTENT_UNAVAILABLE' end where id=e.id;
   e.semantic_state:=case when e.change_type='FIRST_OBSERVATION' then 'BASELINE' else 'UNKNOWN' end;
  end if;
  block:=null;
  if e.semantic_state='BASELINE' then block:='BASELINE';
  elsif e.semantic_state='IRRELEVANT' then block:='DISCARDED';
  elsif e.semantic_state<>'RELEVANT' or e.semantic_document is null then block:='BLOCKED_EVIDENCE';
  elsif jsonb_array_length(e.semantic_document->'vehicles')=0 then block:='BLOCKED_IDENTITY_DEPENDENCY';
  elsif not exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where t.enabled and t.market=e.market and upper(btrim(t.brand))=upper(btrim(e.brand)) and c.status='ACTIVE'
     and exists(select from jsonb_array_elements(c.source_entries) source where source->>'url'=e.source_url)) then block:='BLOCKED_OFFICIAL_SOURCE';
  else
   block:=public.qa_s28_brand_policy_reason(p,e.brand,'BRAND_CONNECTOR',false);
   if block='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' and public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR')
    and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true' and not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
   then block:=null;else block:='BLOCKED_POLICY:'||coalesce(block,'AGENT_DISABLED');end if;
  end if;
  if block is not null then
   update public.agent_source_change_events set handoff_status=split_part(block,':',1),handoff_reason=block where id=e.id
    and (handoff_status,handoff_reason) is distinct from (split_part(block,':',1),block);
   continue;
  end if;
  select * into existing from public.agent_jobs j where j.job_type='BRAND_CONNECTOR'
   and j.market=e.market and upper(btrim(j.brand))=upper(btrim(e.brand)) and j.input->>'provider'='semantic-evidence'
   and j.input#>>'{s28Planner,evidenceVersion}'=e.semantic_document->>'fingerprint' order by j.created_at limit 1;
  if found then
   update public.agent_source_change_events set handoff_job_id=existing.id,
    handoff_status=case when existing.status='COMPLETED' then 'CONSUMED' when existing.status='FAILED' then 'BLOCKED_TECHNICAL' else 'FORWARDED' end,
    handoff_reason=case when existing.status='COMPLETED' then 'BRAND_EVIDENCE_VERIFIED' when existing.status='FAILED' then 'BRAND_JOB_FAILED' else 'BRAND_JOB_PENDING' end,
    consumed_by_job_id=case when existing.status='COMPLETED' and existing.run_id is not null then existing.id else null end where id=e.id
    and (handoff_job_id,handoff_status,consumed_by_job_id) is distinct from (existing.id,
      case when existing.status='COMPLETED' then 'CONSUMED' when existing.status='FAILED' then 'BLOCKED_TECHNICAL' else 'FORWARDED' end,
      case when existing.status='COMPLETED' and existing.run_id is not null then existing.id else null end);
   continue;
  end if;
  if exists(select from public.agent_jobs j where j.status in ('QUEUED','RUNNING') and j.job_type='BRAND_CONNECTOR' and upper(btrim(j.brand))=upper(btrim(e.brand))) then continue;end if;
  if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input) values('BRAND_CONNECTOR','QUEUED',e.market,e.brand,p.actor_id,
   jsonb_build_object('provider','semantic-evidence','sourceEventId',e.id,'s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','SOURCE_SEMANTIC_HANDOFF','evidenceVersion',e.semantic_document->>'fingerprint',
    'policyRevision',p.version,'priority','P2','maximumProviderCalls',0,'maximumUsd',0))) returning * into created;
  update public.agent_source_change_events set handoff_job_id=created.id,handoff_status='FORWARDED',handoff_reason='BRAND_JOB_PENDING' where id=e.id;
 end loop;
 -- A Brand receipt is consumed by MMV only after successful deterministic verification.
 for parent in select j.* from public.agent_jobs j where j.job_type='BRAND_CONNECTOR' and j.status='COMPLETED'
  and j.run_id is not null and (j.input->>'provider'='semantic-evidence'
  or (j.input->>'provider'='flight-paid' and public.qa_s28j_parent(j.id::text,j.brand,j.input->>'hash') is not null))
  and not exists(select from public.agent_jobs next where next.job_type='MMV_DISCOVERY'
   and next.input->>'sourceBrandJobId'=j.id::text) order by j.completed_at limit 20 loop
  if public.qa_s28_brand_policy_reason(p,parent.brand,'MMV_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   or not public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY') or p.profiles#>>'{agentSchedules,MMV_DISCOVERY,autoRun}' is distinct from 'true'
   or p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') then continue;end if;
  if exists(select from public.agent_jobs j where j.job_type='MMV_DISCOVERY' and upper(btrim(j.brand))=upper(btrim(parent.brand)) and j.status in ('QUEUED','RUNNING')) then continue;end if;
  if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input) values('MMV_DISCOVERY','QUEUED',parent.market,parent.brand,p.actor_id,
   jsonb_build_object('provider','semantic-evidence','sourceEventId',parent.input->>'sourceEventId','sourceBrandJobId',parent.id,
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason',case when parent.input->>'provider'='flight-paid' then 'FLIGHT_BRAND_HANDOFF' else 'VERIFIED_SEMANTIC_BRAND_HANDOFF' end,
     'evidenceVersion',case when parent.input->>'provider'='flight-paid' then parent.input->>'hash' else parent.input#>>'{s28Planner,evidenceVersion}' end,'policyRevision',p.version,'priority','P1','maximumProviderCalls',0,'maximumUsd',0)));
 end loop;
perform public.qa_s28j_expand(p); end $function$
;
notify pgrst,'reload schema';
commit;
