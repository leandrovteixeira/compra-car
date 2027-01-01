CREATE OR REPLACE FUNCTION public.qa_s28_flight_checkpoint(p_job uuid, p_claimed timestamp with time zone, p_outcome jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs;
begin
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed
 and job_type in ('MMV_DISCOVERY','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE','BRAND_CONNECTOR','PRODUCT_YEAR','WATCHER') and market='BR' and input->>'provider'='flight-paid' for update;
 if p_outcome#>>'{diagnostic,clientRequestId}' is distinct from j.id::text
 or jsonb_typeof(p_outcome->'diagnostic') is distinct from 'object'
 or not (p_outcome ? 'receipt') or octet_length(p_outcome::text)>32768 then raise exception 'INVALID_FLIGHT_OUTCOME';end if;
 if j.input ? 'mmvFlight' then
  if j.input->'mmvFlight' is distinct from p_outcome then raise exception 'FLIGHT_OUTCOME_CONFLICT';end if;
  return;
 end if;
 if j.status<>'RUNNING' then raise exception 'FLIGHT_CLAIM_CLOSED';end if;
 update public.agent_jobs set input=input||jsonb_build_object('mmvFlight',p_outcome),updated_at=now() where id=p_job;
end $function$;
