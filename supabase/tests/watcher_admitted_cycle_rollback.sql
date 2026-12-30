-- A temporary policy fixture is visible only inside this rolled-back transaction.
-- No Worker can see these jobs and no HTTP/provider is called.
begin;
set local statement_timeout='20s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
insert into public.qa_execution_policy_revisions(mode,paused,day_usd,month_usd,global_slots,brand_slots,agent_day_usd,actor_id,reason,profiles)
 select mode,paused,day_usd,month_usd,global_slots,brand_slots,agent_day_usd,actor_id,'QA_ROLLBACK_WATCHER_ADMISSION_FIXTURE',
 jsonb_set(profiles,'{agentControls,WATCHER}','true') from public.qa_execution_policy_revisions order by version desc limit 1;
do $test$
declare v jsonb;n integer:=0;r uuid;before_count integer;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then raise exception 'FIXTURE_NOT_ENABLED';end if;
 for i in 1..20 loop
  v:=public.qa_watcher_schedule_tick();
  if (v->>'inserted')::int not between 0 and 4 then raise exception 'UNBOUNDED_WATCHER_ADMISSION';end if;
  n:=n+(v->>'inserted')::int;
  exit when (v->>'inserted')::int=0;
 end loop;
 if (public.qa_watcher_schedule_tick()->>'inserted')::int<>0 then raise exception 'WATCHER_WINDOW_REPLAY_NOT_IDEMPOTENT';end if;
 if exists(select source_id,window_utc from public.watcher_schedule_jobs group by 1,2 having count(*)>1) then raise exception 'WATCHER_WINDOW_DUPLICATE';end if;
 select revision_id into r from public.watcher_ai_revision_jobs where state='COMPLETED' limit 1;
 select count(*) into before_count from public.watcher_candidates;
 update public.watcher_ai_revision_jobs set state='RUNNING' where revision_id=r;
 update public.watcher_ai_revision_jobs set state='COMPLETED' where revision_id=r;
 if not exists(select from public.qa_watcher_scheduler_receipts where status='CANDIDATE_RECOVERY_COMPLETED' and receipt->>'revisionId'=r::text) then raise exception 'ANALYSIS_HANDOFF_MISSING';end if;
 if (select count(*) from public.watcher_candidates)<>before_count then raise exception 'CANDIDATE_REPLAY_DUPLICATE';end if;
end $test$;
-- Inject a projection failure only inside the rollback fixture. The measured analysis must survive.
create or replace function public.qa_watcher_recover_candidates() returns jsonb language plpgsql set search_path='' as $mock$
begin raise exception 'QA_PROJECTION_FAILURE_FIXTURE' using errcode='22000';end $mock$;
do $test$
declare r uuid;
begin
 select revision_id into r from public.watcher_ai_revision_jobs where state='COMPLETED' limit 1;
 update public.watcher_ai_revision_jobs set state='RUNNING' where revision_id=r;
 update public.watcher_ai_revision_jobs set state='COMPLETED' where revision_id=r;
 if not exists(select from public.watcher_ai_revision_jobs where revision_id=r and state='COMPLETED') then raise exception 'PROJECTION_FAILED_ANALYSIS';end if;
 if not exists(select from public.qa_watcher_scheduler_receipts where status='CANDIDATE_RECOVERY_PENDING' and receipt->>'revisionId'=r::text and receipt->>'sqlstate'='22000') then raise exception 'PROJECTION_FAILURE_NOT_OBSERVABLE';end if;
 update public.watcher_feed_items set last_seen_at=now() where id=(select id from public.watcher_feed_items limit 1);
 if public.qa_watcher_chain_health()->>'status'<>'CANDIDATE_RECOVERY_PENDING' then raise exception 'LATEST_PROJECTION_RECEIPT_NOT_REFLECTED';end if;
end $test$;
rollback;
