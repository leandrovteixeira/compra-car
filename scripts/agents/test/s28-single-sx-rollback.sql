-- QA ONLY. Synthetic request bodies. No SDK/provider invocation. Always ROLLBACK.
begin;
set local lock_timeout='2s';
set local statement_timeout='10s';
do $test$
declare
  entries jsonb:='[]'; target jsonb; receipt jsonb; wire text;
  actor uuid; version_before bigint; opened bigint; approval uuid:=gen_random_uuid();
  job public.agent_jobs; policy public.qa_execution_policy_revisions; ticket jsonb;
begin
  select id into strict actor from public.profiles where status='active'
    and lower(role::text) in ('admin','master') order by id limit 1;
  select version into strict version_before from public.qa_execution_policy_revisions order by version desc limit 1;
  for target in select value from jsonb_array_elements('[
    {"productId":"1234","mmvId":"14964f81-910d-4aa6-95af-1e6db5d059f7","modelYear":2027,"model":"Niro","version":"EX"},
    {"productId":"1233","mmvId":"9670764e-ea37-46e0-a24d-9d20da73d9f9","modelYear":2027,"model":"Niro","version":"SX PRESTIGE"}
  ]'::jsonb) loop
    receipt:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','KIA',target,null);
    wire:=jsonb_build_object('fixture',approval,'product',target->>'productId')::text;
    entries:=entries||jsonb_build_array(jsonb_build_object('target',target,'wire',wire,
      'hash',encode(sha256(convert_to(wire,'UTF8')),'hex'),
      'countHash',encode(sha256(convert_to('fixture-count-'||wire,'UTF8')),'hex'),
      'evidenceVersion',receipt->>'evidenceVersion'));
  end loop;
  begin
    perform public.qa_s28_authorize_price_batch(version_before,actor,approval,jsonb_build_array(entries->0),'Reject singleton EX test');
    raise exception 'TEST_SINGLE_EX_NOT_REJECTED';
  exception when others then
    if SQLERRM <> 'PRICE_BATCH_STALE_SCOPE' then raise; end if;
  end;
  entries:=jsonb_build_array(entries->1);
  opened:=public.qa_s28_authorize_price_batch(version_before,actor,approval,entries,'Synthetic Price recovery rollback test');
  select * into strict job from public.claim_next_agent_job();
  if job.input->>'priceBatchApproval'<>approval::text or exists(select from public.claim_next_agent_job())
  then raise exception 'TEST_EXCLUSIVE_CLAIM'; end if;
  if public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',entries->0->>'countHash',true)<>'ALLOWED'
  then raise exception 'TEST_COUNT'; end if;
  ticket:=public.qa_s28_admit_compact_request(job.id,job.claimed_at,opened,entries->0->>'hash','gpt-5.6-luna',401,1100,.003041);
  if ticket->>'id' is null then raise exception 'TEST_ADMISSION'; end if;
  if public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',entries->0->>'hash',false)<>'ALLOWED'
    or public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',entries->0->>'hash',false)<>'ALREADY_ATTEMPTED'
  then raise exception 'TEST_SEND_ONCE'; end if;
  perform public.qa_agent_spend_close_job((ticket->>'id')::uuid);
  perform public.fail_agent_job(job.id,'{"code":"PRICE_TIMEOUT"}'::jsonb);
  if exists(select from public.claim_next_agent_job()) then raise exception 'TEST_CLOSED_NO_NEXT'; end if;
  select * into strict policy from public.qa_execution_policy_revisions order by version desc limit 1;
  if policy.mode<>'DISABLED' or not policy.paused
    or policy.profiles#>>'{priceBatch,reason}'<>'SEND_OUTCOME_UNCERTAIN'
    or exists(select from public.qa_budget_policy where singleton and enabled)
    or not exists(select from public.agent_spend_reservations where id=(ticket->>'id')::uuid
      and status='UNKNOWN' and amount_usd=.003041 and actual_cost_usd is null)
    or (select count(*) from public.agent_jobs where input->>'priceBatchApproval'=approval::text)<>1
  then raise exception 'TEST_UNKNOWN_CLOSE_PAUSE'; end if;
  if public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',entries->0->>'hash',false)<>'OFF'
  then raise exception 'TEST_PAUSED_GATE'; end if;
end $test$;
rollback;
