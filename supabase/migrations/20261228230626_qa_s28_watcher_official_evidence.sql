-- Explicitly supplied official URLs are leads, validated again by the source monitor.
create function public.qa_request_watcher_version_sources(p_revision uuid,p_urls jsonb,p_actor uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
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
end $$;
revoke all on function public.qa_request_watcher_version_sources(uuid,jsonb,uuid) from public,anon,authenticated;
grant execute on function public.qa_request_watcher_version_sources(uuid,jsonb,uuid) to service_role;

