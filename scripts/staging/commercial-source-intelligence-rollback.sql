-- QA only. Restore previous planning while retaining every artifact and receipt.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$ declare n text;ddl text;begin
 if not exists(select from public.qa_execution_policy_revisions where version=696 and day_usd=.1 and month_usd=10)
 then raise exception 'QA_REQUIRED';end if;
 if exists(select from public.agent_jobs where input->>'provider'='commercial-source' and status='RUNNING')
 then raise exception 'WAIT_COMMERCIAL_RUN_COMPLETION';end if;
 update public.agent_jobs set status='CANCELLED',completed_at=now(),updated_at=now(),error='{"code":"COMMERCIAL_ROLLBACK"}'
 where input->>'provider'='commercial-source' and status='QUEUED';
 foreach n in array array['qa_s28_job_start_allowed','qa_s28_paid_plan','qa_s28h_panel','qa_s28k_sources','qa_price_chain_candidate','qa_s28e_open','qa_s28_flight_poll'] loop
  select pg_get_functiondef(oid) into strict ddl from pg_proc where pronamespace='public'::regnamespace
   and proname='qa_commercial_previous_'||n;
  execute replace(ddl,'FUNCTION public.qa_commercial_previous_'||n||'(','FUNCTION public.'||n||'(');
 end loop;
end $$;
commit;
