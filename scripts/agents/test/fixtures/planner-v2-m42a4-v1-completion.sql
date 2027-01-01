-- Actual QA V1 completion, fixture only.
CREATE OR REPLACE FUNCTION public.complete_agent_job_without_run(p_job_id uuid)
 RETURNS agent_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare result public.agent_jobs;
begin
  update public.agent_jobs
  set status='COMPLETED',completed_at=now(),error=null,updated_at=now()
  where id=p_job_id and status='RUNNING'
  returning * into result;
  if result.id is null then raise exception 'AGENT_JOB_NOT_RUNNING'; end if;
  return result;
end;
$function$
;
