CREATE OR REPLACE FUNCTION public.qa_runtime_assert_claim(p_job uuid, p_claimed timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;j public.agent_jobs;c jsonb;begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed and status='RUNNING';
 c:=public.qa_runtime_job_contract(p,j);
 if c->>'allowed' is distinct from 'true' or c->>'executor' is distinct from 'WORKER' then raise exception 'RUNTIME_ADMISSION_CHANGED';end if;
 return c;
end $function$

