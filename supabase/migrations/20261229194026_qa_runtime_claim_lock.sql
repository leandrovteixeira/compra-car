-- Enforce the same global lock even if the bounded helper is called directly.
do $guard$ begin
 if md5(pg_get_functiondef('public.qa_runtime_claim_ready(public.qa_execution_policy_revisions)'::regprocedure))<>'012e4e46abe8332e68c45c959f95922c' then raise exception 'RUNTIME_CLAIM_LOCK_DRIFT';end if;
end $guard$;
CREATE OR REPLACE FUNCTION public.qa_runtime_claim_ready(p qa_execution_policy_revisions)
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
end $function$;
