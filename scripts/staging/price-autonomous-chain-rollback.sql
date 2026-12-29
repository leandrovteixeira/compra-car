-- QA only. Restore behavior; retain audit/financial/job/state history.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$ declare n text;ddl text;begin
 if not exists(select from public.qa_execution_policy_revisions where version=696 and day_usd=.1 and month_usd=10)
 then raise exception 'QA_REQUIRED';end if;
 if exists(select from public.agent_jobs where input->>'provider'='flight-paid' and status='RUNNING')
 then raise exception 'WAIT_RUNNING_JOB_SETTLEMENT';end if;
 foreach n in array array['qa_s28i_candidate','qa_s28i_preflight','qa_s28i_proposal','qa_s28b_stage_proposal','qa_s28_paid_plan','qa_s28i_finance'] loop
  select pg_get_functiondef(oid) into strict ddl from pg_proc where pronamespace='public'::regnamespace
   and proname='qa_price_prev_'||n;
  execute replace(ddl,'FUNCTION public.qa_price_prev_'||n||'(','FUNCTION public.'||n||'(');
 end loop;
end $$;
commit;
