-- Disposable fixture only. The real 28A consumers run inside a rolled-back transaction.
begin;
insert into profiles values
 ('00000000-0000-0000-0000-000000000011','active','admin'),
 ('00000000-0000-0000-0000-000000000012','active','public'),
 ('00000000-0000-0000-0000-000000000013','inactive','master');
insert into agent_spend_budgets(budget_key,cap_usd)
 values ('qa:BR:EDITFIX:PRICE_INTELLIGENCE',2), ('qa:BR:OTHER:SPEC_INTELLIGENCE',2);

do $test$
declare
 actor uuid := '00000000-0000-0000-0000-000000000011';
 denied uuid;
 target uuid;
 other_job uuid;
 reservation uuid;
 original_rows jsonb;
 saved bigint;
 latest bigint;
 target_key text := 'qa:BR:EDITFIX:PRICE_INTELLIGENCE';
 other_key text := 'qa:BR:OTHER:SPEC_INTELLIGENCE';
 budget jsonb := '{"monthUsd":0.8,"dayUsd":0.7,"agentDayUsd":0.5,"globalSlots":1}';
 result jsonb;
 bad jsonb;
begin
  if has_function_privilege('authenticated','public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb)','EXECUTE')
    or has_function_privilege('anon','public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb)','EXECUTE')
    or not has_function_privilege('service_role','public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb)','EXECUTE')
    or has_table_privilege('service_role','public.qa_execution_policy_revisions','UPDATE')
    then raise exception 'unexpected policy ACL'; end if;

  insert into agent_jobs(job_type,status,market,brand) values
    ('PRICE_INTELLIGENCE','RUNNING','BR','EditFix') returning id into target;
  insert into agent_jobs(job_type,status,market,brand) values
    ('SPEC_INTELLIGENCE','RUNNING','BR','Other') returning id into other_job;
  insert into agent_spend_reservations(job_id,budget_key,model,amount_usd,status)
    values(other_job,other_key,'SPEC_INTELLIGENCE',.03,'PENDING') returning id into reservation;
  insert into agent_spend_reservations(budget_key,model,amount_usd,status)
    values(other_key,'SPEC_INTELLIGENCE',.02,'UNKNOWN');
  select jsonb_agg(to_jsonb(r) order by r.id) into original_rows from agent_spend_reservations r;

  foreach denied in array array['00000000-0000-0000-0000-000000000012'::uuid,'00000000-0000-0000-0000-000000000013'::uuid] loop
    begin
      perform qa_s28_edit_flight_policy(1,denied,'Permission test',budget);
      raise exception 'non-administrative revision accepted';
    exception when raise_exception then
      if sqlerrm <> 'COST_POLICY_ACTOR_DENIED' then raise; end if;
    end;
  end loop;

  foreach bad in array array[
    budget || '{"monthUsd":101}', budget || '{"dayUsd":4}', budget || '{"agentDayUsd":1.5}',
    budget || '{"globalSlots":4}', budget || '{"monthUsd":0.4}', budget || '{"dayUsd":0.6,"agentDayUsd":0.61}',
    budget || '{"globalSlots":1.5}', budget || '{"dayUsd":0.0000001}', budget || '{"enabled":true}'
  ] loop
    begin
      perform qa_s28_edit_flight_policy(1,actor,'Invalid input fixture',bad);
      raise exception 'invalid configuration accepted';
    exception when raise_exception then
      if sqlerrm <> 'COST_POLICY_EDIT_INVALID' then raise; end if;
    end;
  end loop;

  saved := qa_s28_edit_flight_policy(1,actor,'Reviewed financial limits',budget);
  if not exists(select 1 from qa_execution_policy_revisions where version=saved and mode='DISABLED'
      and paused and month_usd=.8 and day_usd=.7 and agent_day_usd=.5 and global_slots=1
      and brand_slots=1 and actor_id=actor and reason='Reviewed financial limits')
    or (select month_usd from qa_execution_policy_revisions where version=1)<>100
    or (select jsonb_agg(to_jsonb(r) order by r.id) from agent_spend_reservations r) is distinct from original_rows
    or exists(select 1 from qa_budget_admission_events)
    then raise exception 'revision or ledger integrity violated'; end if;
  if qa_s28_gate_openai_send('PRICE_INTELLIGENCE',target,'fixture',null) <> 'OFF'
    then raise exception 'financial changes opened gate'; end if;
  begin
    perform qa_s28_edit_flight_policy(1,actor,'Stale form fixture',budget);
    raise exception 'stale edit accepted';
  exception when raise_exception then
    if sqlerrm <> 'COST_POLICY_STALE' then raise; end if;
  end;
  foreach bad in array array['{"mode":"SUPERVISED","paused":false}'::jsonb,'{"mode":"AUTONOMOUS","paused":false}'::jsonb] loop
    begin
      perform qa_s28_edit_flight_policy(saved,actor,'Activation must remain blocked',bad);
      raise exception 'paid activation accepted';
    exception when raise_exception then
      if sqlerrm <> 'COST_POLICY_MODE_DENIED' then raise; end if;
    end;
  end loop;

  latest := qa_s28_edit_flight_policy(saved,actor,'Only simulate without pause','{"mode":"SHADOW","paused":false}');
  if qa_s28_gate_openai_send('PRICE_INTELLIGENCE',target,'fixture',null) <> 'SHADOW'
    then raise exception 'unpaused shadow must not authorize provider'; end if;
  latest := qa_s28_edit_flight_policy(latest,actor,'Pause simulation independently','{"mode":"SHADOW","paused":true}');
  if qa_s28_gate_openai_send('PRICE_INTELLIGENCE',target,'fixture',null) <> 'OFF'
    or (select enabled from qa_budget_policy where singleton)
    then raise exception 'pause failed or admission latch changed'; end if;

  -- Use the already homologated admission path with a synthetic activation, never through the edit RPC.
  insert into qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
    select 'SUPERVISED',false,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,'Synthetic runtime fixture'
      from qa_execution_policy_revisions where version=latest;
  update qa_budget_policy set enabled=true,pilot_brand='EditFix' where singleton;
  result := qa_s28_admit_job(target,target_key,'PRICE_INTELLIGENCE',.03);
  if result->>'blocked' is distinct from 'COST_CONCURRENCY_LIMIT'
    then raise exception 'saved global slots unused: %',result; end if;
  update agent_spend_reservations set status='COMPLETED',actual_cost_usd=.03 where id=reservation;

  insert into agent_spend_reservations(budget_key,model,amount_usd,status,actual_cost_usd)
    values(target_key,'PRICE_INTELLIGENCE',.49,'COMPLETED',.49);
  result := qa_s28_admit_job(target,target_key,'PRICE_INTELLIGENCE',.03);
  if result->>'blocked' is distinct from 'COST_BUDGET_EXHAUSTED'
    then raise exception 'saved agent limit unused: %',result; end if;
  delete from agent_spend_reservations where budget_key=target_key;
  insert into agent_spend_reservations(budget_key,model,amount_usd,status,actual_cost_usd)
    values(other_key,'SPEC_INTELLIGENCE',.64,'COMPLETED',.64);
  result := qa_s28_admit_job(target,target_key,'PRICE_INTELLIGENCE',.03);
  if result->>'blocked' is distinct from 'COST_BUDGET_EXHAUSTED'
    then raise exception 'saved daily limit unused: %',result; end if;
  delete from agent_spend_reservations where amount_usd=.64;
  if date_trunc('month',now(),'UTC') < date_trunc('day',now(),'UTC') then
    insert into agent_spend_reservations(budget_key,model,amount_usd,status,actual_cost_usd,created_at)
      values(other_key,'SPEC_INTELLIGENCE',.79,'COMPLETED',.79,date_trunc('day',now(),'UTC')-interval '1 second');
    result := qa_s28_admit_job(target,target_key,'PRICE_INTELLIGENCE',.03);
    if result->>'blocked' is distinct from 'COST_BUDGET_EXHAUSTED'
      then raise exception 'saved monthly limit unused: %',result; end if;
    delete from agent_spend_reservations where amount_usd=.79;
  end if;
  result := qa_s28_admit_job(target,target_key,'PRICE_INTELLIGENCE',.03);
  if result->>'id' is null then raise exception 'positive admission control failed: %',result; end if;
end $test$;
rollback;
select 'policy edit, audited revision, grants, ledger, gate and all four admission parameters passed';
