-- Real QA downstream evidence. Read-only; never approves findings or dispatches.
begin read only;
do $test$
declare p public.qa_execution_policy_revisions; n int;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.mode<>'DISABLED' or not p.paused or p.profiles#>>'{fipePilot,status}'<>'CLOSED'
    or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5
    or p.global_slots<>1 or p.brand_slots<>1
    or exists(select from public.qa_budget_policy where enabled)
    or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED'))
  then raise exception 'POSTFLIGHT_POLICY_OR_CONCURRENCY';end if;
  select count(*) into n from public.agent_jobs j join public.agent_runs r on r.id=j.run_id
    join public.agent_findings f on f.run_id=r.id
  where j.id in ('c56a03f2-fa80-4d12-8099-10c0d3cb4c53','32357e6f-d49c-414f-a315-da126a5b9d5b')
    and j.status='COMPLETED' and r.status='COMPLETED'
    and j.input#>>'{s28Planner,attempts}'='2'
    and jsonb_array_length(j.input#>'{s28Planner,priorFailures}')=1
    and j.input#>>'{executionDiagnostic,sendState}'='NOT_STARTED'
    and j.input#>>'{executionDiagnostic,resultState}'='PERSISTED'
    and j.input#>>'{priceRecoveryBundle,run,id}'=r.id::text
    and r.summary->>'llmCalls'='0' and r.summary->>'estimatedCostUsd'='0'
    and f.finding_type='NEW_PRICE' and f.requires_review
    and ((f.subject_key='1240' and f.proposal->>'amount'='278990.00')
      or (f.subject_key='1241' and f.proposal->>'amount'='233990.00'));
  if n<>2 or (select count(*) from public.agent_jobs where input->>'provider'='source-first')<>2
    or exists(select from public.agent_spend_reservations r join public.agent_jobs j on j.id=r.job_id
      where j.input->>'provider'='source-first')
    or exists(select from public.qa_openai_send_decisions d join public.agent_jobs j on j.id=d.job_id
      where j.input->>'provider'='source-first' and d.result='ALLOWED')
  then raise exception 'POSTFLIGHT_PRICE_RESULT_OR_PROVIDER_ATTEMPT';end if;
  if (select count(*) from public.agent_spend_reservations where status='UNKNOWN'
    and actual_cost_usd is null and job_id in ('51b05c0b-4fa3-47d5-9940-563def84dc56',
      'd9e1a43a-5454-4f8f-8038-708e4ad192e8','11006ef3-f421-49e8-ae24-192c52616110'))<>3
  then raise exception 'POSTFLIGHT_KIA_RESERVES_CHANGED';end if;
end $test$;
select 'TWO_REAL_PRICE_COMPLETIONS_FINDINGS_BUNDLES_ZERO_PROVIDER_AUTOPAUSED' as result;
rollback;
