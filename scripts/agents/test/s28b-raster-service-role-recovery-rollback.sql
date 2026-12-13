begin;
set local statement_timeout='20s';
do $batch$
declare p public.qa_execution_policy_revisions;e jsonb;w jsonb;manifest jsonb;receipt jsonb;
 entries jsonb:='[]';approval uuid:=gen_random_uuid();v bigint;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5
   or p.global_slots<>1 or p.brand_slots<>1 or exists(select from public.qa_budget_policy where enabled)
 then raise exception 'RASTER_BATCH_PREFLIGHT_CHANGED';end if;
 for e in select value from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') loop
   if e->>'agent'<>'SPEC_INTELLIGENCE' or e#>>'{target,productId}' not in ('1240','1241')
   then raise exception 'RASTER_BATCH_SCOPE_INVALID';end if;
   manifest:=public.qa_s28b_jeep_raster_manifest((e#>>'{target,productId}')::integer);
   w:=(e->>'wire')::jsonb||jsonb_build_object('extractionRevision','JEEP_RASTER_V1','rasterClaimsHash',manifest->>'hash');
   receipt:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE','Jeep',e->'target',null);
   entries:=entries||jsonb_build_array(e||jsonb_build_object('wire',w::text,'hash',encode(sha256(convert_to(w::text,'UTF8')),'hex'),'evidenceVersion',receipt->>'evidenceVersion'));
 end loop;
 if jsonb_array_length(entries)<>2 then raise exception 'RASTER_BATCH_TWO_SCOPES_REQUIRED';end if;
 v:=public.qa_s28_authorize_fipe_batch(p.version,p.actor_id,approval,entries,
   'Sprint28B authorized full verified raster extraction 1240/1241; zero provider and USD; existing queue; preserve reviews; close and pause');
end $batch$;
set local role service_role;
do $test$
declare j public.agent_jobs;result jsonb;n int;
begin
 select * into j from public.claim_next_agent_job();
 if j.id is null or j.input#>>'{s28Planner,canonicalRecovery}'<>'true' then raise exception 'TEST_NO_CACHED_RECOVERY';end if;
 if (select count(*) from public.agent_jobs where status in ('QUEUED','RUNNING'))<>1 then raise exception 'TEST_RECOVERY_CONCURRENCY';end if;
 result:=public.qa_s28b_reconcile_spec_document(j.id);
 if (result->>'applied')::integer<>42 then raise exception 'TEST_REAL_ROLE_APPLICATION: %',result;end if;
 select count(*) into n from public.product_specs where product_id=1240;
 if public.qa_s28b_reconcile_spec_document(j.id)<>result or (select count(*) from public.product_specs where product_id=1240)<>n then raise exception 'TEST_REAL_ROLE_IDEMPOTENCY';end if;
 perform public.qa_s28b_refresh_spec_coverage(1240,j.id);
end $test$;
select 'SERVICE_ROLE_RECOVERS_SAME_RUN_42_VALUES_NO_REEXTRACTION_ONE_SLOT_IDEMPOTENT' as result;
rollback;
