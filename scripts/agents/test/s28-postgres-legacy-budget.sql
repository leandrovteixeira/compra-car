-- Run after loading the candidate migration inside a transaction that will roll back.
do $test$
declare
  fixture_key constant text := 'qa:BR:S28 WINDOW FIXTURE:PRICE_INTELLIGENCE';
  fixture_job uuid;
  receipt jsonb;
  cutoff timestamptz;
begin
  select cutoff_at into strict cutoff from public.qa_financial_baseline where singleton;
  insert into public.agent_spend_budgets(budget_key,cap_usd,reserved_usd)
    values(fixture_key,.4,.4);
  insert into public.agent_spend_reservations(budget_key,model,status,amount_usd,created_at)
    values(fixture_key,'PRICE_INTELLIGENCE','UNKNOWN',.4,cutoff-interval '1 second');
  insert into public.agent_jobs(job_type,status,market,brand,input)
    values('PRICE_INTELLIGENCE','RUNNING','BR','S28 WINDOW FIXTURE','{}') returning id into fixture_job;
  receipt:=public.qa_agent_spend_admit_job(fixture_job,fixture_key,'PRICE_INTELLIGENCE',.3);
  if (receipt->>'reservedUsd')::numeric<>.3 or public.qa_s28_key_available(fixture_key)<>.1
     or (select reserved_usd from public.agent_spend_budgets where budget_key=fixture_key)<>.7
  then raise exception 'TEST_OPERATIONAL_WINDOW'; end if;
  begin
    perform public.qa_agent_spend_admit_job(fixture_job,fixture_key,'PRICE_INTELLIGENCE',.3);
    raise exception 'TEST_DUPLICATE_ACCEPTED';
  exception when raise_exception then
    if sqlerrm<>'COST_JOB_ALREADY_ADMITTED' then raise; end if;
  end;
  begin
    perform public.agent_spend_reserve(fixture_key,'PRICE_INTELLIGENCE',.01);
    raise exception 'TEST_LEGACY_ADMISSION_ACCEPTED';
  exception when raise_exception then
    if sqlerrm<>'COST_SHARED_ADMISSION_REQUIRED' then raise; end if;
  end;
  perform public.qa_agent_spend_close_job((receipt->>'id')::uuid);
  perform public.agent_spend_reconcile((receipt->>'id')::uuid,.07,'PROVIDER_USAGE');
  if public.qa_s28_key_available(fixture_key)<>.33
    or (select reserved_usd from public.agent_spend_budgets where budget_key=fixture_key)<>.47
    or (select count(*) from public.agent_spend_reservations where budget_key=fixture_key and status='UNKNOWN')<>1
  then raise exception 'TEST_RECONCILIATION'; end if;
end
$test$;
