CREATE OR REPLACE FUNCTION public.qa_watcher_schedule_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jsonb;v jsonb;n integer:=0;p public.qa_execution_policy_revisions;
begin
 perform pg_advisory_xact_lock(28301230);
 -- Reuse the Flight clock even when the agent Worker is unavailable. No job dispatch or AI here.
 if pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  perform public.qa_s28e_tick(p);
 end if;
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'='true' and c->>'admissionWindow' is not null then
  with added as(insert into public.watcher_schedule_jobs(source_id,window_utc)
   values('motor1-br-pilot',(c->>'admissionWindow')::timestamptz) on conflict(source_id,window_utc) do nothing returning id)
  select count(*) into n from added;
 end if;
 v:=public.qa_watcher_chain_health()||c||jsonb_build_object('status',case when c->>'allowed'='true' then 'ADMITTED' else c->>'status' end,'inserted',n,'aiCalls',0,'coverage','CURRENT_FEED_ONLY');
 insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt) values((c->>'policyVersion')::bigint,v->>'status',v);
 return v;
end $function$
;
