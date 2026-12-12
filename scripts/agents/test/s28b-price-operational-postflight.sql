-- QA read-only assertions over the actual corrected SX attempt. No provider call.
begin read only;
do $test$
declare j public.agent_jobs; p public.qa_execution_policy_revisions;
begin
  select * into strict j from public.agent_jobs
    where id='11006ef3-f421-49e8-ae24-192c52616110';
  if j.status<>'COMPLETED' or j.run_id<>'b66c8b43-42a7-4bce-85e7-7b720151d670'
    or j.error is not null or not(j.input ? 'priceRecoveryBundle')
    or j.input->'executionDiagnostic'->>'httpStatus'<>'200'
    or j.input->'executionDiagnostic'->>'sendState'<>'RESPONSE_RECEIVED'
    or j.input->'executionDiagnostic'->>'resultState'<>'PERSISTED'
    or j.input->'executionDiagnostic'->>'requestHash'<>'11c78e0d84a57fc2780322fc6d734d81b45d9ca0c10a3527c03494d9f44a434e'
    or (j.input->'frozenPrice'->>'wire')::jsonb ? 'prompt_cache_retention'
  then raise exception 'SX_RECEIPT_NOT_PERSISTED'; end if;
  if (select count(*) from public.qa_openai_send_decisions where job_id=j.id and result='ALLOWED')<>1
    or (select count(*) from public.qa_openai_send_decisions where job_id=j.id and result='COUNT_ALLOWED')<>1
  then raise exception 'SX_SEND_COUNT_MISMATCH'; end if;
  if not exists(select from public.agent_findings where run_id=j.run_id
    and finding_type='NEW_PRICE' and requires_review and proposal->>'amount'='219990.00')
  then raise exception 'SX_PRICE_FINDING_MISSING'; end if;
  if (select count(*) from public.agent_spend_reservations where job_id in (
    j.id,'51b05c0b-4fa3-47d5-9940-563def84dc56','d9e1a43a-5454-4f8f-8038-708e4ad192e8')
    and status='UNKNOWN' and actual_cost_usd is null)<>3
  then raise exception 'UNKNOWN_RESERVES_CHANGED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.mode<>'DISABLED' or not p.paused or p.profiles->'priceBatch'->>'status'<>'CLOSED'
    or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>0.5
    or p.global_slots<>1 or p.brand_slots<>1
    or exists(select from public.qa_budget_policy where enabled)
    or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED'))
  then raise exception 'QA_NOT_PAUSED'; end if;
end $test$;
select 'SX_PERSISTED_SINGLE_SEND_UNKNOWN_PRESERVED_GATE_OFF' as result;
rollback;
