-- A secondary NEW_VERSION event is a lead for an approved official read only.
-- Existing semantic Brand -> MMV review/apply handles verified literal versions.
create function public.qa_watcher_version_handoff(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare lead record;j public.agent_jobs;urls jsonb;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 if p.paused or p.mode not in('SUPERVISED','AUTONOMOUS') or p.actor_id is null
 or not public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY')
 or not public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR') then return;end if;
 begin
  perform 1 from public.qa_budget_policy where singleton for update nowait;
 exception when lock_not_available then return;
 end;
 for lead in select w.revision_id,e->>'brand' brand,min(e->>'model') model
  from public.watcher_ai_revision_jobs w cross join lateral jsonb_array_elements(w.events) e
  where w.state='COMPLETED' and e->>'category'='NEW_VERSION' and e->>'market'='BR'
   and nullif(btrim(e->>'brand'),'') is not null and nullif(btrim(e->>'model'),'') is not null
   and exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(e->>'brand')
     and exists(select from jsonb_array_elements(c.source_entries) source where source->>'type' in('MODEL_PAGE','MEDIA_CENTER')))
   and public.qa_s28_brand_policy_reason(p,e->>'brand','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and not exists(select from public.agent_jobs active where active.job_type='SOURCE_MONITOR'
    and active.status in('QUEUED','RUNNING') and public.qa_s28f_key(active.brand)=public.qa_s28f_key(e->>'brand'))
   and not exists(select from public.agent_jobs prior where prior.input->>'watcherRevisionId'=w.revision_id::text
    and public.qa_s28f_key(prior.brand)=public.qa_s28f_key(e->>'brand'))
  group by w.revision_id,e->>'brand' order by w.revision_id limit 1
 loop
  select jsonb_agg(source->>'url' order by source->>'url') into urls
  from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
  cross join lateral jsonb_array_elements(c.source_entries) source
  where c.status='ACTIVE' and t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(lead.brand)
   and source->>'type' in('MODEL_PAGE','MEDIA_CENTER');
  if urls is null then continue;end if;
  j:=public.enqueue_source_monitor_job(lead.brand,p.actor_id);
  update public.agent_jobs set input=input||jsonb_build_object('sourceMonitorUrls',urls,
    'watcherRevisionId',lead.revision_id,'watcherVersionLead',jsonb_build_object('model',lead.model,'requiresOfficialEvidence',true),
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','priority','P2','policyRevision',p.version,
     'reason','WATCHER_NEW_VERSION_OFFICIAL_RECHECK','maximumProviderCalls',0,'maximumUsd',0))
   where id=j.id;
 end loop;
end $$;

-- Linked articles stay below an already-approved official media root. No hosts,
-- connector activation, external URLs or arbitrary operator URLs are admitted.
create function public.qa_official_version_source_allowed(entries jsonb,url text)
returns boolean language sql immutable set search_path='' as $$
 select coalesce(exists(select from jsonb_array_elements(entries) entry where entry->>'url'=url or
  (entry->>'type'='MEDIA_CENTER' and entry->>'url' like 'https://%'
   and starts_with(url,rtrim(entry->>'url','/')||'/news/')
   and substring(url from length(rtrim(entry->>'url','/'))+1)~'^/news/[a-zA-Z0-9_/-]+$')),false)
$$;
revoke all on function public.qa_official_version_source_allowed(jsonb,text) from public,anon,authenticated;
grant execute on function public.qa_official_version_source_allowed(jsonb,text) to service_role;
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.qa_s28g_job_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 anchor:='exists(select from jsonb_array_elements(c.source_entries) entry where entry->>''url''=e.source_url)';
 if strpos(src,anchor)=0 then raise exception 'WATCHER_OFFICIAL_GUARD_DRIFT';end if;
 execute replace(src,anchor,'public.qa_official_version_source_allowed(c.source_entries,e.source_url)');
 src:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
 anchor:='exists(select from jsonb_array_elements(c.source_entries) source where source->>''url''=e.source_url)';
 if strpos(src,anchor)=0 then raise exception 'WATCHER_OFFICIAL_RECONCILE_DRIFT';end if;
 execute replace(src,anchor,'public.qa_official_version_source_allowed(c.source_entries,e.source_url)');
end $$;
revoke all on function public.qa_watcher_version_handoff(public.qa_execution_policy_revisions) from public,anon,authenticated;
grant execute on function public.qa_watcher_version_handoff(public.qa_execution_policy_revisions) to service_role;
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 anchor:='perform public.qa_s28g_reconcile(p);';
 if strpos(src,anchor)=0 then raise exception 'WATCHER_PLANNER_DRIFT';end if;
 execute replace(src,anchor,anchor||E'\n  perform public.qa_watcher_version_handoff(p);');
end $$;
