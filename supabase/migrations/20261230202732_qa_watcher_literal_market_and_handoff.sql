CREATE OR REPLACE FUNCTION public.qa_watcher_apply_flight(j agent_jobs, rid uuid, assessment text, i integer, o integer, cost numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jsonb;e jsonb;v_events jsonb:='[]';rejected integer:=0;valid boolean;v text;rev uuid:=(j.input->>'watcherRevisionId')::uuid;
begin
 c:=public.qa_watcher_flight_candidate(rev,j.brand);
 if c is null or c->>'hash'<>j.input->>'hash' then raise exception 'WATCHER_SOURCE_CHANGED';end if;
 if jsonb_typeof(assessment::jsonb->'events') is distinct from 'array'
 or jsonb_array_length(assessment::jsonb->'events')>3 then raise exception 'WATCHER_EVENTS_INVALID';end if;
 for e in select value from jsonb_array_elements(assessment::jsonb->'events') loop
  valid:=jsonb_typeof(e)='object' and e->>'category' in('NEW_MODEL','NEW_VERSION','MODEL_YEAR','POWERTRAIN','FACELIFT','MSRP','PROMOTION','MARKET_ENTRY','INDUSTRIAL','CORPORATE','EDUCATIONAL','OTHER')
   and jsonb_typeof(e->'uncertain')='boolean' and e->>'market' in('BR','FOREIGN','UNKNOWN')
   and length(e->>'evidence') between 10 and 1000 and position(e->>'evidence' in c->>'sourceText')>0;
  foreach v in array array['brand','model','version'] loop
   valid:=coalesce(valid,false) and (e->v='null'::jsonb or (jsonb_typeof(e->v)='string' and length(btrim(e->>v)) between 1 and 200
    and position(lower(e->>v) in lower(c->>'sourceText'))>0));
  end loop;
  if e->>'brand' is not null then valid:=valid and c->'brands' ? public.qa_s28f_key(e->>'brand');end if;
  if e->>'market'='BR' and c->>'sourceText' !~* '(^|[^[:alpha:]])(brasil|brazil|brasileir[oa]s?)([^[:alpha:]]|$)' then
   e:=e||'{"market":"UNKNOWN","uncertain":true}'::jsonb;
  end if;
  if coalesce(valid,false) then v_events:=v_events||jsonb_build_array(jsonb_build_object(
   'category',e->'category','brand',e->'brand','model',e->'model','version',e->'version',
   'market',e->'market','evidence',e->'evidence','uncertain',e->'uncertain'));else rejected:=rejected+1;end if;
 end loop;
 update public.watcher_ai_revision_jobs set state='COMPLETED',finished_at=now(),events=v_events,launches='[]',
  rejected_claims=rejected,input_tokens=i,output_tokens=o,estimated_cost_usd=cost
 where revision_id=rev and worker_job_id=j.id and state='RUNNING';
 if not found then raise exception 'WATCHER_ANALYSIS_CLAIM_CHANGED';end if;
 update public.qa_watcher_flight_state set state='COMPLETED',reason=case when jsonb_array_length(v_events)>0 then 'VERIFIED_LITERAL_EVENTS' else 'VERIFIED_NO_ACTIONABLE_EVENT' end,
  recovery='NEW_SOURCE_REVISION_ONLY',retry_at=null,checked_at=now(),details=details||jsonb_build_object('runId',rid,
  'events',jsonb_array_length(v_events),'rejectedClaims',rejected,'actualUsd',cost) where revision_id=rev;
 return jsonb_build_object('state',case when jsonb_array_length(v_events)>0 then 'VERIFIED_LITERAL_EVENTS' else 'VERIFIED_NO_ACTIONABLE_EVENT' end,
  'watcherRevisionId',rev,'events',jsonb_array_length(v_events),'rejectedClaims',rejected,'canonicalUpdates',0);
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_watcher_version_handoff(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare lead record;j public.agent_jobs;urls jsonb;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 if p.paused or p.mode not in('SUPERVISED','AUTONOMOUS') or p.actor_id is null
 or not public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY')
 or not public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR') then return;end if;
 if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 begin
  perform 1 from public.qa_budget_policy where singleton for update nowait;
 exception when lock_not_available then return;
 end;
 for lead in select w.revision_id,e->>'brand' brand,min(e->>'model') model
  from public.watcher_ai_revision_jobs w cross join lateral jsonb_array_elements(w.events) e
  where w.state='COMPLETED' and e->>'category' in('NEW_MODEL','NEW_VERSION','MARKET_ENTRY') and e->>'uncertain'='false' and e->>'market'='BR'
   and nullif(btrim(e->>'brand'),'') is not null and nullif(btrim(e->>'model'),'') is not null
   and exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(e->>'brand')
     and exists(select from jsonb_array_elements(c.source_entries) source where source->>'type' in('MODEL_PAGE','MEDIA_CENTER')))
   and public.qa_s28_brand_policy_reason(p,e->>'brand','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and not exists(select from public.agent_jobs active where active.job_type='SOURCE_MONITOR'
    and active.status in('QUEUED','RUNNING') and public.qa_s28f_key(active.brand)=public.qa_s28f_key(e->>'brand'))
   and not exists(select from public.agent_jobs prior where prior.job_type='SOURCE_MONITOR' and prior.input->>'watcherRevisionId'=w.revision_id::text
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
     'reason','WATCHER_COMMERCIAL_LEAD_OFFICIAL_RECHECK','maximumProviderCalls',0,'maximumUsd',0))
   where id=j.id;
 end loop;
end $function$
;
