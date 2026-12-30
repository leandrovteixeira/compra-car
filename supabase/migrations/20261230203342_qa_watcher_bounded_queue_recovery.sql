CREATE OR REPLACE FUNCTION public.qa_s28_flight_poll()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; failure_state text; failure_context text; failure_stage text;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 perform public.qa_s28_flight_finish(j.id,j.claimed_at,null) from public.agent_jobs j
 where j.status='RUNNING' and j.input->>'provider'='flight-paid' and j.claimed_at<now()-interval '5 minutes';
 perform public.qa_runtime_recover_stale();
 perform public.qa_autonomy_reconcile_one();
 -- Intake owns the next free slot while authorized RSS windows are pending.
 if public.qa_watcher_schedule_contract()->>'allowed'='true'
  and exists(select from public.watcher_schedule_jobs where status in('QUEUED','RUNNING')) then return;end if;
 return query select * from public.claim_next_agent_job();
 if found or not exists(select from public.qa_budget_policy where singleton and enabled) then return;end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 perform public.qa_s28_paid_plan(p);
 -- Do not run the complete planner twice inside the 8s Data API deadline.
 -- Newly queued work uses the unchanged claim/preflight on the next poll.
exception when query_canceled or others then
 get stacked diagnostics failure_state=returned_sqlstate,failure_context=pg_exception_context;
 failure_stage:=case
  when failure_context like '%qa_s28b_replan_fingerprint%' then 'REPLAN_FINGERPRINT'
  when failure_context like '%qa_s28b_reassess_completed_job%' then 'REPLAN_REASSESS'
  when failure_context like '%qa_s28k_fipe_years%' or failure_context like '%qa_s28k_dependencies%' then 'FIPE_MY'
  when failure_context like '%qa_s28b_fipe_proposal%' then 'FIPE_PROPOSAL'
  when failure_context like '%qa_s28_paid_plan%' then 'PAID_PREFLIGHT'
  when failure_context like '%qa_s28g_reconcile%' then 'SOURCE_HANDOFF'
  when failure_context like '%claim_next_agent_job%' then 'PLANNER_CLAIM'
  else 'FLIGHT_POLL' end;
 raise log 'QA_PLANNER_POLL_FAILED sqlstate=% stage=%',failure_state,failure_stage;
 raise exception using errcode=failure_state,
  message=case when failure_state='57014' then 'canceling statement due to statement timeout'
   else 'QA_PLANNER_POLL_FAILED' end,
  detail=format('sqlstate=%s stage=%s',failure_state,failure_stage);
end $function$
;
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
  select jsonb_agg(q.url order by q.priority,q.url) into urls from (
   select source->>'url' url,min(case
    when position(replace(lower(lead.model),' ','-') in lower(source->>'url'))>0 then 0
    when source->>'type'='MEDIA_CENTER' then 1 else 2 end) priority
   from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
   cross join lateral jsonb_array_elements(c.source_entries) source
   where c.status='ACTIVE' and t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(lead.brand)
    and source->>'type' in('MODEL_PAGE','MEDIA_CENTER')
   group by source->>'url' order by priority,url limit 3
  ) q;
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
CREATE OR REPLACE FUNCTION public.qa_s28i_finance(p qa_execution_policy_revisions, b text, usd numeric, held boolean, a text, bytes integer)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare why text;k text;begin
 if a='WATCHER' then p:=public.qa_watcher_execution_policy(p);end if;
 why:=public.qa_price_prev_qa_s28i_finance(p,b,usd,held,a,bytes);
 if why<>'ELIGIBLE' or a not in('PRICE_INTELLIGENCE','WATCHER') or held then return why;end if;
 k:=concat('qa:BR:',b,':',a);
 if exists(select from public.agent_spend_budgets where budget_key=k)
  and public.qa_s28_key_available(k)<usd then return 'AGENT_BUDGET_LIMIT';end if;
 return why;
end $function$
;
