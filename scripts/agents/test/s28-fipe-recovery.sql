-- Disposable fixture only. Reuse the two-slot test batch, one claim at a time.
begin;
do $test$
declare actor uuid:='10000000-0000-4000-8000-000000000001';
  initial public.agent_jobs; generic_job public.agent_jobs; retry_job public.agent_jobs;
  ended public.qa_execution_policy_revisions; entries jsonb:=fixture_fipe_batch_entries(2);
  approval uuid:='00000000-0000-0000-0000-000000000123';
begin
  select * into strict initial from agent_jobs where status='RUNNING';
  update agent_jobs set status='FAILED',completed_at=now(),error='{"code":"FIPE_HTTP_502"}' where id=initial.id;
  select * into strict generic_job from claim_next_agent_job();
  update agent_jobs set status='FAILED',completed_at=now(),error='{"code":"AGENT_JOB_EXECUTION_FAILED"}' where id=generic_job.id;
  if exists(select from claim_next_agent_job()) then raise exception 'previous batch unexpectedly active'; end if;
  select * into strict ended from qa_execution_policy_revisions order by version desc limit 1;
  perform qa_s28_authorize_fipe_batch(ended.version,actor,approval,entries,'Fixture approved recovery batch');
  select * into strict retry_job from claim_next_agent_job();
  if retry_job.id is distinct from initial.id or retry_job.input#>>'{s28Planner,attempts}'<>'2'
    or retry_job.input#>>'{s28Planner,recovery,error,code}' is distinct from 'FIPE_HTTP_502'
    or not qa_s28b_can_start_fipe(retry_job.id)
    or (select count(*) from agent_jobs)<>2
  then raise exception 'recovery did not reuse exact job and history'; end if;
  update agent_jobs set status='FAILED',completed_at=now(),error='{"code":"FIPE_HTTP_502"}' where id=retry_job.id;
  if exists(select from claim_next_agent_job()) then raise exception 'generic failure was retried'; end if;
  select * into strict ended from qa_execution_policy_revisions order by version desc limit 1;
  if ended.profiles#>>'{fipePilot,outcomes,1,outcome}' is distinct from 'RETRY_BLOCKED'
    or not ended.paused then raise exception 'recovery batch did not close safely'; end if;
  perform qa_s28_authorize_fipe_batch(ended.version,actor,'00000000-0000-0000-0000-000000000124',
    entries,'Fixture reject repeated recovery');
  if exists(select from claim_next_agent_job()) or (select count(*) from agent_jobs)<>2
    or exists(select from agent_spend_reservations)
  then raise exception 'bounded job recovery exceeded'; end if;
end $test$;
rollback;
select 'Transient failure reuses the same Agent Job once; generic and exhausted failures stay blocked';
