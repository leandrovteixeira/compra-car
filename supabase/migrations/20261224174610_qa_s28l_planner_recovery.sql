-- QA only: bounded replan, unchanged canonical/admission contracts.
CREATE OR REPLACE FUNCTION public.qa_s28l_replan_revision(p qa_execution_policy_revisions)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select md5(jsonb_build_array('28L.HOTFIX.1',p.version,
  (select max(confirmed_at) from public.agent_source_change_events where confirmation_status='CONFIRMED'),
  (select max(created_at) from public.agent_dependency_events where event_type='DEPENDENCY_READY'),
  (select max(scanned_at) from public.qa_s28e_windows),
  (select jsonb_build_array(count(*),max(completed_at)) from public.agent_jobs where status='COMPLETED'),
  (select max(updated_at) from public.catalog_mmvs),
  (select max(updated_at) from public.catalog_mmv_model_years),
  (select max(updated_at) from public.catalog_mmv_fipe_mappings),
  (select max(updated_at) from public.products),
  (select max(updated_at) from public.agent_spec_source_validities),
  (select max(updated_at) from public.agent_review_cases),
  (select max(created_at) from public.agent_reviews),
  (select max(created_at) from public.agent_findings),
  (select max(completed_at) from public.agent_runs),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_mapping_candidates),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_model_year_candidates),
  (select jsonb_build_array(count(*),max(updated_at)) from public.product_public_prices),
  (select jsonb_build_array(count(*),max(observed_at)) from public.agent_price_observations),
  (select jsonb_build_array(count(*),max(id)) from public.agent_fipe_valuation_history),
  date_trunc('hour',now()))::text)
$function$
;
revoke all on function public.qa_s28l_replan_revision(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.qa_s28b_fipe_proposal(p_mmv uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with original as materialized (select jsonb_build_object(
    'target',jsonb_build_object('mmvId',m.id,'model',m.model,'version',m.official_version_label,
      'modelYear',null,'productId',null),
    'brand',m.brand,'eligibility',case when e.eligibility='HAS_CANONICAL_MY' and (not exists(select from public.catalog_mmv_fipe_mappings map where map.mmv_id=m.id and map.status='CONFIRMED') or public.qa_s28g_has_new_year(m.id)) then 'ELIGIBLE' else e.eligibility end,
    'reviewBlocked',reviews.blocked,
    'evidenceVersion',md5(jsonb_build_array(to_jsonb(m),e.eligibility,reviews.evidence,
      (select jsonb_agg(to_jsonb(y) order by y.id) from public.catalog_mmv_model_years y where y.mmv_id=m.id),
      (select jsonb_agg(to_jsonb(f) order by f.fipe_code) from public.catalog_mmv_fipe_mappings f where f.mmv_id=m.id)
    )::text)
  )
  as proposal from public.catalog_mmvs m
  join public.agent_my_launch_eligibility e on e.mmv_id=m.id
  cross join lateral (
    select coalesce(bool_or(
        case when c.status='REJECTED' and c.scope_key='s28f:variant-conflict:'||f.id::text
     and f.finding_type='FIPE_MAPPING_CANDIDATE' and m.brand='Volkswagen'
     and exists(select from public.agent_fipe_mapping_candidates alt
       join public.catalog_mmv_fipe_mappings current_map on current_map.mmv_id=alt.mmv_id
       where alt.id::text=f.subject->>'candidateId' and alt.decision='REJECT' and alt.mmv_id=m.id
       and current_map.status='CONFIRMED' and current_map.fipe_code<>alt.fipe_code) then false
     when c.id is not null then c.status<>'APPROVED'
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
    where f.requires_review and not (
      f.finding_type='FIPE_MAPPING_CANDIDATE'
      and exists (
        select from public.agent_fipe_mapping_candidates alt
        join public.catalog_mmv_fipe_mappings mp on mp.mmv_id=alt.mmv_id
        where alt.id::text=f.subject->>'candidateId' and alt.mmv_id=m.id
          and alt.fipe_code=f.proposal->>'fipeCode'
          and public.qa_s28g_niro_variant_conflict(alt.mmv_id,alt.fipe_code)
          and mp.fipe_code='018100-5' and mp.status='CONFIRMED'
      )
    ) and not (r.id is null and f.finding_type='FIPE_MAPPING_CANDIDATE' and c.id is null and exists(
        select from public.agent_fipe_mapping_candidates accepted
        join public.catalog_mmv_fipe_mappings confirmed on confirmed.mmv_id=accepted.mmv_id
          and confirmed.fipe_code=accepted.fipe_code and confirmed.status='CONFIRMED'
        where accepted.id::text=f.subject->>'candidateId' and accepted.mmv_id=m.id and accepted.decision='ACCEPT')) and source_run.agent_type not in ('PRODUCT_YEAR','MODEL_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and (
      f.subject->>'mmvId'=m.id::text or f.subject_key=m.id::text
    )
  ) reviews
  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE')
  select case when watch.slot is not null then proposal||jsonb_build_object(
   'eligibility','ELIGIBLE','fipeWindow',watch.slot,'monitorConfirmed',true,
   'baseEvidenceVersion',proposal->>'evidenceVersion',
   'evidenceVersion',md5(jsonb_build_array('FIPE_MONITOR',proposal->>'evidenceVersion',extract(epoch from watch.slot))::text))
   when checkpoint.slot is null then proposal else proposal||jsonb_build_object(
    'baseEvidenceVersion',proposal->>'evidenceVersion','fipeWindow',checkpoint.slot,
    'evidenceVersion',md5((proposal->>'evidenceVersion')||':'||extract(epoch from checkpoint.slot)::text))
    end from original
  left join lateral (
    select w.last_at slot from public.qa_s28e_windows w
    where w.brand=public.qa_s28f_key(proposal->>'brand') and w.agent='FIPE_DISCOVERY'
     and w.scanned_at is not null and w.last_at<=now()
     and proposal->>'eligibility'='ELIGIBLE' and proposal->>'reviewBlocked'='false'
     and not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=p_mmv and status='CONFIRMED')
     and not exists(select from public.agent_fipe_mapping_candidates where mmv_id=p_mmv and decision in ('PENDING','DEFER'))
     and exists(select from public.agent_jobs j join public.agent_runs ar on ar.id=j.run_id
       where j.job_type='FIPE_DISCOVERY' and j.status='COMPLETED' and j.market='BR'
        and j.input->>'mmvId'=p_mmv::text and j.completed_at<w.last_at
        and ar.status='COMPLETED' and ar.provider='parallelum-v2' and ar.summary->>'candidatesObserved'='0'
        and ar.summary->>'requests' ~ '^[1-9][0-9]*$')
    limit 1) checkpoint on true
  left join lateral (
   select w.last_at slot from public.qa_s28e_windows w
   where w.brand=public.qa_s28f_key(proposal->>'brand') and w.agent='FIPE_DISCOVERY'
    and w.scanned_at is not null and w.last_at<=now()
    and proposal->>'reviewBlocked'='false' and proposal->>'eligibility'='HAS_CANONICAL_MY'
    and case when proposal->>'reviewBlocked'='false' and proposal->>'eligibility'='HAS_CANONICAL_MY'
      then public.qa_s28l_fipe_monitor(p_mmv) is not null else false end
   order by w.last_at desc limit 1) watch on true;
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28e_tick(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare w record; cfg jsonb; n timestamptz; slot timestamptz;
begin
 for w in select * from public.qa_s28e_windows where next_at<=now() for update loop
  cfg:=p.profiles#>array['agentSchedules',w.agent];
  if cfg is null or public.qa_s28_brand_policy_reason(p,w.brand,w.agent,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  n:=public.qa_s28e_next(now(),(cfg->>'frequency')::int,(cfg->>'hour')::int);
  slot:=n-make_interval(hours=>24/nullif((cfg->>'frequency')::int,0));
  update public.qa_s28e_windows set next_at=n,
    last_at=slot,scanned_at=now()
    where agent=w.agent and brand=w.brand;
 end loop;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(p.profiles#>>array['agentSchedules',a,'autoRun']='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent=a and w.brand=public.qa_s28f_key(j.brand)
    and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 from (select case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end a) s
$function$
;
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
    perform public.qa_s28k_dependencies(p);
    perform public.qa_s28h_hour(p);
    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j)) then return; end if;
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
notify pgrst,'reload schema';
-- Safe RPC diagnostics retain SQLSTATE, never raw SQL/provider content.
CREATE OR REPLACE FUNCTION public.qa_s28_flight_poll()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; failure_state text; failure_context text; failure_stage text;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 perform public.qa_s28_flight_finish(j.id,j.claimed_at,null) from public.agent_jobs j
 where j.status='RUNNING' and j.input->>'provider'='flight-paid' and j.claimed_at<now()-interval '5 minutes';
 return query select * from public.claim_next_agent_job();
 if found or not exists(select from public.qa_budget_policy where singleton and enabled) then return;end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' or public.qa_s28_fipe_batch_open(p)
 or p.profiles#>>'{priceBatch,status}'='OPEN' or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 perform public.qa_s28_paid_plan(p);
 if exists(select from public.agent_jobs where status='QUEUED' and input->>'provider'='flight-paid') then
   return query select * from public.claim_next_agent_job();
 end if;
exception when query_canceled or others then
 get stacked diagnostics failure_state=returned_sqlstate,failure_context=pg_exception_context;
 failure_stage:=case
  when failure_context like '%qa_s28b_replan_fingerprint%' then 'REPLAN_FINGERPRINT'
  when failure_context like '%qa_s28b_reassess_completed_job%' then 'REPLAN_REASSESS'
  when failure_context like '%qa_s28k_fipe_years%' or failure_context like '%qa_s28k_dependencies%' then 'FIPE_MY'
  when failure_context like '%qa_s28b_fipe_proposal%' then 'FIPE_PROPOSAL'
  when failure_context like '%claim_next_agent_job%' then 'PLANNER_CLAIM'
  else 'FLIGHT_POLL' end;
 raise log 'QA_PLANNER_POLL_FAILED sqlstate=% stage=%',failure_state,failure_stage;
 raise exception using errcode=failure_state,
  message=case when failure_state='57014' then 'canceling statement due to statement timeout'
   else 'QA_PLANNER_POLL_FAILED' end,
  detail=format('sqlstate=%s stage=%s',failure_state,failure_stage);
end $function$
;
notify pgrst,'reload schema';
