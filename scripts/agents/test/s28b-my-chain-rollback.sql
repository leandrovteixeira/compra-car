-- QA ONLY. Existing canonical targets, synthetic failed jobs, no SDK. Always rollback.
begin;
set local lock_timeout='2s';
set local statement_timeout='20s';
do $test$
declare p public.qa_execution_policy_revisions; actor uuid; approval uuid:=gen_random_uuid();
  version bigint; receipt jsonb; entries jsonb:='[]'; settings jsonb; m record;
  j public.agent_jobs; n int:=0; reserves int; exposure numeric; wrong jsonb;
begin
  select count(*),sum(amount_usd) into reserves,exposure from public.agent_spend_reservations;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  select id into strict actor from public.profiles where status='active'
    and lower(role::text) in ('admin','master') order by id limit 1;
  settings:=p.profiles->'brandPlanner';
  settings:=jsonb_set(settings,'{enabledStages}','["FIPE_DISCOVERY","PRODUCT_YEAR"]');
  settings:=jsonb_set(settings,'{limitsByStage,PRODUCT_YEAR}',
    '{"maxAttempts":1,"retryDelayMs":60000,"maxInputTokens":0,"maxOutputTokens":0,"maximumExposureUsd":0}');
  version:=public.qa_s28b_record_planner_policy(p.version,settings,actor,'Rollback MY evidence chain test');
  for m in select * from public.catalog_mmvs where id in (
    '1c1ab753-6d5e-4268-b34b-2370fa760629','b2a5d794-0095-4248-bdab-5bc532ccb3ed',
    'da86f51f-f8c5-4e08-b38a-b1b6b9edaebf','375c1c56-dcdc-46ac-a10f-037fbfd21565',
    'b5fc6b2a-bf14-42cd-987e-8d5e90686682') order by id loop
    receipt:=public.qa_s28b_stage_proposal('PRODUCT_YEAR',m.brand,public.qa_s28b_fipe_proposal(m.id)->'target',null);
    entries:=entries||jsonb_build_array(jsonb_build_object('agent','PRODUCT_YEAR','mmvId',m.id,
      'evidenceVersion',receipt->>'evidenceVersion'));
  end loop;
  wrong:=jsonb_set(entries,'{0,evidenceVersion}',to_jsonb(repeat('0',32)));
  begin
    perform public.qa_s28_authorize_fipe_batch(version,actor,gen_random_uuid(),wrong,'Reject stale evidence test');
    raise exception 'TEST_STALE_ACCEPTED';
  exception when others then if SQLERRM<>'FIPE_BATCH_STALE_SCOPE' then raise; end if; end;
  version:=public.qa_s28_authorize_fipe_batch(version,actor,approval,entries,'Authorized zero-provider MY rollback test');
  select * into strict p from public.qa_execution_policy_revisions order by qa_execution_policy_revisions.version desc limit 1;
  p.profiles:=jsonb_set(p.profiles,'{agentControls,FIPE_DISCOVERY}','false');
  if not public.qa_s28_fipe_batch_ready(p) then raise exception 'TEST_UPSTREAM_SWITCH_COUPLED'; end if;
  p.profiles:=jsonb_set(p.profiles,'{agentControls,PRODUCT_YEAR}','false');
  if public.qa_s28_fipe_batch_ready(p) then raise exception 'TEST_MY_SWITCH_IGNORED'; end if;
  loop
    select * into j from public.claim_next_agent_job();
    exit when j.id is null;
    n:=n+1;
    if n>5 or j.job_type<>'PRODUCT_YEAR' or j.input->>'provider'<>'reused-evidence'
      or public.qa_s28b_read_my_job(j.id) is null
      or exists(select from public.claim_next_agent_job()) then raise exception 'TEST_SCOPE_OR_SLOT'; end if;
    if public.qa_s28_gate_openai_send('PRODUCT_YEAR',j.id,'BR:'||j.brand,repeat('0',64),false)<>'OFF'
      then raise exception 'TEST_GATE_NOT_OFF'; end if;
    perform public.fail_agent_job(j.id,'{"code":"SYNTHETIC_ROLLBACK_TEST"}'::jsonb);
  end loop;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if n<>5 or p.mode<>'DISABLED' or not p.paused or p.profiles#>>'{fipePilot,status}'<>'CLOSED'
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or (select count(*) from public.agent_spend_reservations)<>reserves
    or (select sum(amount_usd) from public.agent_spend_reservations) is distinct from exposure
  then raise exception 'TEST_CLOSURE_OR_RESERVES'; end if;
end $test$;
select 'MY_QUEUE_FIVE_SCOPES_ONE_SLOT_GATE_OFF_RESERVES_PRESERVED' as result;
rollback;
