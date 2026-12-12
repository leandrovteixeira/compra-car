-- QA real pending sources: no decision, impersonation, source approval or provider call.
begin;
set local statement_timeout='20s';
do $test$
declare p public.qa_execution_policy_revisions; settings jsonb; v bigint; pr record;
  entries jsonb:='[]'; target jsonb; wire text; receipt jsonb; n int; reserves int;
begin
  select count(*) into n from public.agent_jobs;
  select count(*) into reserves from public.agent_spend_reservations;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  settings:=jsonb_set(p.profiles->'brandPlanner','{enabledStages}','["FIPE_DISCOVERY","PRODUCT_YEAR","PRICE_INTELLIGENCE","SPEC_INTELLIGENCE"]');
  settings:=jsonb_set(settings,'{limitsByStage,SPEC_INTELLIGENCE}',
    '{"maxAttempts":1,"retryDelayMs":60000,"maxInputTokens":0,"maxOutputTokens":0,"maximumExposureUsd":0}');
  v:=public.qa_s28b_record_planner_policy(p.version,settings,p.actor_id,'Rollback pending Spec source batch; no review decisions');
  for pr in select product.*,s.id source_id,s.source_run_id,s.source_scope_sha256,
    r.summary#>>'{snapshot,technicalSha256}' technical_hash
    from public.products product join public.agent_spec_source_validities s on s.mmv_id=product.mmv_id
    join public.agent_runs r on r.id=s.source_run_id
    where product.id in (1240,1241) and s.status='PENDING' order by product.id loop
    target:=jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'modelYear',2027,'model',pr.model,'version',pr.version);
    receipt:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',pr.brand,target,null);
    wire:=jsonb_build_object('kind','SPEC_SOURCE_FIRST','maximumUsd',0,'maximumProviderCalls',0,'target',target,
      'sourceValidityId',pr.source_id,'sourceRunId',pr.source_run_id,'pdfSha256',pr.source_scope_sha256,'technicalSha256',pr.technical_hash)::text;
    entries:=entries||jsonb_build_array(jsonb_build_object('agent','SPEC_INTELLIGENCE','mmvId',pr.mmv_id,'target',target,
      'wire',wire,'hash',encode(sha256(convert_to(wire,'UTF8')),'hex'),'evidenceVersion',receipt->>'evidenceVersion'));
  end loop;
  if jsonb_array_length(entries)<>2 then raise exception 'TEST_TWO_PENDING_SOURCES_REQUIRED';end if;
  if not public.qa_s28b_spec_source_entry_valid(entries->0,false)
    or public.qa_s28b_spec_source_entry_valid(entries->0,true)
    or public.qa_s28b_spec_source_entry_valid(jsonb_set(entries->0,'{hash}',to_jsonb(repeat('0',64))),false)
  then raise exception 'TEST_PENDING_SOURCE_OR_HASH_GATE';end if;
  perform public.qa_s28_authorize_fipe_batch(v,p.actor_id,gen_random_uuid(),entries,'Rollback authorized scope waits for real source reviews');
  if exists(select from public.claim_next_agent_job()) or exists(select from public.claim_next_agent_job())
    or (select count(*) from public.agent_jobs)<>n
    or (select count(*) from public.agent_spend_reservations)<>reserves
  then raise exception 'TEST_UNAPPROVED_SOURCE_DISPATCHED';end if;
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.profiles#>>'{fipePilot,status}'<>'OPEN' then raise exception 'TEST_PENDING_SCOPE_PREMATURELY_CLOSED';end if;
  perform public.qa_s28_pause_admissions(p.version,p.actor_id,'Rollback pause prevents dispatch of waiting source scopes');
  if exists(select from public.claim_next_agent_job()) then raise exception 'TEST_PAUSE_NOT_RESPECTED';end if;
end $test$;
select 'PENDING_SOURCES_WAIT_NO_JOBS_NO_RESERVES_HASH_AND_PAUSE_ENFORCED' as result;
rollback;
