-- QA normal orchestration. Exact definition guards detect parallel edits before any replacement.

-- All consumers, including context readers, share the same normal/compatibility split.
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_operator_fipe_allowed(qa_execution_policy_revisions,agent_jobs)'::regprocedure);
 if md5(d)<>'610f4f419717bdcd38b63100939c5796' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_operator_fipe_allowed';end if;
 execute replace(d,'FUNCTION public.qa_operator_fipe_allowed(','FUNCTION public.qa_runtime_prev_qa_operator_fipe_allowed(');
 d:=replace(d,'FUNCTION public.qa_operator_fipe_allowed(','FUNCTION public.qa_runtime_normal_qa_operator_fipe_allowed(');
 d:=replace(d,'and exists(select from public.qa_budget_policy where singleton and enabled)','and j.job_type=''FIPE_DISCOVERY''');
 execute d;end $m$;
create or replace function public.qa_operator_fipe_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $m$
 select case when public.qa_runtime_job_lane(j)='NORMAL' then public.qa_runtime_normal_qa_operator_fipe_allowed(public.qa_runtime_planning_policy(p),j)
 else public.qa_runtime_prev_qa_operator_fipe_allowed(p,j) end
$m$;
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_s28g_job_allowed(qa_execution_policy_revisions,agent_jobs)'::regprocedure);
 if md5(d)<>'3fcb9b943506b03a93e3b5395804e3b5' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28g_job_allowed';end if;
 execute replace(d,'FUNCTION public.qa_s28g_job_allowed(','FUNCTION public.qa_runtime_prev_qa_s28g_job_allowed(');
 d:=replace(d,'FUNCTION public.qa_s28g_job_allowed(','FUNCTION public.qa_runtime_normal_qa_s28g_job_allowed(');
 execute d;end $m$;
create or replace function public.qa_s28g_job_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $m$
 select case when public.qa_runtime_job_lane(j)='NORMAL' then public.qa_runtime_normal_qa_s28g_job_allowed(public.qa_runtime_planning_policy(p),j)
 else public.qa_runtime_prev_qa_s28g_job_allowed(p,j) end
$m$;
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_s28_read_agent_control(text)'::regprocedure);
 if md5(d)<>'250f62cf549947dc175300eba05d9131' then raise exception 'RUNTIME_READ_CONTROL_CONCURRENT_CHANGE';end if;
 execute replace(d,'FUNCTION public.qa_s28_read_agent_control(','FUNCTION public.qa_runtime_prev_qa_s28_read_agent_control(');
 d:=replace(d,'  perform 1 from public.qa_budget_policy where singleton for update nowait;','  -- Read-only control projection does not acquire the financial reservation lock.');
 d:=replace(d,' and not public.qa_s28_fipe_pilot_current(p) and not public.qa_s28_fipe_batch_open(p)','');
 execute d;end $m$;
do $m$ declare n record;begin for n in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_runtime_%' loop execute format('revoke all on function %s from public,anon,authenticated',n.sig);execute format('grant execute on function %s to service_role',n.sig);end loop;end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 if md5(d)<>'ed7ee2d3a0d5f907a049f2814199159c' then raise exception 'RUNTIME_CONCURRENT_CHANGE_claim_next_agent_job';end if;
 execute replace(d,'FUNCTION public.claim_next_agent_job(','FUNCTION public.qa_runtime_prev_claim_next_agent_job(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28_flight_poll()'::regprocedure);
 if md5(d)<>'aeeb91d828827d3f326fd05215dbef6b' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28_flight_poll';end if;
 execute replace(d,'FUNCTION public.qa_s28_flight_poll(','FUNCTION public.qa_runtime_prev_qa_s28_flight_poll(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_stage_fipe_review_findings(text)'::regprocedure);
 if md5(d)<>'743860d204a8e806b54ce0a153b31599' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_stage_fipe_review_findings';end if;
 execute replace(d,'FUNCTION public.qa_stage_fipe_review_findings(','FUNCTION public.qa_runtime_prev_qa_stage_fipe_review_findings(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_commercial_source_allowed(qa_execution_policy_revisions,agent_jobs)'::regprocedure);
 if md5(d)<>'174062e894f6403c003fdf7b7a83f47d' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_commercial_source_allowed';end if;
 execute replace(d,'FUNCTION public.qa_commercial_source_allowed(','FUNCTION public.qa_runtime_prev_qa_commercial_source_allowed(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28g_reconcile(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'b67565d1910e0c3aa7b59a475b311e4c' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28g_reconcile';end if;
 execute replace(d,'FUNCTION public.qa_s28g_reconcile(','FUNCTION public.qa_runtime_prev_qa_s28g_reconcile(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_legacy_mmv_tick(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'e79c47b3d496fd4e61830159f433b315' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_legacy_mmv_tick';end if;
 execute replace(d,'FUNCTION public.qa_legacy_mmv_tick(','FUNCTION public.qa_runtime_prev_qa_legacy_mmv_tick(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28k_dependencies(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'b46ff1b9a8e267c63a919efba39fe2eb' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28k_dependencies';end if;
 execute replace(d,'FUNCTION public.qa_s28k_dependencies(','FUNCTION public.qa_runtime_prev_qa_s28k_dependencies(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28h_hour(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'d1327db988af91503ee62e390c441b7e' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28h_hour';end if;
 execute replace(d,'FUNCTION public.qa_s28h_hour(','FUNCTION public.qa_runtime_prev_qa_s28h_hour(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28j_expand(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'7419f8befc4adcc6e8578aeb49b3dae8' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28j_expand';end if;
 execute replace(d,'FUNCTION public.qa_s28j_expand(','FUNCTION public.qa_runtime_prev_qa_s28j_expand(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'8e2033312abacfce160cd7fbf3eee62a' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28_paid_plan';end if;
 execute replace(d,'FUNCTION public.qa_s28_paid_plan(','FUNCTION public.qa_runtime_prev_qa_s28_paid_plan(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'79b073f7651aced6401a538bd63b0b3d' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_commercial_previous_qa_s28_paid_plan';end if;
 execute replace(d,'FUNCTION public.qa_commercial_previous_qa_s28_paid_plan(','FUNCTION public.qa_runtime_prev_qa_commercial_previous_qa_s28_paid_plan(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'5b702877c4b4e08826f16b95db994c3e' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_price_prev_qa_s28_paid_plan';end if;
 execute replace(d,'FUNCTION public.qa_price_prev_qa_s28_paid_plan(','FUNCTION public.qa_runtime_prev_qa_price_prev_qa_s28_paid_plan(');
end $m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_commercial_source_allowed(qa_execution_policy_revisions,agent_jobs)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_commercial_source_allowed(','FUNCTION public.qa_runtime_normal_qa_commercial_source_allowed(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_commercial_source_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs) returns boolean language sql stable set search_path='' as $m$
select public.qa_runtime_normal_qa_commercial_source_allowed(public.qa_runtime_planning_policy(p),j);
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28g_reconcile(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_s28g_reconcile(','FUNCTION public.qa_runtime_normal_qa_s28g_reconcile(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_s28g_reconcile(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_s28g_reconcile(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_legacy_mmv_tick(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_legacy_mmv_tick(','FUNCTION public.qa_runtime_normal_qa_legacy_mmv_tick(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_legacy_mmv_tick(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_legacy_mmv_tick(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28k_dependencies(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_s28k_dependencies(','FUNCTION public.qa_runtime_normal_qa_s28k_dependencies(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_s28k_dependencies(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_s28k_dependencies(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28h_hour(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_s28h_hour(','FUNCTION public.qa_runtime_normal_qa_s28h_hour(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_s28h_hour(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_s28h_hour(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28j_expand(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_s28j_expand(','FUNCTION public.qa_runtime_normal_qa_s28j_expand(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_s28j_expand(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_s28j_expand(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_s28_paid_plan(','FUNCTION public.qa_runtime_normal_qa_s28_paid_plan(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_s28_paid_plan(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_s28_paid_plan(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_commercial_previous_qa_s28_paid_plan(','FUNCTION public.qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_commercial_previous_qa_s28_paid_plan(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(public.qa_runtime_planning_policy(p));end
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure);
 d:=replace(d,'FUNCTION public.qa_price_prev_qa_s28_paid_plan(','FUNCTION public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''RUNNING'',''QUEUED''))','public.qa_runtime_queue_busy(p)');
 d:=replace(d,'exists(select from public.agent_jobs where status in (''QUEUED'',''RUNNING''))','public.qa_runtime_queue_busy(p)');
 execute d;
end $m$;
create or replace function public.qa_price_prev_qa_s28_paid_plan(p public.qa_execution_policy_revisions) returns void language plpgsql set search_path='' as $m$
begin perform public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(public.qa_runtime_planning_policy(p));end
$m$;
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
  return query select * from public.qa_runtime_claim_ready(p);
  if found then return;end if;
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
  perform public.qa_watcher_version_handoff(p);
  -- A running job owns the single slot. Its completion wakes the next pass.
  if exists(select from public.agent_jobs where status='RUNNING') then return;end if;
  if exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
  if not p.paused then
    perform public.qa_canonical_identity_tick(p);
    perform public.qa_legacy_mmv_tick(p);
    perform public.qa_canonical_cached_gaps(p);
    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j))
      and not public.qa_legacy_mmv_dependencies_due(p) then return; end if;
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
  perform public.qa_legacy_mmv_dependencies(p);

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

  -- The brand-specific catalog replay remains scoped compatibility, not normal planning.
  if checkpoint is not null and not exists(select from public.agent_jobs where updated_at>=now()) then
    update public.qa_s28e_windows set planner_checkpoint=checkpoint where planner_checkpoint is distinct from checkpoint;
  end if;
  if not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' and not exists(select from public.agent_jobs where status='QUEUED')
  then return; end if;
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  -- Historical batch advancement can change global policy; never run it from the normal poll.
  return query select * from public.qa_runtime_claim_ready(p);
end $function$;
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
 if p.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 perform public.qa_s28_paid_plan(p);
 -- Do not run the complete planner twice inside the 8s Data API deadline.
 -- Newly queued work uses the unchanged claim/preflight on the next poll.
exception when query_canceled or others then
 get stacked diagnostics failure_state=returned_sqlstate,failure_context=pg_exception_context;
 failure_stage:=case
  when failure_context like '%qa_s28b_replan_fingerprint%' then 'REPLAN_FINGERPRINT'
  when failure_context like '%qa_s28b_reassess_completed_job%' then 'REPLAN_REASSESS'
  when failure_context like '%qa_s28k_fipe_years%' or failure_context like '%qa_s28k_dependencies%' then 'FIPE_MY'
  when failure_context like '%qa_s28b_fipe_proposal%' then 'FIPE_PROPOSAL'
  when failure_context like '%qa_s28_paid_plan%' then 'PAID_PREFLIGHT'
  when failure_context like '%qa_s28g_reconcile%' then 'SOURCE_HANDOFF'
  when failure_context like '%claim_next_agent_job%' then 'PLANNER_CLAIM'
  else 'FLIGHT_POLL' end;
 raise log 'QA_PLANNER_POLL_FAILED sqlstate=% stage=%',failure_state,failure_stage;
 raise exception using errcode=failure_state,
  message=case when failure_state='57014' then 'canceling statement due to statement timeout'
   else 'QA_PLANNER_POLL_FAILED' end,
  detail=format('sqlstate=%s stage=%s',failure_state,failure_stage);
end $function$;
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
 if public.qa_s28_fipe_batch_open(v_policy) and exists(select from public.agent_jobs j where j.status='RUNNING' and j.job_type='FIPE_DISCOVERY' and j.brand=p_brand and public.qa_runtime_job_lane(j)='LEGACY_COMPATIBILITY') then
   select (j.input->>'mmvId')::uuid into strict v_scope
   from public.agent_jobs j where j.status='RUNNING' and j.job_type='FIPE_DISCOVERY'
     and lower(j.brand)=lower(btrim(p_brand))
     and j.input#>>'{s28Planner,batchApproval}'=v_policy.profiles#>>'{fipePilot,approval}';
 end if;
 if v_scope is null then
   select m.id into v_scope from public.agent_jobs j join public.catalog_mmvs m on m.id::text=j.input->>'mmvId'
    where j.market='BR' and j.brand=p_brand and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
     and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.input->>'mmvId' is not null
    order by j.claimed_at desc limit 1;
 end if;
 -- Refresh only the running scoped job. Historical valuations stay in history.
 insert into public.agent_fipe_model_year_candidates
   (mmv_id,fipe_code,model_year,reference_year,reference_month,source_url,valuation_brl)
 select distinct on (m.id) m.id,h.fipe_code,h.model_year,h.reference_year,h.reference_month,h.source_url,h.valuation_brl
 from public.agent_jobs j join public.catalog_mmvs m on m.id::text=j.input->>'mmvId'
 cross join lateral (select public.qa_s28l_fipe_monitor(m.id) proof) mon
 join public.agent_fipe_valuation_history h on h.fipe_code=mon.proof->>'code'
 where j.status='RUNNING' and j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.brand=p_brand and m.brand=j.brand
  and (v_scope is null or m.id=v_scope) and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
  and h.source_provider='parallelum-v2' and h.valuation_brl>0 and h.reference_month between 1 and 12
  and h.model_year between 2001 and least(h.reference_year+1,2100)
  and h.model_year>(mon.proof->>'latest')::int
  and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
  and public.qa_s28l_identity_key(h.fipe_model_label)=public.qa_s28l_identity_key(mon.proof->>'label')
  and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2'||(mon.proof->>'path')||'/'||h.model_year||'-[0-9]+$')
 order by m.id,h.model_year desc,h.reference_year desc,h.reference_month desc,h.id desc
 on conflict(mmv_id,model_year) do nothing;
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
    and public.qa_s28l_fipe_year_allowed(c.mmv_id,c.model_year)
    and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=c.mmv_id and y.model_year=c.model_year)
    and not exists(select from public.qa_s28k_fipe_years() auto_year where auto_year.candidate=c.id)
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
    and public.qa_s28l_fipe_year_allowed(c.mmv_id,c.model_year)
    and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=c.mmv_id and y.model_year=c.model_year)
    and not exists(select from public.qa_s28k_fipe_years() auto_year where auto_year.candidate=c.id)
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
do $m$ declare n record;begin for n in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_runtime_%' loop execute format('revoke all on function %s from public,anon,authenticated',n.sig);execute format('grant execute on function %s to service_role',n.sig);end loop;end $m$;
