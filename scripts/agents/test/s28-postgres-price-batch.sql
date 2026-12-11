-- Run with rollback and an existing Admin fixture. Gate calls record decisions only.
do $test$
declare
  entries jsonb:=current_setting('bootsy.test_price_entries')::jsonb;
  actor uuid; previous bigint; opened bigint; approval uuid:=gen_random_uuid();
  job public.agent_jobs; next_job public.agent_jobs; current public.qa_execution_policy_revisions;
  ticket jsonb; row_first jsonb:=entries->0; row_second jsonb:=entries->1;
begin
  select id into strict actor from public.profiles where status='active' and lower(role::text) in ('admin','master')
    order by id limit 1;
  select version into strict previous from public.qa_execution_policy_revisions order by version desc limit 1;
  opened:=public.qa_s28_authorize_price_batch(previous,actor,approval,entries,'Fixture de lote Price com rollback');
  select * into strict job from public.claim_next_agent_job();
  if job.input#>>'{frozenPrice,productId}' is distinct from row_first#>>'{target,productId}'
    or exists(select from public.claim_next_agent_job())
  then raise exception 'TEST_PRICE_EXCLUSIVE_CLAIM'; end if;
  if public.qa_s28_gate_openai_send('WATCHER_AI',job.id,'BR:KIA',row_first->>'countHash',true)<>'AUTHORIZATION_REQUIRED'
    or public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',repeat('a',64),true)<>'AUTHORIZATION_REQUIRED'
    or public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',row_first->>'hash',false)<>'AUTHORIZATION_REQUIRED'
  then raise exception 'TEST_PRICE_GATE_SCOPE'; end if;
  if public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',row_first->>'countHash',true)<>'ALLOWED'
    or public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',row_first->>'countHash',true)<>'ALREADY_ATTEMPTED'
  then raise exception 'TEST_PRICE_COUNT_ONCE'; end if;
  ticket:=public.qa_s28_admit_compact_request(job.id,job.claimed_at,opened,row_first->>'hash','gpt-5.6-luna',120,1100,.002760);
  if (ticket->>'reservedUsd')::numeric is distinct from .002760
    or public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',row_first->>'hash',false)<>'ALLOWED'
    or public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',job.id,'BR:KIA',row_first->>'hash',false)<>'ALREADY_ATTEMPTED'
  then raise exception 'TEST_PRICE_GENERATION_ONCE'; end if;
  perform public.qa_agent_spend_close_job((ticket->>'id')::uuid);
  update public.agent_jobs set status='COMPLETED',completed_at=now() where id=job.id;
  select * into strict next_job from public.claim_next_agent_job();
  if next_job.id=job.id or next_job.input#>>'{frozenPrice,productId}' is distinct from row_second#>>'{target,productId}'
    or exists(select from public.claim_next_agent_job())
  then raise exception 'TEST_PRICE_SERIAL_NEXT'; end if;
  if public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',next_job.id,'BR:KIA',row_second->>'countHash',true)<>'ALLOWED'
  then raise exception 'TEST_PRICE_SECOND_COUNT'; end if;
  ticket:=public.qa_s28_admit_compact_request(next_job.id,next_job.claimed_at,opened,row_second->>'hash','gpt-5.6-luna',120,1100,.002760);
  if (ticket->>'reservedUsd')::numeric is distinct from .002760 or
    public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',next_job.id,'BR:KIA',row_second->>'hash',false)<>'ALLOWED'
  then raise exception 'TEST_PRICE_SECOND_RESERVATION'; end if;
  perform public.qa_agent_spend_close_job((ticket->>'id')::uuid);
  update public.agent_jobs set status='FAILED',completed_at=now() where id=next_job.id;
  if exists(select from public.claim_next_agent_job()) then raise exception 'TEST_PRICE_REPLAY'; end if;
  select * into strict current from public.qa_execution_policy_revisions order by version desc limit 1;
  if current.mode<>'DISABLED' or not current.paused or current.profiles#>>'{priceBatch,reason}' is distinct from 'SEND_OUTCOME_UNCERTAIN'
    or exists(select from public.qa_budget_policy where singleton and enabled)
    or (select count(*) from public.agent_spend_reservations where job_id in (job.id,next_job.id) and status='UNKNOWN')<>2
  then raise exception 'TEST_PRICE_AUTOMATIC_CLOSURE'; end if;
end $test$;
