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
  perform public.qa_runtime_spec_plan(p); return query select * from public.qa_runtime_claim_ready(p); if found then return;end if;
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
CREATE OR REPLACE FUNCTION public.watcher_claim_source(p_source_id text, p_owner text, p_ttl_seconds integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare s public.watcher_sources; st public.watcher_source_state; n timestamptz;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then return null; end if;
 if not public.watcher_text_ok(p_owner,200) or p_ttl_seconds is null or p_ttl_seconds not between 1 and 300 then raise exception 'WATCHER_INVALID_LEASE'; end if;
 select * into strict s from public.watcher_sources where id=p_source_id for share;
 if s.definition->>'enabled'<>'true' then return null; end if;
 select * into strict st from public.watcher_source_state where source_id=p_source_id for update;
 n:=clock_timestamp();
 if st.lease_expires_at>n then return null; end if;
 update public.watcher_source_state set lease_token=gen_random_uuid(),lease_owner=p_owner,lease_expires_at=n+make_interval(secs=>p_ttl_seconds),
 consecutive_failures=consecutive_failures+case when st.lease_token is not null then 1 else 0 end,
 last_failure_code=case when st.lease_token is not null then 'LEASE_EXPIRED' else last_failure_code end
 where source_id=p_source_id returning * into st;
 return jsonb_build_object('source_id',s.id,'token',st.lease_token,'owner',st.lease_owner,'expires_at',st.lease_expires_at,'config_version',s.config_version,'state_version',st.state_version);
end $function$;
