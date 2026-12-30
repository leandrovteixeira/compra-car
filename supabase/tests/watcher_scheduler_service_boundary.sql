-- No HTTP or durable dispatch. Exercise the actual service boundary, then roll back.
begin;
set local statement_timeout='20s';
set local role service_role;
select public.qa_watcher_schedule_tick()->>'status' as scheduler_role_receipt;
reset role;
do $test$
begin
 if has_function_privilege('anon','public.qa_watcher_schedule_tick()','execute')
 or has_function_privilege('authenticated','public.qa_watcher_schedule_tick()','execute')
 or has_function_privilege('service_role','public.qa_s28e_tick(public.qa_execution_policy_revisions)','execute')
 then raise exception 'SCHEDULER_BOUNDARY_EXPOSED';end if;
 if not (select prosecdef from pg_proc where oid='public.qa_watcher_schedule_tick()'::regprocedure)
 then raise exception 'SCHEDULER_INTERNAL_CLOCK_NOT_OWNED';end if;
 if (select md5(to_jsonb(p)::text) from public.qa_execution_policy_revisions p order by version desc limit 1)
 <> 'c704e2d3a7b96dcb102e15304db660e8' then raise exception 'POLICY_701_CHANGED';end if;
end $test$;
rollback;
