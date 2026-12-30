create function public.qa_watcher_schedule_contract() returns jsonb language plpgsql stable set search_path='' as $fn$
declare p public.qa_execution_policy_revisions;cfg jsonb;w record;f integer;h integer;a boolean;reason text;slot timestamptz;next_slot timestamptz;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 cfg:=p.profiles#>'{agentSchedules,WATCHER}';f:=coalesce((cfg->>'frequency')::int,0);h:=coalesce((cfg->>'hour')::int,0);a:=coalesce((cfg->>'autoRun')::boolean,false);
 select last_at,scanned_at into w from public.qa_s28e_windows where agent='WATCHER' and last_at<=now()
 and scanned_at is not null and now()<scanned_at+interval '1 hour'
 and public.qa_s28_brand_policy_reason(p,brand,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 order by scanned_at desc limit 1;
 select min(next_at) into next_slot from public.qa_s28e_windows where agent='WATCHER'
 and public.qa_s28_brand_policy_reason(p,brand,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
 reason:=case when p.paused then 'BLOCKED_PAUSED'
 when p.mode not in('SUPERVISED','AUTONOMOUS') then 'BLOCKED_GLOBAL_MODE'
 when not public.qa_s28_read_agent_control('WATCHER') then 'BLOCKED_AGENT_DISABLED'
 when not exists(select from jsonb_object_keys(p.profiles->'brandControls') b where public.qa_s28_brand_policy_reason(p,b,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK') then 'BLOCKED_BRAND_SCOPE'
 when a then 'ELIGIBLE_AUTO_RUN'
 when w.scanned_at is not null then 'ELIGIBLE_SCHEDULE_WINDOW'
 when f=0 then 'SCHEDULE_DISABLED' else 'WAITING_SCHEDULE' end;
 if w.last_at is not null then slot:=w.last_at;
 elsif a and f in(1,2,3,4,6,8,12,24) then slot:=public.qa_s28e_next(now(),f,h)-make_interval(hours=>24/f);end if;
 return jsonb_build_object('revision','WATCHER_SCHEDULE_V2','policyVersion',p.version,'allowed',reason like 'ELIGIBLE_%',
 'status',reason,'autoRun',a,'frequency',f,'hour',h,'timezone','America/Sao_Paulo','nextAt',next_slot,'admissionWindow',slot);
end $fn$;
revoke all on function public.qa_watcher_schedule_contract() from public,anon,authenticated;
grant execute on function public.qa_watcher_schedule_contract() to service_role;

create or replace function public.qa_watcher_schedule_tick() returns jsonb language plpgsql set search_path='' as $fn$
declare c jsonb;v jsonb;n integer:=0;
begin
 perform pg_advisory_xact_lock(28301230);
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'='true' and c->>'admissionWindow' is not null then
  with added as(insert into public.watcher_schedule_jobs(source_id,window_utc)
   values('motor1-br-pilot',(c->>'admissionWindow')::timestamptz) on conflict(source_id,window_utc) do nothing returning id)
  select count(*) into n from added;
 end if;
 v:=public.qa_watcher_chain_health()||c||jsonb_build_object('status',case when c->>'allowed'='true' then 'ADMITTED' else c->>'status' end,'inserted',n,'aiCalls',0,'coverage','CURRENT_FEED_ONLY');
 insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt) values((c->>'policyVersion')::bigint,v->>'status',v);
 return v;
end $fn$;
create or replace function public.watcher_claim_schedule_job() returns setof public.watcher_schedule_jobs
language plpgsql set search_path='' as $fn$
declare c jsonb;v_id uuid;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'<>'true' or exists(select from public.agent_jobs where status='RUNNING')
 or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 select id into v_id from public.watcher_schedule_jobs where status='QUEUED' and source_id='motor1-br-pilot'
 order by window_utc,id limit 1 for update skip locked;
 if v_id is null then return;end if;
 return query update public.watcher_schedule_jobs set status='RUNNING',claimed_at=now() where id=v_id and status='QUEUED' returning *;
end $fn$;
CREATE OR REPLACE FUNCTION public.watcher_ai_claim_revision()
 RETURNS TABLE(revision_id uuid, article_title text, article_excerpt text)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_revision uuid;
begin
 if public.qa_watcher_schedule_contract()->>'allowed'<>'true' then return;end if;
 perform pg_advisory_xact_lock(24901027);
 -- Daily limit in Sao Paulo: 20 reservations * $0.05 maximum permitted cost per item = $1.
 -- Reservations are counted even if processing fails, avoiding repeated billable attempts.
 if (select count(*) from public.watcher_ai_revision_jobs
     where claimed_at >= (date_trunc('day',now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo')
       and claimed_at < ((date_trunc('day',now() at time zone 'America/Sao_Paulo') + interval '1 day') at time zone 'America/Sao_Paulo')) >= 20
 then return; end if;
 select r.id into v_revision
 from public.watcher_article_revisions r
 join public.watcher_feed_items i on i.id=r.feed_item_id
 where i.source_id='motor1-br-pilot'
 and not exists(select 1 from public.watcher_ai_revision_jobs j where j.revision_id=r.id)
 order by r.first_observed_at,r.id limit 1;
 if v_revision is null then return; end if;
 insert into public.watcher_ai_revision_jobs(revision_id,source_id,model)
 values(v_revision,'motor1-br-pilot','gpt-5.4-mini')
 on conflict do nothing;
 if not found then return; end if;
 return query select r.id,r.item_payload->>'title',r.item_payload->>'excerpt'
 from public.watcher_article_revisions r where r.id=v_revision;
end $function$
;
