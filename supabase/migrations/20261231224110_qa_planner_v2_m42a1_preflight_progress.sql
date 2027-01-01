-- QA M4.2A.1. Separate bounded planning phases; keep the 8s role deadline and every financial validator.
set local lock_timeout='2s';set local statement_timeout='8s';
CREATE OR REPLACE FUNCTION public.qa_s28_paid_source_phase(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare b text;j public.agent_jobs;fingerprint text;begin
 update public.agent_jobs set status='CANCELLED',completed_at=now(),updated_at=now(),error='{"code":"STALE_COMMERCIAL_POLICY"}'
  where status='QUEUED' and input->>'provider'='commercial-source' and input->>'revision' is distinct from p.version::text;
 if p.paused or p.mode<>'SUPERVISED' or public.qa_runtime_queue_busy(p) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or public.qa_runtime_queue_busy(p) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  if public.qa_s28_brand_policy_reason(p,b,'PRICE_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  fingerprint:=md5(jsonb_build_array('COMMERCIAL_SOURCE_V1',b,
  exists(select from public.qa_review_readiness where status='INVESTIGATING' and public.qa_s28f_key(contract->>'brand')=b and reason<>'FIPE_CANDIDATE_OWNS_REVIEW' and public.qa_review_active(entity_kind,entity_id)),
   (select case when count(*)=1 then min(c.fingerprint) else md5(string_agg(c.fingerprint,':' order by c.id)) end from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=b),
   (select jsonb_agg(jsonb_build_array(id,mmv_id,model_year,version) order by id) from public.products
    where is_active and public.qa_s28f_key(brand)=b),
   (select max(confirmed_at) from public.agent_source_change_events ev where ev.market='BR'
    and public.qa_s28f_key(ev.brand)=b and ev.confirmation_status='CONFIRMED'
    and ev.semantic_state in ('RELEVANT','UNKNOWN') and ev.handoff_status is distinct from 'DISCARDED'))::text);
  if exists(select from public.agent_jobs prior where prior.input->>'provider'='commercial-source' and prior.brand=b
   and (prior.status in ('RUNNING','QUEUED') or
    (prior.status<>'FAILED' and prior.input#>>'{sourceMonitorReceipt,outcome}' is distinct from 'EXTRACTION_FAILED'
      and prior.input->>'evidenceVersion'=fingerprint and prior.created_at>now()-interval '6 hours')
    or ((prior.status='FAILED' or prior.input#>>'{sourceMonitorReceipt,outcome}'='EXTRACTION_FAILED')
      and prior.input->>'reviewStorageRevision'='EXCERPT_1000_V1' and (prior.created_at>now()-interval '1 hour' or not public.qa_runtime_source_retry_allowed(prior))))) then continue;end if;
  j.id:=gen_random_uuid();j.job_type:='SOURCE_MONITOR';j.market:='BR';j.brand:=b;j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','commercial-source','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
    'evidenceVersion',fingerprint,'reviewStorageRevision','EXCERPT_1000_V1','retryOfJob',
    (select prior.id from public.agent_jobs prior where prior.brand=b and prior.input->>'provider'='commercial-source'
      and prior.status='FAILED' and prior.input->>'evidenceVersion'=fingerprint order by prior.created_at desc limit 1),'origin','PRICE_ADAPTIVE_SOURCE_RECOVERY');
  if not public.qa_commercial_source_allowed(p,j) then continue;end if;
  insert into public.agent_jobs(id,job_type,market,brand,created_by,input)
  values(j.id,j.job_type,j.market,j.brand,j.created_by,j.input);
  update public.qa_review_readiness set recovery_job_id=j.id where status='INVESTIGATING'
   and public.qa_s28f_key(contract->>'brand')=b and public.qa_review_active(entity_kind,entity_id);
  return;
 end loop;
 return;
end ;
end;$function$
;
revoke all on function public.qa_s28_paid_source_phase(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.qa_s28_paid_price_phase(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare scope jsonb;b text;c jsonb;begin
 if p.paused or p.mode<>'SUPERVISED' or p.actor_id is null or not exists(select from public.qa_budget_policy where singleton and enabled)
  or public.qa_runtime_queue_busy(p) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions) or public.qa_runtime_queue_busy(p) then return;end if;
 scope:=public.qa_price_my_next_admission(p,'PRICE_ADMISSION');b:=scope->>'brand';
 if b is not null then
  c:=public.qa_price_chain_preflight(p,b)->'candidate';
  if c is not null then
   insert into public.agent_jobs(job_type,market,brand,created_by,input)
   values('PRICE_INTELLIGENCE','BR',b,p.actor_id,c||jsonb_build_object('revision',p.version,'provider','flight-paid'));return;
  end if;
 end if;
 return;
end ;
end;$function$
;
revoke all on function public.qa_s28_paid_price_phase(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
do $guard$ begin
 if md5(pg_get_functiondef('public.qa_s28_paid_plan(public.qa_execution_policy_revisions)'::regprocedure))<>'75d321f40ae53876f5a69fa7af0d2cb6'
 or md5(pg_get_functiondef('public.qa_s28_flight_poll()'::regprocedure))<>'11a0321261698b063deb73fed6fdc697'
 then raise exception 'M42A1_PREFLIGHT_DRIFT';end if;end $guard$;
create or replace function public.qa_s28_paid_plan(p public.qa_execution_policy_revisions) returns void
language plpgsql set search_path='' as $f$
declare step bigint;
begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if;
 insert into public.qa_runtime_preflight_cursor(stage,brand) values('PAID_PLAN_PHASE','*') on conflict do nothing;
 select cursor_id into strict step from public.qa_runtime_preflight_cursor where stage='PAID_PLAN_PHASE' and brand='*' for update;
 case mod(step,4)
 when 0 then perform public.qa_watcher_flight_plan(p);
 when 1 then perform public.qa_s28_paid_source_phase(public.qa_runtime_planning_policy(p));
 when 2 then perform public.qa_s28_paid_price_phase(public.qa_runtime_planning_policy(p));
 else perform public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(public.qa_runtime_planning_policy(p));
 end case;
 update public.qa_runtime_preflight_cursor set cursor_id=step+1,checked_at=clock_timestamp(),
  state=jsonb_build_object('phase',mod(step,4),'nextPhase',mod(step+1,4),'checkpoint','COMMITTED_PHASE_NO_FINANCIAL_BYPASS'),
  input_version=p.version::text where stage='PAID_PLAN_PHASE' and brand='*';
end $f$;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_poll()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare p public.qa_execution_policy_revisions; failure_state text; failure_context text; failure_stage text; poll_phase bigint;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 perform public.qa_s28_flight_finish(j.id,j.claimed_at,null) from public.agent_jobs j
 where j.status='RUNNING' and j.input->>'provider'='flight-paid' and j.claimed_at<now()-interval '5 minutes';
 perform public.qa_runtime_recover_stale();
 perform public.qa_autonomy_reconcile_one();
 -- Intake owns the next free slot while authorized RSS windows are pending.
 if public.qa_watcher_schedule_contract()->>'allowed'='true'
  and exists(select from public.watcher_schedule_jobs where status in('QUEUED','RUNNING')) then return;end if;
 -- A completed RPC commits its checkpoint; never append paid planning to a full V1 claim pass.
 insert into public.qa_runtime_preflight_cursor(stage,brand) values('FLIGHT_POLL_PHASE','*') on conflict do nothing;
 select cursor_id into strict poll_phase from public.qa_runtime_preflight_cursor where stage='FLIGHT_POLL_PHASE' and brand='*' for update;
 update public.qa_runtime_preflight_cursor set cursor_id=poll_phase+1,checked_at=clock_timestamp(),state=jsonb_build_object('phase',mod(poll_phase,2)) where stage='FLIGHT_POLL_PHASE' and brand='*';
 if mod(poll_phase,2)=1 then
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if exists(select from public.qa_budget_policy where singleton and enabled)
   and p.profiles#>>'{operationalChange,after,aiGate}'='true'
   and not exists(select from public.watcher_schedule_jobs where status='RUNNING') then perform public.qa_s28_paid_plan(p);end if;
  return;
 end if;
 return query select * from public.claim_next_agent_job();
 if found or not exists(select from public.qa_budget_policy where singleton and enabled) then return;end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 -- Paid investigation planning receives its own next RPC phase and unchanged financial preflight.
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
end ;
end;$function$
;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
 where signature in('qa_s28_paid_plan(qa_execution_policy_revisions)','qa_s28_flight_poll()');
insert into bootsy_authority.root_fences(signature,previous_hash,current_hash,original_definition,original_acl)
 select p.oid::regprocedure::text,md5(pg_get_functiondef(p.oid)),md5(pg_get_functiondef(p.oid)),pg_get_functiondef(p.oid),p.proacl::text from pg_proc p
 where p.oid in ('public.qa_s28_paid_source_phase(public.qa_execution_policy_revisions)'::regprocedure,'public.qa_s28_paid_price_phase(public.qa_execution_policy_revisions)'::regprocedure);

