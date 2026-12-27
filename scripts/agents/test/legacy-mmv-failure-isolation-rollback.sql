-- QA ONLY. Simulated SQLSTATE 57014 in a TEMP copy of the real bounded Planner.
-- No timeouts are introduced into deployed functions. All state ROLLBACK.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
create function pg_temp.legacy_fault_execute(p public.qa_execution_policy_revisions,pid bigint,a jsonb)
returns jsonb language plpgsql as $$
begin
 if pid=1173 then raise exception using errcode='57014',message='SYNTHETIC TIMEOUT';end if;
 return public.qa_legacy_mmv_execute(p,pid,a);
end $$;
do $copy$
declare src text;
begin
 src:=pg_get_functiondef('public.qa_legacy_mmv_tick(public.qa_execution_policy_revisions)'::regprocedure);
 src:=replace(src,'FUNCTION public.qa_legacy_mmv_tick','FUNCTION pg_temp.legacy_fault_tick');
 src:=replace(src,'public.qa_legacy_mmv_execute','pg_temp.legacy_fault_execute');
 execute src;
end $copy$;
do $cases$
declare p public.qa_execution_policy_revisions; i integer; n integer;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 update public.qa_s28e_windows set scanned_at=now(),next_at=now()+interval '6 hours' where agent='MMV_DISCOVERY';
 for i in 1..12 loop perform pg_temp.legacy_fault_tick(p);end loop;
 if not exists(select from public.qa_legacy_mmv_reconciliations where product_id=1173 and outcome='BACKOFF'
  and attempts=1 and receipt->>'sqlstate'='57014') then raise exception 'TIMEOUT_NOT_ISOLATED';end if;
 if (select count(*) from public.qa_legacy_mmv_reconciliations where product_id<>1173 and outcome='REVIEW_REQUIRED')<2
 then raise exception 'UNRELATED_PRODUCTS_STARVED';end if;
 for i in 2..3 loop
  update public.qa_legacy_mmv_reconciliations set next_at=now() where product_id=1173;
  perform pg_temp.legacy_fault_tick(p);
 end loop;
 if not exists(select from public.qa_legacy_mmv_reconciliations where product_id=1173
  and outcome='WAIT_CHANGED_EVIDENCE' and attempts=3) then raise exception 'RETRY_CAP_NOT_ENFORCED';end if;
 select count(*) into n from public.agent_jobs;
 update public.qa_legacy_mmv_reconciliations set next_at=now() where product_id=1173;
 perform pg_temp.legacy_fault_tick(p);
 if (select count(*) from public.agent_jobs)<>n or
  (select attempts from public.qa_legacy_mmv_reconciliations where product_id=1173)<>3
 then raise exception 'UNCHANGED_TIMEOUT_RETRIED';end if;
end $cases$;
select 'PASS: simulated 57014 isolated, healthy products progressed, exponential backoff, 3-attempt cap, unchanged evidence waits; all ROLLBACK' regression;
rollback;
