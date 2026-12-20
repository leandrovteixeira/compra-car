-- SIMULATED integration fixtures. Every fixture, policy revision and write rolls back.
-- Run only after the real QA worker is idle; never use these fixtures as real jobs.
begin;
set local statement_timeout='25s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$
declare p public.qa_execution_policy_revisions; original public.qa_execution_policy_revisions;
 s uuid:=gen_random_uuid();ev uuid:=gen_random_uuid();noise uuid:=gen_random_uuid();unknown_event uuid:=gen_random_uuid();
 b public.agent_jobs; child public.agent_jobs; completed_fipe public.agent_jobs;
 original_fingerprint text; blocked_fingerprint text;
 doc jsonb; before_reserves jsonb;after_reserves jsonb;outcome jsonb;
begin
 if exists(select from public.agent_jobs where status='RUNNING') then raise exception 'TEST_REQUIRES_IDLE_WORKER';end if;
 select * into strict original from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict completed_fipe from public.agent_jobs where brand='Kia'
  and job_type='FIPE_DISCOVERY' and status='COMPLETED' order by completed_at desc limit 1;
 original_fingerprint:=public.qa_s28b_replan_fingerprint(completed_fipe);
 select jsonb_agg(to_jsonb(r) order by id) into before_reserves from public.agent_spend_reservations r;
 if has_function_privilege('anon','public.qa_s28g_context(uuid,timestamptz)','execute')
  or has_function_privilege('authenticated','public.qa_s28g_context(uuid,timestamptz)','execute')
  or not has_function_privilege('service_role','public.qa_s28g_context(uuid,timestamptz)','execute') then raise exception 'TEST_CONTEXT_PERMISSIONS';end if;
 if exists(select from public.agent_source_change_events where brand='Jeep' and detected_at>='2026-12-18'
  and change_type='CONTENT_CHANGED' and source_url in ('https://www.media.stellantis.com/br-pt/jeep','https://www.media.stellantis.com/br-pt/jeep/press')
  and (semantic_state<>'UNKNOWN' or handoff_status<>'BLOCKED_EVIDENCE' or consumed_by_job_id is not null))
 then raise exception 'TEST_JEEP_HISTORY_FALSELY_CONSUMED';end if;
 -- An isolated official-origin fixture; no historical source bodies are changed.
 update public.brand_connectors c set source_entries=source_entries||jsonb_build_array(jsonb_build_object(
  'url','https://www.kia.com.br/28g-fixture','type','MODEL_PAGE','priority',2))
 from public.brand_connector_targets t where t.id=c.target_id and lower(t.brand)='kia' and c.status='ACTIVE';
 doc:=jsonb_build_object('revision','28G.1','text','SYNTHETIC 28G FIXTURE','fingerprint',repeat('d',64),'vehicles',
  jsonb_build_array(jsonb_build_object('model','Fixture','version','TEST','modelYear',2027,'productionYear',2026,
  'locator','fixture','excerpt','SYNTHETIC 28G FIXTURE')));
 insert into public.agent_source_snapshots(id,market,brand,source_url,source_type,http_status,content_sha256,normalized_sha256,semantic_document)
 values(s,'BR','Kia','https://www.kia.com.br/28g-fixture','MODEL_PAGE',200,repeat('e',64),repeat('f',64),doc);
 insert into public.agent_source_change_events(id,market,brand,source_url,source_type,change_type,current_snapshot_id,confirmation_status,semantic_state,semantic_reason)
 values(ev,'BR','Kia','https://www.kia.com.br/28g-fixture','MODEL_PAGE','FIRST_OBSERVATION',s,'CONFIRMED','RELEVANT','SYNTHETIC_TEST'),
 (noise,'BR','Kia','https://www.kia.com.br/28g-fixture','MEDIA_CENTER','CONTENT_CHANGED',s,'CONFIRMED','IRRELEVANT','EDITORIAL_ONLY_NO_AUTOMOTIVE_CHANGE'),
 (unknown_event,'BR','Kia','https://www.kia.com.br/28g-fixture','MODEL_PAGE','CONTENT_CHANGED',s,'CONFIRMED','UNKNOWN','HISTORICAL_CONTENT_UNAVAILABLE');
 insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
 values(original.mode,original.paused,original.month_usd,original.day_usd,original.agent_day_usd,original.global_slots,original.brand_slots,
  jsonb_set(original.profiles,'{brandControls,KIA,enabled}','false'),original.actor_id,'S28G ROLLBACK FIXTURE BLOCK') returning * into p;
 blocked_fingerprint:=public.qa_s28b_replan_fingerprint(completed_fipe);
 if blocked_fingerprint is not distinct from original_fingerprint then raise exception 'TEST_POLICY_CHANGE_DID_NOT_WAKE_REPLAN';end if;
 perform public.qa_s28g_reconcile(p);
 if not exists(select from public.agent_source_change_events where id=ev and handoff_status='BLOCKED_POLICY' and consumed_by_job_id is null and handoff_job_id is null)
 then raise exception 'TEST_BLOCKED_EVENT_CONSUMED';end if;
 if not exists(select from public.agent_source_change_events where id=noise and handoff_status='DISCARDED' and consumed_by_job_id is null)
 then raise exception 'TEST_EDITORIAL_NOT_DISCARDED';end if;
 if not exists(select from public.agent_source_change_events where id=unknown_event and handoff_status='BLOCKED_EVIDENCE' and consumed_by_job_id is null)
 then raise exception 'TEST_UNKNOWN_FALSELY_CONSUMED';end if;
 insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
 values(original.mode,original.paused,original.month_usd,original.day_usd,original.agent_day_usd,original.global_slots,original.brand_slots,
  original.profiles,original.actor_id,'S28G ROLLBACK FIXTURE UNBLOCK') returning * into p;
 if public.qa_s28b_replan_fingerprint(completed_fipe) is distinct from original_fingerprint
 then raise exception 'TEST_POLICY_RESTORE_CHANGED_EVIDENCE_FINGERPRINT';end if;
 perform public.qa_s28g_reconcile(p);
 select * into strict b from public.agent_jobs where input->>'sourceEventId'=ev::text and job_type='BRAND_CONNECTOR';
 if b.status<>'QUEUED' then raise exception 'TEST_RESUME_NOT_QUEUED';end if;
 perform public.qa_s28g_reconcile(p);
 if (select count(*) from public.agent_jobs where input->>'sourceEventId'=ev::text)<>1 then raise exception 'TEST_DUPLICATE_BRAND_JOB';end if;
 if (select consumed_by_job_id from public.agent_source_change_events where id=ev) is not null then raise exception 'TEST_ENQUEUE_IS_NOT_CONSUMPTION';end if;
 update public.agent_jobs set status='RUNNING',claimed_at=now() where id=b.id returning * into b;
 perform public.qa_s28g_context(b.id,b.claimed_at);
 if exists(select from public.claim_next_agent_job()) then raise exception 'TEST_CONCURRENCY_EXCEEDED';end if;
 outcome:=public.qa_s28e_recover_brand(clock_timestamp()+interval '1 second');
 if outcome->>'status'<>'WAITING' then raise exception 'TEST_RECENT_LEASE_NOT_PRESERVED';end if;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,created_by)
 values(b.id,'BRAND_CONNECTOR','COMPLETED','BR','Kia','semantic-evidence','SOURCE_SEMANTIC_HANDOFF','28G.1',now(),now(),
  jsonb_build_object('evidenceVersion',repeat('d',64)),jsonb_build_object('aiCalls',0,'literalVariants',1),original.actor_id);
 perform public.complete_agent_job(b.id,b.id);
 perform public.qa_s28g_reconcile(p);
 if not exists(select from public.agent_source_change_events where id=ev and consumed_by_job_id=b.id and handoff_status='CONSUMED')
 then raise exception 'TEST_COMMITTED_BRAND_NOT_CONSUMED';end if;
 select * into strict child from public.agent_jobs where input->>'sourceBrandJobId'=b.id::text and job_type='MMV_DISCOVERY';
 if not public.qa_s28g_job_allowed(p,child) then raise exception 'TEST_MMV_HANDOFF_NOT_ELIGIBLE';end if;
 perform public.qa_s28g_reconcile(p);
 if (select count(*) from public.agent_jobs where input->>'sourceBrandJobId'=b.id::text)<>1 then raise exception 'TEST_DUPLICATE_MMV_JOB';end if;
 select jsonb_agg(to_jsonb(r) order by id) into after_reserves from public.agent_spend_reservations r;
 if after_reserves is distinct from before_reserves then raise exception 'TEST_FINANCIAL_RESERVES_CHANGED';end if;
end $test$;
select 'SIMULATED: relevance/editorial/unknown/policy/resume/Brand-MMV/idempotency/concurrency/lease/budget PASS; all writes ROLLED BACK' result;
rollback;
