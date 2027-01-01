-- Run only on the disposable 28A/28B fixture.
begin;
do $test$
declare
  admin uuid := '10000000-0000-4000-8000-000000000001';
  visitor uuid := '10000000-0000-4000-8000-000000000002';
  mmv uuid := 'aed6c54b-8a76-43cf-8bdd-56920ccda847';
  approval uuid := '10000000-0000-4000-8000-000000000003';
  key text; before_revision bigint; v bigint:=1; job uuid; claimed uuid;
  receipt jsonb; proposal jsonb; result jsonb; saved_approval bigint;
  settings jsonb := '{
    "maxBatchSize":1,"agePromotionMs":86400000,"enabledStages":["FIPE_DISCOVERY"],
    "priorityByStage":{"WATCHER":"P3","BRAND_CONNECTOR":"P2","MMV_DISCOVERY":"P2","FIPE_DISCOVERY":"P1","PRODUCT_YEAR":"P1","PRICE_INTELLIGENCE":"P1","SPEC_INTELLIGENCE":"P3"},
    "limitsByStage":{"FIPE_DISCOVERY":{"maxAttempts":1,"retryDelayMs":60000,"maximumExposureUsd":0,"maxInputTokens":0,"maxOutputTokens":0}}
  }';
begin
  insert into profiles values(visitor,'active','public');
  if has_function_privilege('authenticated','public.qa_s28_edit_agent_control(bigint,uuid,text,text,boolean)','EXECUTE')
    or has_function_privilege('authenticated','public.qa_s28_authorize_fipe_pilot(bigint,uuid,uuid,uuid,text,text)','EXECUTE')
    then raise exception 'agent controls exposed'; end if;
  begin
    perform qa_s28_edit_agent_control(v,visitor,'Unauthorized role test','WATCHER',false);
    raise exception 'unauthorized';
  exception when raise_exception then
    if sqlerrm<>'COST_POLICY_ACTOR_DENIED' then raise; end if;
  end;

  insert into agent_jobs(job_type,status,market,brand) values('FIPE_DISCOVERY','QUEUED','BR','Ford');
  insert into agent_jobs(job_type,status,market,brand) values('FIPE_DISCOVERY','RUNNING','BR','Ford') returning id into job;
  foreach key in array array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER',
    'FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
    before_revision:=v;
    v:=qa_s28_edit_agent_control(v,admin,'Disable agent in fixture',key,false);
    if v<=before_revision or qa_s28_read_agent_control(key) then raise exception 'control not enforced: %',key; end if;
    if qa_s28_edit_agent_control(v,admin,'Repeat disable operation',key,false)<>v
      then raise exception 'no-op added a revision'; end if;
    begin
      perform qa_s28_edit_agent_control(before_revision,admin,'Stale revision fixture',key,true);
      raise exception 'stale write accepted';
    exception when raise_exception then
      if sqlerrm<>'COST_POLICY_STALE' then raise; end if;
    end;
    if key='WATCHER' and (exists(select from watcher_claim_schedule_job()) or exists(select from watcher_ai_claim_revision()))
      then raise exception 'Watcher claimed with switch off'; end if;
    begin
      insert into agent_jobs(job_type,status,market,brand) values(key,'QUEUED','BR','Ford');
      raise exception 'agent inserted while disabled';
    exception when raise_exception then
      if sqlerrm<>'AGENT_ADMISSION_DISABLED' then raise; end if;
    end;
    if key='FIPE_DISCOVERY' then
      if exists(select from claim_next_agent_job()) then raise exception 'disabled queued job claimed'; end if;
      update agent_jobs set status='COMPLETED',completed_at=now() where id=job and status='RUNNING';
      if not found then raise exception 'in-flight deterministic job was interrupted'; end if;
      update agent_jobs set status='CANCELLED',completed_at=now() where status='QUEUED';
    end if;
    v:=qa_s28_edit_agent_control(v,admin,'Restore agent in fixture',key,true);
    if not qa_s28_read_agent_control(key) then raise exception 'control not restored: %',key; end if;
  end loop;
  begin
    insert into agent_runs(id,run_mode) values(gen_random_uuid(),'generation-pilot-qa');
    raise exception 'legacy paid NG started';
  exception when raise_exception then
    if sqlerrm<>'GENERATION_PAID_ADMISSION_NOT_AVAILABLE' then raise; end if;
  end;
  begin
    insert into qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,
      global_slots,brand_slots,profiles,reason)
    select 'SUPERVISED',false,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,
      jsonb_set(profiles,'{agentControls,PRICE_INTELLIGENCE}','false'), 'Synthetic paid guard fixture'
    from qa_execution_policy_revisions where version=v;
    if qa_s28_gate_openai_send('PRICE_INTELLIGENCE',null,'fixture',null)
      is distinct from 'AGENT_DISABLED' then raise exception 'disabled paid agent reached the authorization path'; end if;
    raise sqlstate 'ZX001';
  exception when sqlstate 'ZX001' then null;
  end;

  insert into catalog_mmvs(id,brand,market,model,official_version_label)
    values(mmv,'Ford','BR','Ranger','XL 2.0 CD Diesel 4x4 AT');
  v:=qa_s28b_record_planner_policy(v,settings,admin,'FIPE-only fixture profile');
  v:=qa_s28_edit_flight_policy(v,admin,'Deterministic budget fixture','{"monthUsd":10,"dayUsd":1,"agentDayUsd":0.5,"globalSlots":1}');
  receipt:=qa_s28b_fipe_proposal(mmv);
  begin
    perform qa_s28_authorize_fipe_pilot(v,admin,approval,mmv,receipt->>'evidenceVersion','Global pause must hold');
    raise exception 'pilot approved while paused';
  exception when raise_exception then
    if sqlerrm<>'FIPE_PILOT_NOT_ISOLATED' then raise; end if;
  end;
  v:=qa_s28_edit_flight_policy(v,admin,'Global gate still OFF fixture','{"mode":"DISABLED","paused":false}');
  proposal:=jsonb_build_array(jsonb_build_object('agent','FIPE_DISCOVERY','market','BR','state','READY',
    'priority','P1','reason','Pilot fixture','idempotencyKey',repeat('a',64),
    'target',receipt->'target','brand',upper(receipt->>'brand'),'evidenceVersion',receipt->>'evidenceVersion',
    'dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
  saved_approval:=qa_s28_authorize_fipe_pilot(v,admin,approval,mmv,receipt->>'evidenceVersion','Only one deterministic FIPE');
  begin
    perform qa_s28b_materialize_fipe(saved_approval, proposal||proposal, admin,false);
    raise exception 'multiple jobs admitted';
  exception when raise_exception then
    if sqlerrm<>'PLANNER_BATCH_INVALID' then raise; end if;
  end;
  begin
    insert into agent_jobs(job_type,status,market,brand) values('PRICE_INTELLIGENCE','QUEUED','BR','Ford');
    raise exception 'a second agent started during the pilot';
  exception when raise_exception then
    if sqlerrm<>'AGENT_ADMISSION_DISABLED' then raise; end if;
  end;
  result:=qa_s28b_materialize_fipe(saved_approval,proposal,admin,false);
  if result#>>'{outcomes,0,outcome}' is distinct from 'MATERIALIZED' then raise exception 'pilot refused: %',result; end if;
  job:=(result#>>'{outcomes,0,jobId}')::uuid;
  result:=qa_s28b_materialize_fipe(saved_approval,proposal,admin,false);
  if result#>>'{outcomes,0,outcome}' is distinct from 'ALREADY_ACTIVE'
    then raise exception 'duplicate FIPE admitted'; end if;
  select id into claimed from claim_next_agent_job();
  if claimed is distinct from job or not qa_s28b_can_start_fipe(job)
    or (select input->>'allowMyFallback' from agent_jobs where id=job) is distinct from 'false'
    or qa_s28_gate_openai_send('FIPE_DISCOVERY',job,'fixture',null)<>'OFF'
  then raise exception 'deterministic claim or provider guard failed'; end if;
  update agent_jobs set status='COMPLETED',completed_at=now() where id=job;
  if (qa_s28b_materialize_fipe(saved_approval,proposal,admin,false)#>>'{outcomes,0,outcome}') is distinct from 'ALREADY_COMPLETED'
    or exists(select from agent_spend_reservations) or exists(select from qa_openai_send_decisions g where g.result='ALLOWED')
  then raise exception 'pilot ledger or completion invariant failed'; end if;
end $test$;
rollback;
select 'Eight switches, paused/queued/running behavior, permissions, stale and no-op edits, isolated FIPE claim, OFF and no reserves passed';
