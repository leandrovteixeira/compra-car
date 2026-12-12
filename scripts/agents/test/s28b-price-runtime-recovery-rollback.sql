-- Recover the two real pre-provider Price failures only inside a rollback transaction.
begin;
set local statement_timeout='20s';
do $test$
declare p public.qa_execution_policy_revisions; actor uuid; v bigint; entries jsonb;
  settings jsonb; approval uuid:=gen_random_uuid(); j public.agent_jobs; n int:=0;
  before_jobs int; before_reserves int; snapshot jsonb;
begin
  select count(*) into before_jobs from public.agent_jobs;
  select count(*) into before_reserves from public.agent_spend_reservations;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  actor:=p.actor_id;
  entries:=p.profiles#>'{fipePilot,entries}';
  settings:=jsonb_set(p.profiles->'brandPlanner','{limitsByStage,PRICE_INTELLIGENCE,maxAttempts}','2');
  v:=public.qa_s28b_record_planner_policy(p.version,settings,actor,'Rollback safe Price context recovery test');
  perform public.qa_s28_authorize_fipe_batch(v,actor,approval,entries,'Rollback server-role context validation and existing job recovery');
  loop
    select * into j from public.claim_next_agent_job();
    exit when j.id is null;
    n:=n+1;
    if n>2 or j.input#>>'{s28Planner,attempts}'<>'2'
      or jsonb_array_length(j.input#>'{s28Planner,priorFailures}')<>1
      or exists(select from public.claim_next_agent_job()) then raise exception 'TEST_RECOVERY_AUDIT_OR_SLOT'; end if;
    if j.job_type<>'PRICE_INTELLIGENCE' or j.input->>'provider'<>'source-first'
      or j.id not in ('c56a03f2-fa80-4d12-8099-10c0d3cb4c53'::uuid,'32357e6f-d49c-414f-a315-da126a5b9d5b'::uuid)
    then raise exception 'TEST_ORIGINAL_PRICE_JOB_NOT_RECOVERED';end if;
    perform public.fail_agent_job(j.id,'{"code":"SYNTHETIC_ROLLBACK_TEST"}'::jsonb);
  end loop;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if n<>2 or not p.paused or p.mode<>'DISABLED'
    or (select count(*) from public.agent_jobs)<>before_jobs
    or (select count(*) from public.agent_spend_reservations)<>before_reserves
  then raise exception 'TEST_RECOVERY_DUPLICATED_JOB_OR_NOT_PAUSED'; end if;
end $test$;
select 'TWO_ORIGINAL_PRICE_JOBS_RECOVERED_NO_NEW_JOBS_OR_RESERVES' as result;
rollback;
