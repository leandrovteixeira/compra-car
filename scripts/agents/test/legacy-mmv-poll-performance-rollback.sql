-- QA ONLY. Real Planner, simulated open window, 8s per statement. All ROLLBACK.
-- Prepend the migration after BEGIN before testing an undeployed migration.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
set local statement_timeout='8s';
update public.qa_s28e_windows set scanned_at=now() where agent in('MMV_DISCOVERY','PRODUCT_YEAR');
create temp table legacy_claim_times(ms numeric);
do $$ declare t timestamptz:=clock_timestamp();begin perform public.claim_next_agent_job();insert into pg_temp.legacy_claim_times values(extract(epoch from clock_timestamp()-t)*1000);end $$;
do $$ declare t timestamptz:=clock_timestamp();begin perform public.claim_next_agent_job();insert into pg_temp.legacy_claim_times values(extract(epoch from clock_timestamp()-t)*1000);end $$;
do $$ declare t timestamptz:=clock_timestamp();begin perform public.claim_next_agent_job();insert into pg_temp.legacy_claim_times values(extract(epoch from clock_timestamp()-t)*1000);end $$;
do $$ declare t timestamptz:=clock_timestamp();begin perform public.claim_next_agent_job();insert into pg_temp.legacy_claim_times values(extract(epoch from clock_timestamp()-t)*1000);end $$;
do $$ declare t timestamptz:=clock_timestamp();begin perform public.claim_next_agent_job();insert into pg_temp.legacy_claim_times values(extract(epoch from clock_timestamp()-t)*1000);end $$;
do $$ begin
 if exists(select from public.qa_legacy_mmv_reconciliations where outcome in('BACKOFF','WAIT_CHANGED_EVIDENCE'))
 then raise exception 'POLL_RECONCILIATION_FAILED';end if;
 if exists(select from pg_temp.legacy_claim_times where ms>=8000) then raise exception 'POLL_EXCEEDED_8S';end if;
end $$;
select jsonb_build_object('simulation',true,'pollMs',(select jsonb_agg(ms) from pg_temp.legacy_claim_times),
 'evaluations',(select count(*) from public.qa_legacy_mmv_reconciliations)) receipt;
rollback;
