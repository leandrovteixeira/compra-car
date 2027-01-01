-- QA TRANSACTIONAL FIXTURE ONLY. No provider calls, V2 jobs, catalog identity or publication.
-- An uncommitted source fixture is admitted only by the existing V1 producer and claim.
-- Every row, reservation, authorization and simulated send-decision is ROLLED BACK.
begin;
set local statement_timeout='8s';set local lock_timeout='5s';
do $guard$ begin
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 if not exists(select from bootsy_authority.control where authority='V1' and epoch=1)
 or (select max(version) from public.qa_execution_policy_revisions)<>701
 or exists(select from public.agent_jobs where status='RUNNING')
 or exists(select from public.agent_spend_reservations where status='PENDING')
 then raise exception 'QA_FINANCIAL_TEST_SLOT_OR_AUTHORITY_UNAVAILABLE';end if;
end $guard$;
do $source$ declare sid uuid:=gen_random_uuid();body text:='arcfox t1 versões • arcfox t1 QA CONTRACT R$ 129.900 ';
begin
 if not exists(select from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id
  cross join lateral jsonb_array_elements(c.source_entries) e where t.enabled and c.status='ACTIVE' and t.market='BR'
  and public.qa_s28f_key(t.brand)='BAIC' and e->>'url'='https://www.baicauto.com.br/veiculos/arcfox-t1' and e->>'type'='MODEL_PAGE')
 then raise exception 'QA_FINANCIAL_TEST_OFFICIAL_CONNECTOR_REQUIRED';end if;
 insert into public.agent_source_snapshots(id,market,brand,source_url,source_type,http_status,content_sha256,normalized_sha256,observed_at,semantic_document)
 values(sid,'BR','BAIC','https://www.baicauto.com.br/veiculos/arcfox-t1','MODEL_PAGE',200,
 encode(sha256(convert_to(body,'UTF8')),'hex'),encode(sha256(convert_to(body,'UTF8')),'hex'),statement_timestamp(),
 jsonb_build_object('revision','28G.1','text',body,'vehicles','[]'::jsonb,'testOnly',true));
 perform set_config('qa.m42a1_fixture_snapshot',sid::text,true);
end $source$;
insert into public.qa_runtime_preflight_cursor(stage,brand,cursor_id)
 values('FLIGHT_POLL_PHASE','*',1),('PAID_PLAN_PHASE','*',3),('OTHER_PAID_ADMISSION','*',10)
on conflict(stage,brand) do update set cursor_id=excluded.cursor_id;
set local role service_role;
do $claim$ declare j public.agent_jobs;begin
 perform 1 from public.qa_s28_flight_poll();
 select * into strict j from public.agent_jobs where status='QUEUED' and input->>'snapshotId'=current_setting('qa.m42a1_fixture_snapshot');
 perform 1 from public.qa_s28_flight_poll();
 perform set_config('qa.m42a1_fixture_job',j.id::text,true);
end $claim$;
reset role;
do $internal$ declare j public.agent_jobs;denial text;begin
 select * into strict j from public.agent_jobs where id=current_setting('qa.m42a1_fixture_job')::uuid and status='RUNNING';
 begin
  perform public.qa_agent_spend_admit_job(j.id,'qa:BR:BAIC:BRAND_CONNECTOR',j.job_type,2);
  raise exception 'QA_FINANCIAL_TEST_EXPECTED_PREFLIGHT_DENIAL';
 exception when others then
  denial:=sqlerrm;if denial<>'COST_FINANCIAL_PREFLIGHT_REQUIRED' then raise;end if;
 end;
 perform set_config('qa.m42a1_internal_preflight',denial,true);
end $internal$;
set local role service_role;
do $finance$ declare j public.agent_jobs;r public.agent_spend_reservations;
wire text;decision text;duplicate text;denial text;t timestamptz:=clock_timestamp();epoch_denial text;before_reservations bigint;
mode text:=coalesce(nullif(current_setting('qa.m42a1_finance_mode',true),''),'UNKNOWN');outcome jsonb;
begin
 select count(*) into before_reservations from public.agent_spend_reservations;
 select * into strict j from public.agent_jobs where id=current_setting('qa.m42a1_fixture_job')::uuid and status='RUNNING';
 begin
  perform public.qa_agent_spend_admit_job(j.id,'qa:BR:BAIC:BRAND_CONNECTOR',j.job_type,2);
  raise exception 'QA_FINANCIAL_TEST_EXPECTED_PREFLIGHT_DENIAL';
 exception when insufficient_privilege then
  denial:='ROLE_DENIED_NO_DIRECT_RESERVE';
 end;
 wire:=public.qa_s28_flight_reserve(j.id,j.claimed_at);
 if encode(sha256(convert_to(wire,'UTF8')),'hex') is distinct from j.input->>'hash' then raise exception 'QA_FINANCIAL_TEST_WIRE_CHANGED';end if;
 select * into strict r from public.agent_spend_reservations where job_id=j.id;
 if r.status<>'PENDING' or r.amount_usd<>(j.input->>'usd')::numeric then raise exception 'QA_FINANCIAL_TEST_RESERVATION_INVALID';end if;
 decision:=public.qa_s28_gate_openai_send(j.job_type,j.id,'BR:BAIC',j.input->>'hash',false);
 duplicate:=public.qa_s28_gate_openai_send(j.job_type,j.id,'BR:BAIC',j.input->>'hash',false);
 if decision<>'ALLOWED' or duplicate<>'ALREADY_ATTEMPTED' then raise exception 'QA_FINANCIAL_TEST_GATE_OR_DEDUPE_FAILED';end if;
 if mode='USAGE' then
  -- Synthetic usage fixture, ONLY within this transaction. Never a real provider receipt.
  outcome:=jsonb_build_object('diagnostic',jsonb_build_object('clientRequestId',j.id,'testOnly',true),
   'receipt',jsonb_build_object('id','resp_QA_M42A1_USAGE_FIXTURE','model','gpt-4.1-mini-2025-04-14','input',100,'output',10,'cached',0,'assessment','NONE'));
  perform public.qa_s28_flight_checkpoint(j.id,j.claimed_at,outcome);
 end if;
 -- No HTTP request is made. Missing usage must remain UNKNOWN; a validated usage fixture must reconcile its measured amount.
 perform public.qa_s28_flight_finish(j.id,j.claimed_at,null);
 select * into strict r from public.agent_spend_reservations where id=r.id;
 if mode='USAGE' then
  if r.status<>'COMPLETED' or r.actual_cost_usd<>0.000056 then raise exception 'QA_FINANCIAL_TEST_USAGE_RECONCILIATION_FAILED';end if;
 elsif r.status<>'UNKNOWN' or r.actual_cost_usd is not null then raise exception 'QA_FINANCIAL_TEST_UNKNOWN_WAS_LOST';end if;
 perform public.qa_s28_flight_finish(j.id,j.claimed_at,null); -- terminal settlement is idempotent
 perform set_config('request.headers','{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"2"}',true);
 begin
  perform public.qa_s28_gate_openai_send(j.job_type,j.id,'BR:BAIC',j.input->>'hash',false);
  raise exception 'QA_FINANCIAL_TEST_EXPECTED_EPOCH_DENIAL';
 exception when sqlstate '55000' then epoch_denial:=sqlerrm;end;
 if epoch_denial<>'PLANNER_AUTHORITY_STALE' then raise exception 'QA_FINANCIAL_TEST_EPOCH_INVALID';end if;
 perform set_config('qa.m42a1_finance_receipt',jsonb_build_object('role',current_user,'authority','V1','epoch',1,
  'transaction','ROLLBACK','fixture','UNCOMMITTED_OFFICIAL_CARD_TEST_ONLY','operationalV2Jobs',0,'providerCalls',0,
  'usageFixture',case when mode='USAGE' then 'SIMULATED_PROVIDER_USAGE_IN_ROLLBACK' else 'RESPONSE_UNAVAILABLE' end,
  'admittedBy','EXISTING_V1_PRODUCER_AND_CLAIM','financialPreflight','PRESERVED','directReserveBypass',denial,
  'internalPreflight',current_setting('qa.m42a1_internal_preflight'),
  'maximumUsd',r.amount_usd,'requestHash',j.input->>'hash','gate',decision,'repeatGate',duplicate,
  'responseUnavailableReservation',r.status,'actualCostUsd',r.actual_cost_usd,'staleEpoch',epoch_denial,
  'durationMs',extract(epoch from(clock_timestamp()-t))*1000,'reservationsInTransaction',(select count(*) from public.agent_spend_reservations)-before_reservations)::text,true);
end $finance$;
select current_setting('qa.m42a1_finance_receipt')::jsonb receipt;
rollback;
