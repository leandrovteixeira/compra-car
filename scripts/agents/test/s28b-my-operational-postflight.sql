-- Read-only checks against the five real MY jobs. No provider call or catalog mutation.
begin read only;
do $test$
declare p public.qa_execution_policy_revisions; completed int; new_years int; uncertain int;
begin
  select count(*) into completed from public.agent_jobs j
  where j.input#>>'{s28Planner,batchApproval}'='45eabcfb-9bb5-4fa7-988a-f13506b01305'
    and j.job_type='PRODUCT_YEAR' and j.status='COMPLETED' and j.error is null
    and j.input->'executionDiagnostic'->>'sendState'='NOT_STARTED'
    and j.input->'executionDiagnostic'->>'resultState'='PERSISTED'
    and j.input ? 'agentRecoveryBundle'
    and j.input#>>'{s28Planner,attempts}'='2'
    and jsonb_array_length(j.input#>'{s28Planner,priorFailures}')=1
    and j.input#>>'{s28Planner,downstream,0,reason}'='CANONICAL_MY_REVIEW_REQUIRED';
  select count(*) filter(where f.finding_type='NEW_PRODUCT_YEAR' and f.subject->>'modelYear'='2027'),
    count(*) filter(where f.finding_type='PRODUCT_YEAR_UNCERTAIN' and f.proposal is null)
    into new_years,uncertain
  from public.agent_findings f join public.agent_jobs j on j.run_id=f.run_id
  where j.input#>>'{s28Planner,batchApproval}'='45eabcfb-9bb5-4fa7-988a-f13506b01305'
    and f.requires_review;
  if completed<>5 or new_years<>2 or uncertain<>3 then raise exception 'MY_RESULTS_NOT_PERSISTED'; end if;
  if exists(select from public.agent_spend_reservations r join public.agent_jobs j on j.id=r.job_id
      where j.input#>>'{s28Planner,batchApproval}'='45eabcfb-9bb5-4fa7-988a-f13506b01305')
    or exists(select from public.qa_openai_send_decisions d join public.agent_jobs j on j.id=d.job_id
      where j.input#>>'{s28Planner,batchApproval}'='45eabcfb-9bb5-4fa7-988a-f13506b01305')
  then raise exception 'MY_UNEXPECTED_PROVIDER_ADMISSION'; end if;
  if (select count(*) from public.agent_spend_reservations where job_id in (
    '11006ef3-f421-49e8-ae24-192c52616110','d9e1a43a-5454-4f8f-8038-708e4ad192e8',
    '51b05c0b-4fa3-47d5-9940-563def84dc56') and status='UNKNOWN' and actual_cost_usd is null)<>3
    or not exists(select from public.agent_findings where id='38d9fe12-b9bb-45ef-a897-970ec83cb349')
  then raise exception 'PRICE_AUDIT_CHANGED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.mode<>'DISABLED' or not p.paused or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>0.5
    or p.global_slots<>1 or p.brand_slots<>1 or p.profiles#>>'{fipePilot,status}'<>'CLOSED'
    or p.profiles#>>'{brandPlanner,limitsByStage,PRODUCT_YEAR,maxAttempts}'<>'1'
    or p.profiles->'agentControls' is distinct from (select profiles->'agentControls' from public.qa_execution_policy_revisions where version=48)
    or exists(select from public.qa_budget_policy where enabled)
    or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED'))
  then raise exception 'MY_FINAL_PAUSE_OR_LIMITS_CHANGED'; end if;
end $test$;
select 'FIVE_MY_COMPLETED_TWO_YEAR_PROPOSALS_THREE_UNCERTAIN_PRICE_PRESERVED_PAUSED' as result;
rollback;
