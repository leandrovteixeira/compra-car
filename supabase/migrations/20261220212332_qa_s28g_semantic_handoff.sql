-- QA only. Add evidence/destinations to existing records; no new queue or policy.
do $$ begin
 if not exists(select from public.qa_execution_policy_revisions) then raise exception 'QA_POLICY_REQUIRED'; end if;
end $$;
alter table public.agent_source_snapshots add column semantic_document jsonb;
alter table public.agent_source_snapshots add constraint source_semantic_document_bounded check (
 semantic_document is null or (jsonb_typeof(semantic_document)='object'
 and semantic_document->>'revision'='28G.1'
 and length(semantic_document->>'text') between 1 and 300000
 and semantic_document->>'fingerprint' ~ '^[0-9a-f]{64}$'
 and jsonb_typeof(semantic_document->'vehicles')='array'));
alter table public.agent_source_change_events
 add column semantic_state text not null default 'UNCLASSIFIED'
  check(semantic_state in ('UNCLASSIFIED','BASELINE','RELEVANT','IRRELEVANT','UNKNOWN')),
 add column semantic_reason text,
 add column handoff_status text not null default 'WAITING',
 add column handoff_reason text,
 add column handoff_job_id uuid references public.agent_jobs(id),
 add column handoff_history jsonb not null default '[]'::jsonb;
create index source_semantic_pending on public.agent_source_change_events(brand,detected_at)
 where consumed_by_job_id is null and confirmation_status='CONFIRMED';

create function public.qa_s28g_event_audit() returns trigger language plpgsql set search_path='' as $$
begin
 if tg_op='INSERT' or (new.semantic_state,new.semantic_reason,new.handoff_status,new.handoff_reason,new.handoff_job_id,new.consumed_by_job_id)
  is distinct from (old.semantic_state,old.semantic_reason,old.handoff_status,old.handoff_reason,old.handoff_job_id,old.consumed_by_job_id) then
 new.handoff_history:=coalesce(case when tg_op='UPDATE' then old.handoff_history else '[]'::jsonb end,'[]'::jsonb)||
  jsonb_build_array(jsonb_build_object('at',now(),'semanticState',new.semantic_state,'semanticReason',new.semantic_reason,
   'destination',new.handoff_status,'reason',new.handoff_reason,'jobId',new.handoff_job_id,'consumedBy',new.consumed_by_job_id));
 end if;
 return new;
end $$;
create trigger source_semantic_audit before insert or update on public.agent_source_change_events
 for each row execute function public.qa_s28g_event_audit();

create function public.qa_s28g_has_new_year(mid uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select from jsonb_array_elements(public.qa_s28b_my_reuse_snapshot(mid)->'sources') s
  where s#>>'{candidate,modelYear}' ~ '^20[0-9]{2}$' and not exists(select from public.catalog_mmv_model_years y
   where y.mmv_id=mid and y.status='ACTIVE' and y.model_year=(s#>>'{candidate,modelYear}')::int))
$$;

create function public.qa_s28g_job_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select coalesce(j.market='BR' and j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY')
 and j.input->>'provider'='semantic-evidence' and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
 and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 and public.qa_s28_agent_enabled(p.profiles,j.job_type) and public.qa_s28e_open(p,j)
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_spend_reservations where job_id=j.id)
 and not exists(select from public.agent_jobs x where x.status='RUNNING' and x.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')
 and exists(select from public.agent_source_change_events e
 join public.agent_source_snapshots s on s.id=e.current_snapshot_id and s.market=e.market and s.brand=e.brand and s.source_url=e.source_url
 join public.brand_connector_targets t on upper(btrim(t.brand))=upper(btrim(e.brand)) and t.market=e.market and t.enabled
 join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
 where e.id::text=j.input->>'sourceEventId' and e.market=j.market and upper(btrim(e.brand))=upper(btrim(j.brand))
 and e.confirmation_status='CONFIRMED' and e.semantic_state='RELEVANT'
 and s.semantic_document->>'revision'='28G.1' and jsonb_array_length(s.semantic_document->'vehicles')>0
 and s.semantic_document->>'fingerprint'=j.input#>>'{s28Planner,evidenceVersion}'
 and exists(select from jsonb_array_elements(c.source_entries) entry where entry->>'url'=e.source_url)
 and case j.job_type when 'BRAND_CONNECTOR' then (e.handoff_job_id=j.id or (j.status='QUEUED' and e.handoff_job_id is null))
 else exists(select from public.agent_jobs parent join public.agent_runs r on r.id=parent.run_id
  where parent.id::text=j.input->>'sourceBrandJobId' and parent.id=e.handoff_job_id and parent.status='COMPLETED'
   and parent.job_type='BRAND_CONNECTOR' and parent.market=j.market and parent.brand=j.brand
   and parent.input->>'provider'='semantic-evidence' and r.status='COMPLETED'
   and r.input->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}' and r.summary->>'aiCalls'='0') end),false)
$$;

create function public.qa_s28g_context(p_job uuid,p_claimed timestamptz) returns jsonb
language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;p public.qa_execution_policy_revisions;doc jsonb;
begin
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if not public.qa_s28g_job_allowed(p,j) then raise exception 'SEMANTIC_JOB_SCOPE_BLOCKED';end if;
 select jsonb_build_object('eventId',e.id,'sourceUrl',e.source_url,'sourceType',e.source_type,'snapshotId',s.id,
  'contentSha256',s.content_sha256,'observedAt',s.observed_at,'document',s.semantic_document) into doc
 from public.agent_source_change_events e join public.agent_source_snapshots s on s.id=e.current_snapshot_id
 where e.id::text=j.input->>'sourceEventId';
 return jsonb_build_object('job',to_jsonb(j),'evidence',doc);
end $$;

create function public.qa_s28g_reconcile(p public.qa_execution_policy_revisions) returns void
language plpgsql set search_path='' as $$
declare e record; parent record; existing public.agent_jobs; created public.agent_jobs; connector record; block text;
begin
 -- Resume interrupted deterministic work with the same input/job ID after policy allows it.
 if not exists(select from public.agent_jobs where status='RUNNING') then
  for existing in select * from public.agent_jobs where status='FAILED'
   and error->>'code' in ('SEMANTIC_INTERRUPTED','SOURCE_MONITOR_INTERRUPTED') order by created_at limit 20 loop
   if public.qa_s28_job_start_allowed(p,existing) and public.qa_s28e_open(p,existing) then
    update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null where id=existing.id;
   end if;
  end loop;
 end if;
 -- An operator-enabled brand gets one natural initial read. No schedule/policy mutation.
 if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
 and not exists(select from public.agent_jobs where status='RUNNING') then
  for connector in select t.brand,c.id,c.fingerprint from public.brand_connector_targets t
   join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
   where t.market='BR' and t.enabled
   and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true'
   and not exists(select from public.agent_jobs j where upper(btrim(j.brand))=upper(btrim(t.brand)) and j.job_type='SOURCE_MONITOR')
   order by t.brand limit 1 loop
   created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
   update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
    'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'bootstrap',true)) where id=created.id;
  end loop;
 end if;
 for e in select ev.*,s.semantic_document from public.agent_source_change_events ev
  join public.agent_source_snapshots s on s.id=ev.current_snapshot_id
  where ev.confirmation_status='CONFIRMED' and ev.consumed_by_job_id is null
   and ev.handoff_status not in ('BASELINE','DISCARDED','EQUIVALENT')
   order by case ev.handoff_status when 'WAITING' then 0 when 'FORWARDED' then 1 else 2 end,ev.detected_at,ev.id limit 100
 loop
  if e.semantic_state='UNCLASSIFIED' then
   update public.agent_source_change_events set semantic_state=case when change_type='FIRST_OBSERVATION' then 'BASELINE' else 'UNKNOWN' end,
    semantic_reason=case when change_type='FIRST_OBSERVATION' then 'HISTORICAL_FIRST_OBSERVATION_BASELINE' else 'HISTORICAL_CONTENT_UNAVAILABLE' end where id=e.id;
   e.semantic_state:=case when e.change_type='FIRST_OBSERVATION' then 'BASELINE' else 'UNKNOWN' end;
  end if;
  block:=null;
  if e.semantic_state='BASELINE' then block:='BASELINE';
  elsif e.semantic_state='IRRELEVANT' then block:='DISCARDED';
  elsif e.semantic_state<>'RELEVANT' or e.semantic_document is null then block:='BLOCKED_EVIDENCE';
  elsif jsonb_array_length(e.semantic_document->'vehicles')=0 then block:='BLOCKED_IDENTITY_DEPENDENCY';
  elsif not exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where t.enabled and t.market=e.market and upper(btrim(t.brand))=upper(btrim(e.brand)) and c.status='ACTIVE'
     and exists(select from jsonb_array_elements(c.source_entries) source where source->>'url'=e.source_url)) then block:='BLOCKED_OFFICIAL_SOURCE';
  else
   block:=public.qa_s28_brand_policy_reason(p,e.brand,'BRAND_CONNECTOR',false);
   if block='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' and public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR')
    and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true' and not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
   then block:=null;else block:='BLOCKED_POLICY:'||coalesce(block,'AGENT_DISABLED');end if;
  end if;
  if block is not null then
   update public.agent_source_change_events set handoff_status=split_part(block,':',1),handoff_reason=block where id=e.id
    and (handoff_status,handoff_reason) is distinct from (split_part(block,':',1),block);
   continue;
  end if;
  select * into existing from public.agent_jobs j where j.job_type='BRAND_CONNECTOR'
   and j.market=e.market and upper(btrim(j.brand))=upper(btrim(e.brand)) and j.input->>'provider'='semantic-evidence'
   and j.input#>>'{s28Planner,evidenceVersion}'=e.semantic_document->>'fingerprint' order by j.created_at limit 1;
  if found then
   update public.agent_source_change_events set handoff_job_id=existing.id,
    handoff_status=case when existing.status='COMPLETED' then 'CONSUMED' when existing.status='FAILED' then 'BLOCKED_TECHNICAL' else 'FORWARDED' end,
    handoff_reason=case when existing.status='COMPLETED' then 'BRAND_EVIDENCE_VERIFIED' when existing.status='FAILED' then 'BRAND_JOB_FAILED' else 'BRAND_JOB_PENDING' end,
    consumed_by_job_id=case when existing.status='COMPLETED' and existing.run_id is not null then existing.id else null end where id=e.id
    and (handoff_job_id,handoff_status,consumed_by_job_id) is distinct from (existing.id,
      case when existing.status='COMPLETED' then 'CONSUMED' when existing.status='FAILED' then 'BLOCKED_TECHNICAL' else 'FORWARDED' end,
      case when existing.status='COMPLETED' and existing.run_id is not null then existing.id else null end);
   continue;
  end if;
  if exists(select from public.agent_jobs j where j.status in ('QUEUED','RUNNING') and j.job_type='BRAND_CONNECTOR' and upper(btrim(j.brand))=upper(btrim(e.brand))) then continue;end if;
  if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input) values('BRAND_CONNECTOR','QUEUED',e.market,e.brand,p.actor_id,
   jsonb_build_object('provider','semantic-evidence','sourceEventId',e.id,'s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','SOURCE_SEMANTIC_HANDOFF','evidenceVersion',e.semantic_document->>'fingerprint',
    'policyRevision',p.version,'priority','P2','maximumProviderCalls',0,'maximumUsd',0))) returning * into created;
  update public.agent_source_change_events set handoff_job_id=created.id,handoff_status='FORWARDED',handoff_reason='BRAND_JOB_PENDING' where id=e.id;
 end loop;
 -- A Brand receipt is consumed by MMV only after successful deterministic verification.
 for parent in select j.* from public.agent_jobs j where j.job_type='BRAND_CONNECTOR' and j.status='COMPLETED'
  and j.input->>'provider'='semantic-evidence' and j.run_id is not null
  and not exists(select from public.agent_jobs next where next.job_type='MMV_DISCOVERY'
   and next.input->>'sourceBrandJobId'=j.id::text) order by j.completed_at limit 20 loop
  if public.qa_s28_brand_policy_reason(p,parent.brand,'MMV_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   or not public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY') or p.profiles#>>'{agentSchedules,MMV_DISCOVERY,autoRun}' is distinct from 'true'
   or p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') then continue;end if;
  if exists(select from public.agent_jobs j where j.job_type='MMV_DISCOVERY' and upper(btrim(j.brand))=upper(btrim(parent.brand)) and j.status in ('QUEUED','RUNNING')) then continue;end if;
  if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input) values('MMV_DISCOVERY','QUEUED',parent.market,parent.brand,p.actor_id,
   jsonb_build_object('provider','semantic-evidence','sourceEventId',parent.input->>'sourceEventId','sourceBrandJobId',parent.id,
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason','VERIFIED_SEMANTIC_BRAND_HANDOFF',
     'evidenceVersion',parent.input#>>'{s28Planner,evidenceVersion}','policyRevision',p.version,'priority','P1','maximumProviderCalls',0,'maximumUsd',0)));
 end loop;
end $$;

-- Extend the existing dispatcher surgically; refuse unexpected deployed definitions.
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 execute replace(original,'public.qa_s28_job_start_allowed(','public.qa_s28g_previous_job_start_allowed(');
 execute $sql$create or replace function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
  returns boolean language sql stable set search_path='' as $body$
  select case when j.input->>'provider'='semantic-evidence' then public.qa_s28g_job_allowed(p,j)
   else public.qa_s28g_previous_job_start_allowed(p,j) end $body$ $sql$;
 original:=pg_get_functiondef('public.qa_s28b_fipe_proposal(uuid)'::regprocedure);
 modified:=replace(original,'''eligibility'',e.eligibility','''eligibility'',case when e.eligibility=''HAS_CANONICAL_MY'' and (not exists(select from public.catalog_mmv_fipe_mappings map where map.mmv_id=m.id and map.status=''CONFIRMED'') or public.qa_s28g_has_new_year(m.id)) then ''ELIGIBLE'' else e.eligibility end');
 if modified=original then raise exception 'FIPE_PROPOSAL_DEFINITION_CHANGED';end if; execute modified;
 original:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 modified:=replace(original,'  -- A running job owns the single slot.','  perform public.qa_s28g_reconcile(p);'||chr(10)||'  -- A running job owns the single slot.');
 if modified=original then raise exception 'CLAIM_DEFINITION_CHANGED';end if;
 modified:=replace(modified,'and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=cm.id)',
  'and (not exists(select from public.catalog_mmv_model_years y where y.mmv_id=cm.id) or not exists(select from public.catalog_mmv_fipe_mappings map where map.mmv_id=cm.id and map.status=''CONFIRMED'') or public.qa_s28g_has_new_year(cm.id))');
 execute modified;
 original:=pg_get_functiondef('public.qa_s28b_my_reuse_snapshot(uuid)'::regprocedure);
 modified:=replace(original,'r.provider=''classified-sources''','r.provider in (''classified-sources'',''semantic-evidence'')');
 if modified=original then raise exception 'MY_REUSE_DEFINITION_CHANGED';end if;execute modified;
 original:=pg_get_functiondef('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure);
 modified:=replace(original,'eligible:=receipt is not null and canonical->>''eligibility''=''ELIGIBLE'' and canonical->>''reviewBlocked''=''false'';',
  'eligible:=receipt is not null and canonical->>''eligibility''=''ELIGIBLE'' and canonical->>''reviewBlocked''=''false'' and (not exists(select from public.catalog_mmv_model_years y where y.mmv_id=mmv and y.status=''ACTIVE'') or public.qa_s28g_has_new_year(mmv));');
 if modified=original then raise exception 'MY_PROPOSAL_DEFINITION_CHANGED';end if;execute modified;
 original:=pg_get_functiondef('public.qa_s28e_recover_brand(timestamptz)'::regprocedure);
 modified:=replace(original,' select * into j from public.agent_jobs where status=''RUNNING'' and claimed_at<p_boot',
 $recovery$
 select * into j from public.agent_jobs where status='RUNNING' and claimed_at<p_boot
  and (input->>'provider'='semantic-evidence' or (job_type='SOURCE_MONITOR' and input#>>'{s28Planner,reason}'='BRAND_SOURCE_MONITOR_ZERO_PROVIDER'))
  order by claimed_at limit 1 for update;
 if found then
  if greatest(j.claimed_at,j.updated_at)>clock_timestamp()-interval '60 seconds' then return '{"status":"WAITING"}';end if;
  if exists(select from public.agent_spend_reservations where job_id=j.id) then return '{"status":"POLICY_OR_RESERVATION_BLOCK"}';end if;
  select * into r from public.agent_runs where j.input->>'provider'='semantic-evidence' and id=j.id and status='COMPLETED' and brand=j.brand and market=j.market
   and agent_type=j.job_type and provider='semantic-evidence' and summary->>'aiCalls'='0'
   and input->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}';
  if found then
   perform public.complete_agent_job(j.id,r.id);
   return jsonb_build_object('status','REUSED_COMMITTED_RUN','jobId',j.id,'runId',r.id);
  end if;
  update public.agent_jobs set status='FAILED',completed_at=now(),error=jsonb_build_object('code',case when j.job_type='SOURCE_MONITOR' then 'SOURCE_MONITOR_INTERRUPTED' else 'SEMANTIC_INTERRUPTED' end),
   input=input||jsonb_build_object('semanticRecovery',coalesce(input->'semanticRecovery','[]'::jsonb)||
    jsonb_build_array(jsonb_build_object('at',now(),'claimedAt',j.claimed_at,'workerBoot',p_boot,'outcome','RESUMABLE_FROZEN_EVIDENCE')))
   where id=j.id;
  return jsonb_build_object('status','RESUMABLE_FROZEN_EVIDENCE','jobId',j.id);
 end if;
 select * into j from public.agent_jobs where status='RUNNING' and claimed_at<p_boot
 $recovery$);
 if modified=original then raise exception 'RECOVERY_DEFINITION_CHANGED';end if;execute modified;
end $$;

-- New internals are never public APIs. Context is service-role only.
revoke all on function public.qa_s28g_event_audit(), public.qa_s28g_reconcile(public.qa_execution_policy_revisions),
 public.qa_s28g_has_new_year(uuid),
 public.qa_s28g_job_allowed(public.qa_execution_policy_revisions,public.agent_jobs),
 public.qa_s28g_previous_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs),
 public.qa_s28g_context(uuid,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28g_context(uuid,timestamptz) to service_role;
grant execute on function public.qa_s28g_job_allowed(public.qa_execution_policy_revisions,public.agent_jobs),
 public.qa_s28g_previous_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs),
 public.qa_s28g_has_new_year(uuid) to service_role;

notify pgrst, 'reload schema';
