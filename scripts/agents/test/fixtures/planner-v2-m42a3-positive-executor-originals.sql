-- Actual QA definitions captured read-only for executor compatibility audit.
CREATE OR REPLACE FUNCTION public.qa_s28h_apply(p qa_execution_policy_revisions, pr products, stage text, panel jsonb, k text, quote jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs; rid uuid:=gen_random_uuid(); result jsonb;
begin
 perform 1 from public.qa_budget_policy where singleton for update nowait;
 if p.version is distinct from (select max(version) from public.qa_execution_policy_revisions)
 then raise exception 'STALE_POLICY';end if;
 
 if not exists(select from public.profiles where id=p.actor_id and status='active' and lower(role::text) in ('admin','master'))
 then raise exception 'COST_POLICY_ACTOR_DENIED';end if;
 perform 1 from public.products product where product.id=pr.id and product=pr for update nowait;
 if not found then raise exception 'STALE_PRODUCT'; end if;
 insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
 values(stage,'QUEUED','BR',pr.brand,jsonb_build_object('provider','official-panel','productId',pr.id::text,
 'mmvId',pr.mmv_id,'modelYear',pr.model_year,'snapshotId',panel->>'id','s28Planner',jsonb_build_object(
 'origin','S28B_BRAND_PLANNER','reason','HOURLY_CATALOG_GAP','policyRevision',p.version,
 'evidenceVersion',k,'maximumProviderCalls',0,'maximumUsd',0,'target',jsonb_build_object(
 'mmvId',pr.mmv_id,'modelYear',pr.model_year,'productId',pr.id::text))),p.actor_id) returning * into j;
 update public.agent_jobs set status='RUNNING',claimed_at=now() where id=j.id;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
 started_at,completed_at,input,summary,created_by)
 values(rid,stage,'COMPLETED','BR',pr.brand,'official-panel','OFFICIAL_VERSION_FEATURES','28H.1',
 now(),now(),j.input||jsonb_build_object('jobId',j.id),'{}',j.created_by);
 if stage='SPEC_INTELLIGENCE' then result:=public.qa_s28h_record_specs(pr,panel,rid);
 else result:=public.qa_s28h_record_price(pr,panel,rid,quote); end if;
 result:=result||jsonb_build_object('job',j.id,'run',rid,'source',panel->>'source_url',
   'snapshot',panel->>'id','locator',panel#>>'{v,locator}','aiCalls',0,'costUsd',0,'humanDecision',false);
 update public.agent_runs set summary=result where id=rid;
 perform public.complete_agent_job(j.id,rid);
 return result;
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_request_watcher_version_sources(p_revision uuid, p_urls jsonb, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare p public.qa_execution_policy_revisions;j public.agent_jobs;v_brand text;v_model text;scope text;urls jsonb;
begin
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active') then raise exception 'WATCHER_ADMIN_REQUIRED';end if;
 if jsonb_typeof(p_urls) is distinct from 'array' or jsonb_array_length(p_urls) not between 1 and 2 then raise exception 'WATCHER_SOURCES_INVALID';end if;
 select e->>'brand',e->>'model' into strict v_brand,v_model from public.watcher_ai_revision_jobs w cross join lateral jsonb_array_elements(w.events) e
 where w.revision_id=p_revision and w.state='COMPLETED' and e->>'category'='NEW_VERSION' and e->>'market'='BR'
 order by e->>'brand',e->>'model' limit 1;
 select jsonb_agg(value order by value) into urls from (select distinct value from jsonb_array_elements_text(p_urls)) u;
 if exists(select from jsonb_array_elements_text(urls) u where not exists(select from public.brand_connectors c
  join public.brand_connector_targets t on t.id=c.target_id where c.status='ACTIVE' and t.enabled and t.market='BR'
  and public.qa_s28f_key(t.brand)=public.qa_s28f_key(v_brand) and public.qa_official_version_source_allowed(c.source_entries,u)))
 then raise exception 'WATCHER_OFFICIAL_SOURCE_REQUIRED';end if;
 scope:=md5(jsonb_build_array(p_revision,v_brand,urls)::text);
 perform pg_advisory_xact_lock(hashtextextended('watcher-official-source:'||scope,0));
 select * into j from public.agent_jobs where input->>'watcherSourceKey'=scope order by created_at limit 1;
 if found then return jsonb_build_object('jobId',j.id,'status',j.status,'deduplicated',true);end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 perform set_config('lock_timeout','2s',true);perform 1 from public.qa_budget_policy where singleton for update;
 j:=public.enqueue_source_monitor_job(v_brand,p_actor);
 update public.agent_jobs set input=input||jsonb_build_object('sourceMonitorUrls',urls,'watcherRevisionId',p_revision,
  'watcherSourceKey',scope,'watcherVersionLead',jsonb_build_object('model',v_model,'officialSourceOperator',p_actor),
  's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','priority','P1','policyRevision',p.version,
   'reason','WATCHER_NEW_OFFICIAL_SOURCE_EVIDENCE','maximumProviderCalls',0,'maximumUsd',0)) where id=j.id;
 return jsonb_build_object('jobId',j.id,'status','QUEUED','deduplicated',false);
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_runtime_spec_context(p_job uuid, p_claimed timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs;rid uuid;begin
 perform public.qa_runtime_assert_claim(p_job,p_claimed);
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed and status='RUNNING' for update;
 if j.job_type<>'SPEC_INTELLIGENCE' or j.input->>'provider'<>'runtime-spec-source' then raise exception 'SPEC_RUNTIME_SCOPE_INVALID';end if;
 rid:=(j.input->>'runtimeSpecRunId')::uuid;
 if rid is null then
  rid:=gen_random_uuid();
  insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,input,summary,created_by)
  values(rid,'SPEC_INTELLIGENCE','RUNNING','BR',j.brand,'verified-source','SUPERVISED_SOURCE_INVESTIGATION','RUNTIME_SPEC_V1',
   clock_timestamp(),j.input||jsonb_build_object('jobId',j.id),'{}',j.created_by);
  update public.agent_jobs set input=input||jsonb_build_object('runtimeSpecRunId',rid) where id=j.id;
 end if;
 return jsonb_build_object('runId',rid,'brand',j.brand);
end ;
end;$function$


