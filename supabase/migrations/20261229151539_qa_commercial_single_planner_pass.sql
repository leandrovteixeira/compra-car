-- QA only. Same admission and finances; pick newly queued work on the next poll.
CREATE OR REPLACE FUNCTION public.qa_commercial_previous_qa_s28_flight_poll()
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
revoke all on function public.qa_commercial_previous_qa_s28_flight_poll() from public,anon,authenticated;
grant execute on function public.qa_commercial_previous_qa_s28_flight_poll() to service_role;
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
