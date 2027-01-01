CREATE OR REPLACE FUNCTION public.complete_agent_job(p_job_id uuid, p_run_id uuid)
 RETURNS agent_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  result public.agent_jobs;
begin
  update public.agent_jobs
  set status='COMPLETED',
      run_id=p_run_id,
      completed_at=now(),
      error=null,
      updated_at=now()
  where id=p_job_id and status='RUNNING'
  returning * into result;
  if result.id is null then raise exception 'AGENT_JOB_NOT_RUNNING'; end if;
  return result;
end;
$function$

;
