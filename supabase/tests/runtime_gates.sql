-- QA integration regression. No provider dispatch, decisions or persistent fixture jobs.
begin;
set local statement_timeout='45s';
set local lock_timeout='3s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
select public.qa_runtime_register_worker(now(),repeat('0',40));
do $$
declare p public.qa_execution_policy_revisions;q public.qa_execution_policy_revisions;j public.agent_jobs;
 other public.agent_jobs;b text;c jsonb;ctx jsonb;outcome jsonb;rid uuid;old_count bigint;old_prices bigint;policy_hash text;
 budget text;reservation uuid;usage_before numeric;usage_after numeric;blocked boolean;stamp timestamptz;step int;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 assert not exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')),'QA_IDLE_REQUIRED_FOR_TRANSACTIONAL_QUEUE_REGRESSION';
 assert p.version=696 and p.mode='SUPERVISED' and p.day_usd=.1 and p.month_usd=10 and p.global_slots=1,'PRESERVE_696';
 select md5(to_jsonb(p)::text) into policy_hash;
 select count(*) into old_count from public.agent_findings;
 select count(*) into old_prices from public.product_public_prices;
 q:=p;q.profiles:=q.profiles||'{"priceBatch":{"status":"OPEN","approval":"expired-pilot"},"fipePilot":{"status":"OPEN","approval":"expired-pilot"}}'::jsonb;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' loop
  j.id:=gen_random_uuid();j.status:='QUEUED';j.job_type:='SPEC_INTELLIGENCE';j.brand:=b;j.market:='BR';j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','runtime-spec-source','revision',p.version,'maximumUsd',0,'maximumProviderCalls',0,'evidenceVersion',md5('ROLLBACK_RUNTIME'));
  c:=public.qa_runtime_job_contract(q,j);
  assert c->>'allowed'='true',concat('FIVE_BRAND_NORMAL_ADMISSION ',b,' ',c);
  other:=j;other.input:=other.input||'{"priceBatchApproval":"foreign-old-permit"}'::jsonb;
  assert public.qa_runtime_job_contract(q,other)->>'allowed'='false','NO_FOREIGN_PERMIT_BROADENING';
 end loop;
 other:=j;other.brand:='FORD';assert public.qa_runtime_job_contract(p,other)->>'reason'='BRAND_DISABLED','FORD_OFF';
 q:=p;q.profiles:=jsonb_set(q.profiles,'{agentControls,SPEC_INTELLIGENCE}','false');
 assert public.qa_runtime_job_contract(q,j)->>'reason'='AGENT_DISABLED','AGENT_SWITCH';
 q:=p;q.paused:=true;assert public.qa_runtime_job_contract(q,j)->>'reason'='GLOBAL_PAUSED','GLOBAL_PAUSE';
 q:=p;q.profiles:=jsonb_set(q.profiles,'{agentSchedules,SPEC_INTELLIGENCE,autoRun}','false');
 -- Natural window may still be open: it is a schedule decision, never a pilot permit.
 assert public.qa_runtime_job_contract(q,j)->>'reason' in ('SCHEDULE_WAIT','ELIGIBLE'),'SCHEDULE_CONTRACT';

 -- A zero-provider source read does not acquire a financial reservation.
 update public.qa_budget_policy set enabled=false where singleton;
 assert public.qa_runtime_job_contract(p,j)->>'allowed'='true','ZERO_PROVIDER_INDEPENDENT_OF_AI_GATE';
 assert public.qa_s28i_finance(p,j.brand,.001,false,'SPEC_INTELLIGENCE',0)='GATE_OFF','PAID_GATE_PRESERVED';
 update public.qa_budget_policy set enabled=true where singleton;
 assert public.qa_s28i_finance(p,j.brand,1,false,'SPEC_INTELLIGENCE',0)<>'ELIGIBLE','EXHAUSTED_BUDGET_DENIAL';

 -- Queue insertion and actual bounded claim both use the same contract.
 insert into public.agent_jobs(id,job_type,status,market,brand,input,created_by)
 values(j.id,j.job_type,'QUEUED',j.market,j.brand,j.input,j.created_by);
 -- Existing authorized RPCs prepare references/planner scope while queued; admission freezes at claim.
 update public.agent_jobs set input=input||'{"modelYear":2027}'::jsonb where id=j.id;
 select * into strict j from public.qa_runtime_claim_ready(p);
 assert j.input->>'provider'='runtime-spec-source' and j.status='RUNNING','ACTUAL_ZERO_PROVIDER_CLAIM';
 other:=j;other.id:=gen_random_uuid();other.status:='QUEUED';
 assert public.qa_runtime_job_contract(p,other)->>'reason'='GLOBAL_CONCURRENCY_BUSY','GLOBAL_SLOT_ONE';
 blocked:=false;
 begin update public.agent_jobs set input=input||'{"maximumUsd":1}'::jsonb where id=j.id;
 exception when raise_exception then blocked:=sqlerrm='RUNTIME_SCOPE_IMMUTABLE';end;
 assert blocked,'FROZEN_REQUEST_IMMUTABLE';
 blocked:=false;
 begin update public.agent_jobs set input=input||'{"newExecutionFlag":true}'::jsonb where id=j.id;
 exception when raise_exception then blocked:=sqlerrm='RUNTIME_SCOPE_IMMUTABLE';end;
 assert blocked,'UNKNOWN_EXECUTION_INPUT_IMMUTABLE';
 ctx:=public.qa_runtime_spec_context(j.id,j.claimed_at);rid:=(ctx->>'runId')::uuid;
 for step in 1..8 loop
  outcome:=public.qa_runtime_spec_finish(j.id,j.claimed_at,rid,'{"providerCalls":0,"costUsd":0,"sources":{"checked":0,"unavailable":0}}');
  exit when outcome->>'done'='true';
 end loop;
 assert outcome->>'reviewOnly'='true' and outcome->>'published'='false','SUPERVISED_REVIEW_ONLY';
 assert public.qa_runtime_spec_finish(j.id,j.claimed_at,rid,'{"providerCalls":0,"costUsd":0}')=outcome,'IDEMPOTENT_FINISH';
 update public.agent_jobs set status='COMPLETED',completed_at=now(),run_id=rid where id=j.id;

 -- Interrupted zero-provider work can recover, but not through financial exposure.
 j.id:=gen_random_uuid();j.claimed_at:=now()-interval '11 minutes';j.status:='RUNNING';
 insert into public.agent_jobs(id,job_type,status,market,brand,input,created_by,claimed_at)
 values(j.id,j.job_type,j.status,j.market,j.brand,j.input-'runtimeSpecRunId',j.created_by,j.claimed_at);
 select budget_key into strict budget from public.agent_spend_budgets where budget_key like 'qa:%' order by budget_key limit 1;
 select day_used into usage_before from public.qa_s28_window_usage('SPEC_INTELLIGENCE');
 insert into public.agent_spend_reservations(budget_key,model,amount_usd,status,created_at,completed_at,job_id)
 values(budget,'SPEC_INTELLIGENCE',1,'UNKNOWN',now(),now(),j.id) returning id into reservation;
 select day_used into usage_after from public.qa_s28_window_usage('SPEC_INTELLIGENCE');
 assert usage_after>=usage_before+1,'UNKNOWN_COUNTED_AS_EXPOSURE';
 assert not public.qa_runtime_source_retry_allowed(j),'UNKNOWN_NEVER_REPLAYED';
 perform public.qa_runtime_recover_stale();
 assert exists(select from public.agent_jobs where id=j.id and status='RUNNING'),'UNKNOWN_NOT_RESET';
 assert public.qa_s28i_finance(p,j.brand,.001,false,'SPEC_INTELLIGENCE',0) in ('DAY_LIMIT','MONTH_LIMIT','AGENT_LIMIT','AGENT_BUDGET_LIMIT'),'UNKNOWN_BUDGET_DENIAL';
 -- Reconciliation is tested only on this synthetic reservation inside ROLLBACK.
 update public.agent_spend_reservations set status='COMPLETED',actual_cost_usd=0 where id=reservation;
 update public.agent_jobs set status='CANCELLED',completed_at=now() where id=j.id;
 j.id:=gen_random_uuid();
 insert into public.agent_jobs(id,job_type,status,market,brand,input,created_by,claimed_at)
 values(j.id,j.job_type,'RUNNING',j.market,j.brand,j.input-'runtimeSpecRunId',j.created_by,now()-interval '11 minutes');
 assert public.qa_runtime_recover_stale()=1,'ZERO_PROVIDER_INTERRUPTION_RECOVERED';
 assert exists(select from public.agent_jobs where id=j.id and error->>'failureClass'='TIMEOUT'),'TIMEOUT_OBSERVABLE';

 assert not exists(select from public.catalog_mmvs m cross join (select fipe_code from public.catalog_mmv_fipe_mappings union select fipe_code from public.agent_fipe_mapping_candidates) f
  where public.qa_s28g_niro_variant_conflict(m.id,f.fipe_code) is distinct from public.qa_runtime_prev_qa_s28g_niro_variant_conflict(m.id,f.fipe_code)),
  'EXISTING_CONFLICT_GUARDS_PRESERVED_AS_DATA';
 assert (select count(*) from public.product_public_prices)=old_prices,'NO_PRICE_PUBLICATION';
 assert (select md5(to_jsonb(x)::text) from public.qa_execution_policy_revisions x where version=696)=policy_hash,'NO_POLICY_WRITE';
 assert strpos(pg_get_functiondef('public.claim_next_agent_job()'::regprocedure),'perform public.qa_s28_advance_price_batch')=0,'NO_LEGACY_GLOBAL_CLOSURE';
 assert strpos(pg_get_functiondef('public.claim_next_agent_job()'::regprocedure),'perform public.qa_s28_advance_fipe_batch')=0,'NO_LEGACY_FIPE_GLOBAL_CLOSURE';
end $$;
-- Performance regressions exercise the real planner, without provider execution.
do $performance$
declare p public.qa_execution_policy_revisions;j public.agent_jobs;started timestamptz;b text;r jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 started:=clock_timestamp();perform public.qa_s28h_hour(p);
 assert extract(epoch from clock_timestamp()-started)<8,'BOUNDED_HOURLY_PROJECTION';
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' loop
  started:=clock_timestamp();r:=public.qa_s28i_preflight(p,'SPEC_INTELLIGENCE',b);
  assert r->>'reason' is not null,'PREFLIGHT_REASON_REQUIRED';
  assert extract(epoch from clock_timestamp()-started)<8,'BOUNDED_SPEC_PREFLIGHT';
 end loop;
 -- A canonical-input change must wake the planner, even after all current scopes completed.
 -- This alias fixture is visible only inside this rolled-back transaction.
 update public.products set version=version||' ROLLBACK_ONLY' where id=(select min(id) from public.products
  where is_active and mmv_id is not null and public.qa_s28f_key(brand)='BAIC');
 started:=clock_timestamp();select * into j from public.claim_next_agent_job();
 assert extract(epoch from clock_timestamp()-started)<8,'BOUNDED_NORMAL_CLAIM';
 assert j.input->>'provider'='runtime-spec-source','GENERIC_SPEC_AUTOMATIC_PLANNER';
end $performance$;
select 'PASS runtime admission, five brands, expired pilots, financial preflight, UNKNOWN, source retry, bounded claim, immutable scope and recovery; all effects rolled back' result;
rollback;
