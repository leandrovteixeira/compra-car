-- QA only. Transactional probes; no committed job, dispatch, send or financial change.
begin;
select bootsy_authority.cas(1,1,'M4.1 real root rejection rollback');
do $t$ declare n text;begin
 for n in select unnest(array['claim_next_agent_job','qa_s28_flight_poll','qa_watcher_schedule_tick','watcher_claim_schedule_job']) loop
  begin execute format('select public.%I()',n);raise exception 'M41_EXPECTED_STALE_ROOT';
  exception when sqlstate '55000' then if sqlerrm<>'PLANNER_AUTHORITY_STALE' then raise;end if;end;
 end loop;
 begin perform public.watcher_claim_source('missing-source','m41-regression',60);raise exception 'M41_EXPECTED_STALE_CONSUMER';
 exception when sqlstate '55000' then if sqlerrm<>'PLANNER_AUTHORITY_STALE' then raise;end if;end;
end $t$;
select jsonb_build_object('epochInside',(select epoch from bootsy_authority.control),'guardedRoots',(select count(*) from bootsy_authority.root_fences),
 'definitionsMatch',(select bool_and(md5(pg_get_functiondef(signature::regprocedure))=current_hash) from bootsy_authority.root_fences),
 'aclUnchanged',(select bool_and((select proacl::text from pg_proc where oid=signature::regprocedure) is not distinct from original_acl) from bootsy_authority.root_fences),
 'stalePlannerClaimDenied',true,'staleFlightPollDenied',true,'staleSchedulerDenied',true,'staleWatcherClaimDenied',true,'staleConsumerLeaseDenied',true,'paidCalls',0) receipt;
rollback;

begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$ declare p public.qa_execution_policy_revisions;m public.catalog_models;j public.agent_jobs;
 req jsonb;c jsonb;claim_time timestamptz:=clock_timestamp();accepted boolean:=false;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 for m in select model.* from public.catalog_models model
 where model.status='ACTIVE' and model.market='BR' and p.profiles#>>array['brandControls',public.qa_s28f_key(model.brand),'enabled']='true' order by model.id loop
  req:=jsonb_build_object('version','ENTITY_SOURCE_RESEARCH_V1','kind','MM','id',m.id,'goal','PRICE_RESEARCH');
  j:=jsonb_populate_record(null::public.agent_jobs,jsonb_build_object('id',gen_random_uuid(),'job_type','PRICE_INTELLIGENCE','status','QUEUED',
   'brand',m.brand,'market',m.market,'created_by',p.actor_id,'created_at',now(),
   'input',jsonb_build_object('provider','entity-source-research','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,'entityResearch',req)));
  if public.qa_runtime_job_contract(p,j)->>'allowed'='true' then accepted:=true;exit;end if;
 end loop;
 if not accepted then raise exception 'M41_NO_SCHEDULE_ELIGIBLE_SCOPE_FOR_ROLLBACK_TEST';end if;
 insert into public.agent_jobs(id,job_type,status,brand,market,created_by,input) values(j.id,j.job_type,j.status,j.brand,j.market,j.created_by,j.input);
 update public.agent_jobs set status='RUNNING',claimed_at=claim_time where id=j.id;
 c:=public.qa_m41_entity_research_context(j.id,claim_time);
 perform public.qa_m41_entity_research_checkpoint(j.id,claim_time,jsonb_build_object('version','ENTITY_SOURCE_RESEARCH_V1','request',req,
  'outcome','INVESTIGATING','observations','[]'::jsonb,'providerCalls',0,'costUsd',0,'satisfiesCoverage',false,'applicationAuthorized',false));
 begin
  update public.agent_jobs set input=jsonb_set(input,'{entityResearch,id}',to_jsonb(gen_random_uuid()::text)) where id=j.id;
  raise exception 'M41_EXPECTED_IMMUTABLE_SCOPE';
 exception when others then if sqlerrm<>'RUNTIME_SCOPE_IMMUTABLE' then raise;end if;end;
 perform set_config('bootsy.m41.qa_test_receipt',jsonb_build_object('brand',m.brand,'model',m.model,'contextVerified',c->'request'=req,
 'checkpointRecorded',true,'identityMutationRejected',true,'providerCalls',0,'costUsd',0,'operationalDispatch',false,'rollbackRequired',true)::text,true);
end $test$;
select current_setting('bootsy.m41.qa_test_receipt')::jsonb receipt;
rollback;
