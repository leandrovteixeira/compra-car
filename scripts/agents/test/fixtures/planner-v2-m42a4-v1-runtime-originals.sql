-- Actual QA V1 runtime roots. Isolation only; these are not replacement production functions.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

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
end ;
end;$function$
;
CREATE OR REPLACE FUNCTION public.qa_m41_register_entity_worker(p_boot timestamp with time zone, p_commit text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform bootsy_authority.assert_current();
 update public.qa_runtime_worker_capabilities set capabilities=capabilities||'"ENTITY_SOURCE_RESEARCH_V1"'::jsonb
 where boot_at=p_boot and commit_sha=p_commit and not capabilities ? 'ENTITY_SOURCE_RESEARCH_V1';
 if not exists(select from public.qa_runtime_worker_capabilities where boot_at=p_boot and commit_sha=p_commit)
  then raise exception 'SOURCE_RESEARCH_WORKER_NOT_REGISTERED';end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_runtime_claim_ready(p qa_execution_policy_revisions)
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs;c jsonb;begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 for j in select a.* from public.agent_jobs a left join public.qa_runtime_job_state s on s.job_id=a.id
  where a.status='QUEUED' and (s.retry_at is null or s.retry_at<=now() or s.contract->>'policyVersion'<>p.version::text)
  order by case a.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 else 2 end,
   s.checked_at nulls first,a.created_at,a.id limit 4 for update of a skip locked
 loop
  c:=public.qa_runtime_job_contract(p,j);
  if c->>'executor'='DATABASE' then c:=c||'{"allowed":false,"reason":"INLINE_DATABASE_EXECUTION_ONLY","recovery":"ATOMIC_DATABASE_CONTROLLER_RECOVERY"}'::jsonb;end if;
  insert into public.qa_runtime_job_state(job_id,contract,retry_at) values(j.id,c,
   case when c->>'allowed'='true' then null else now()+interval '30 seconds' end)
  on conflict(job_id) do update set contract=excluded.contract,checked_at=now(),retry_at=excluded.retry_at;
  if c->>'workerClaimable'='true' and c->>'allowed'='true' then
   return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now() where id=j.id and status='QUEUED' returning *;
   return;
  end if;
 end loop;
end ;
end;$function$
;
CREATE OR REPLACE FUNCTION public.qa_runtime_register_worker(p_boot timestamp with time zone, p_commit text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ begin
 if p_commit !~ '^[a-f0-9]{40}$' or p_boot>now()+interval '1 minute' then raise exception 'RUNTIME_WORKER_IDENTITY_INVALID';end if;
 insert into public.qa_runtime_worker_capabilities(boot_at,commit_sha,capabilities)
 values(p_boot,p_commit,'["RUNTIME_ADMISSION_V1","RUNTIME_SPEC_V1","RUNTIME_FAILURE_V1"]')
 on conflict(boot_at) do update set last_seen_at=now() where qa_runtime_worker_capabilities.commit_sha=p_commit;
 if to_regprocedure('public.qa_runtime_recover_stale()') is not null then perform public.qa_runtime_recover_stale();end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28e_recover_brand(p_boot timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs; r public.agent_runs; p public.qa_execution_policy_revisions;
 receipt jsonb; source jsonb; history jsonb;
begin
 if p_boot is null or p_boot>clock_timestamp()+interval '5 seconds' then raise exception 'INVALID_BOOT'; end if;
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return '{"status":"WAITING"}'; end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;

 select * into j from public.agent_jobs where status='RUNNING' and claimed_at<p_boot
  and (input->>'provider'='semantic-evidence' or (job_type='SOURCE_MONITOR' and input#>>'{s28Planner,reason}'='BRAND_SOURCE_MONITOR_ZERO_PROVIDER'))
  order by claimed_at limit 1 for update;
 if found then
  if greatest(j.claimed_at,j.updated_at)>clock_timestamp()-interval '60 seconds' then return '{"status":"WAITING"}';end if;
  if exists(select from public.agent_spend_reservations where job_id=j.id) then return '{"status":"POLICY_OR_RESERVATION_BLOCK"}';end if;
  select * into r from public.agent_runs where j.input->>'provider'='semantic-evidence' and id=j.id and status='COMPLETED' and brand=j.brand and market=j.market
   and agent_type=j.job_type and provider='semantic-evidence' and summary->>'aiCalls'='0'
   and input->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}';
  if found then
   perform public.complete_agent_job(j.id,r.id);
   return jsonb_build_object('status','REUSED_COMMITTED_RUN','jobId',j.id,'runId',r.id);
  end if;
  update public.agent_jobs set status='FAILED',completed_at=now(),error=jsonb_build_object('code',case when j.job_type='SOURCE_MONITOR' then 'SOURCE_MONITOR_INTERRUPTED' else 'SEMANTIC_INTERRUPTED' end),
   input=input||jsonb_build_object('semanticRecovery',coalesce(input->'semanticRecovery','[]'::jsonb)||
    jsonb_build_array(jsonb_build_object('at',now(),'claimedAt',j.claimed_at,'workerBoot',p_boot,'outcome','RESUMABLE_FROZEN_EVIDENCE')))
   where id=j.id;
  return jsonb_build_object('status','RESUMABLE_FROZEN_EVIDENCE','jobId',j.id);
 end if;
 select * into j from public.agent_jobs where status='RUNNING' and claimed_at<p_boot
 
   and job_type='BRAND_CONNECTOR' and market='BR' and brand='Ford'
   and input->>'provider'='classified-sources' and input->>'fordConfigurator'='true'
   order by claimed_at limit 1 for update;
 if not found then return '{"status":"IDLE"}'; end if;
 if greatest(j.claimed_at,j.updated_at)>clock_timestamp()-interval '60 seconds' then
   return '{"status":"WAITING"}';
 end if;
 if j.run_id is not null or public.qa_s28_job_start_allowed(p,j) is not true
   or public.qa_s28e_open(p,j) is not true or jsonb_typeof(j.input->'s28Planner') is distinct from 'object'
   or exists(select from public.agent_spend_reservations where job_id=j.id)
 then return jsonb_build_object('status','POLICY_OR_RESERVATION_BLOCK','jobId',j.id); end if;
 select * into r from public.agent_runs where id::text=j.input#>>'{brandHandoffBundle,run,id}' for share;
 receipt:=j.input#>'{sourceReceipts,0}';
 source:=j.input#>'{classifiedSources,0}';
 if not found or r.created_at<j.claimed_at or r.status is distinct from 'COMPLETED'
   or (r.agent_type,r.brand,r.market,r.provider,r.run_mode) is distinct from
     (j.job_type,j.brand,j.market,'classified-sources'::text,'DETERMINISTIC_CANONICAL_HANDOFF'::text)
   or r.summary->>'aiCalls' is distinct from '0' or r.input is distinct from j.input#>'{brandHandoffBundle,run,input}'
   or r.summary is distinct from j.input#>'{brandHandoffBundle,run,summary}'
   or r.input->'classifiedSources' is distinct from j.input->'classifiedSources'
   or j.input->'sourceReceipts' is distinct from jsonb_build_array(receipt)
   or j.input->'classifiedSources' is distinct from jsonb_build_array(source)
   or receipt->>'stage' is distinct from 'COMPLETE' or receipt->>'responseReceived' is distinct from 'true'
   or receipt->>'httpStatus' is distinct from '200' or receipt->>'sourceUrl' is distinct from source->>'url'
   or receipt->>'contentSha256' is distinct from source->>'sha256'
   or not exists(select from public.agent_source_snapshots s where s.content_sha256=source->>'sha256'
     and s.source_url=source->>'url' and s.observed_at>=j.claimed_at)
   or exists(select from public.agent_jobs where run_id=r.id)
 then return jsonb_build_object('status','UNVERIFIED_COMMIT','jobId',j.id); end if;
 history:=jsonb_build_object('reason','INTERRUPTED_BEFORE_ACK','claimedAt',j.claimed_at,
   'previousError',j.error,'workerBoot',p_boot,'reconciledAt',clock_timestamp(),
   'outcome','REUSED_COMMITTED_RUN','runId',r.id,'sha256',source->>'sha256');
 update public.agent_jobs set input=jsonb_set(input,'{s28Planner,recoveryHistory}',
   coalesce(input#>'{s28Planner,recoveryHistory}','[]')||jsonb_build_array(history)) where id=j.id;
 perform public.complete_agent_job(j.id,r.id);
 return jsonb_build_object('status','REUSED_COMMITTED_RUN','jobId',j.id,'runId',r.id);
end ;
end;$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28e_worker_policy()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('version',p.version,'mode',p.mode,'paused',p.paused,'enabled',b.enabled,
 'slots',p.global_slots,'brandSlots',p.brand_slots,'month',p.month_usd,'day',p.day_usd,'agentDay',p.agent_day_usd)
 from public.qa_execution_policy_revisions p cross join public.qa_budget_policy b
 where b.singleton order by p.version desc limit 1
$function$
;
