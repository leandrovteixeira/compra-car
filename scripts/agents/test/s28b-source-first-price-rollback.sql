-- QA only. Frozen synthetic zero-provider requests for the two authorized Compass products.
-- No SDK, findings or catalog mutation. Always rollback.
begin;
set local statement_timeout='20s';
do $test$
declare p public.qa_execution_policy_revisions; settings jsonb; actor uuid; v bigint;
  entries jsonb:='[]'; pr record; target jsonb; receipt jsonb; wire text;
  j public.agent_jobs; n int:=0; held numeric; before_reserves int;
begin
  select count(*),sum(amount_usd) into before_reserves,held from public.agent_spend_reservations;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  actor:=p.actor_id;
  settings:=jsonb_set(p.profiles->'brandPlanner','{enabledStages}','["FIPE_DISCOVERY","PRODUCT_YEAR","PRICE_INTELLIGENCE"]');
  settings:=jsonb_set(settings,'{limitsByStage,PRICE_INTELLIGENCE}',
    '{"maxAttempts":1,"retryDelayMs":60000,"maxInputTokens":0,"maxOutputTokens":0,"maximumExposureUsd":0}');
  v:=public.qa_s28b_record_planner_policy(p.version,settings,actor,'Rollback source-first Price batch test');
  for pr in select * from public.products where id in (1240,1241) order by id loop
    target:=jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'modelYear',pr.model_year,'model',pr.model,'version',pr.version);
    receipt:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',pr.brand,target,null);
    wire:=jsonb_build_object('kind','PRICE_SOURCE_FIRST','market','BR','brand',pr.brand,'maximumUsd',0,
      'maximumProviderCalls',0,'target',target,'observation',jsonb_build_object('currencyCode','BRL',
        'msrpAmount','1.00','sourceUrl','https://www.jeep.com.br/compass.html','contentHash',repeat('a',64)))::text;
    entries:=entries||jsonb_build_array(jsonb_build_object('agent','PRICE_INTELLIGENCE','mmvId',pr.mmv_id,
      'target',target,'wire',wire,'hash',encode(sha256(convert_to(wire,'UTF8')),'hex'),'evidenceVersion',receipt->>'evidenceVersion'));
  end loop;
  perform public.qa_s28_authorize_fipe_batch(v,actor,gen_random_uuid(),entries,'Rollback Price source-first zero calls test');
  loop
    select * into j from public.claim_next_agent_job();
    exit when j.id is null;
    n:=n+1;
    if n>2 or j.job_type<>'PRICE_INTELLIGENCE' or j.input->>'provider'<>'source-first'
      or exists(select from public.claim_next_agent_job()) then raise exception 'TEST_PRICE_SLOT_OR_SCOPE'; end if;
    if public.qa_s28_gate_openai_send('PRICE_INTELLIGENCE',j.id,'BR:JEEP',j.input->>'expectedRequestHash',false)<>'OFF'
      then raise exception 'TEST_PRICE_GATE_NOT_OFF'; end if;
    perform public.fail_agent_job(j.id,'{"code":"SYNTHETIC_ROLLBACK_TEST"}'::jsonb);
  end loop;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if n<>2 or p.mode<>'DISABLED' or not p.paused or p.profiles#>>'{fipePilot,status}'<>'CLOSED'
    or (select count(*) from public.agent_spend_reservations)<>before_reserves
    or (select sum(amount_usd) from public.agent_spend_reservations) is distinct from held
  then raise exception 'TEST_PRICE_CLOSURE_OR_FINANCIAL_CHANGE'; end if;
end $test$;
select 'TWO_PRICE_SCOPES_SEQUENTIAL_GATE_OFF_ZERO_RESERVES_AUTOCLOSED' as result;
rollback;
