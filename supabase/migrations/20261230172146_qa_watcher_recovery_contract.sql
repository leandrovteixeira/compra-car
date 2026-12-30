-- QA only: collection admission and historical evidence recovery do not authorize paid AI.
create table public.qa_watcher_scheduler_receipts (
 id bigint generated always as identity primary key,
 observed_at timestamptz not null default now(),
 policy_version bigint not null,
 status text not null,
 receipt jsonb not null
);
alter table public.qa_watcher_scheduler_receipts enable row level security;
revoke all on public.qa_watcher_scheduler_receipts from public,anon,authenticated;
grant select,insert on public.qa_watcher_scheduler_receipts to service_role;
grant usage,select on sequence public.qa_watcher_scheduler_receipts_id_seq to service_role;

create function public.qa_watcher_chain_health() returns jsonb
language sql stable set search_path='' as $fn$
 with p as (select * from public.qa_execution_policy_revisions order by version desc limit 1),
 facts as (select
  (select max(created_at) from public.watcher_schedule_jobs) last_job,
  (select max(completed_at) from public.watcher_schedule_jobs where status='COMPLETED') last_collection,
  (select max(last_seen_at) from public.watcher_feed_items) last_feed,
  (select max(finished_at) from public.watcher_ai_revision_jobs where state='COMPLETED') last_analysis,
  (select count(*) from public.watcher_schedule_jobs where status in('QUEUED','RUNNING')) pending_jobs,
  (select count(*) from public.watcher_articles) articles,
  (select count(*) from public.watcher_article_revisions) revisions,
  (select count(*) from public.watcher_ai_revision_jobs where state='COMPLETED') analyses,
  (select count(*) from public.watcher_candidates) candidates,
  (select count(*) from public.watcher_hints) planner_hints,
  (select count(*) from public.qa_canonical_identity_events where origin='WATCHER_CONFIRMED_MM') canonical_handoffs)
 select jsonb_build_object('revision','WATCHER_CHAIN_V1','policyVersion',p.version,
 'agentEnabled',public.qa_s28_read_agent_control('WATCHER'),
 'status',case when p.paused then 'BLOCKED_PAUSED'
   when not public.qa_s28_read_agent_control('WATCHER') then 'BLOCKED_AGENT_DISABLED'
   when f.last_feed is null or f.last_feed<now()-interval '25 hours' then 'STALE_FEED'
   when f.analyses<f.revisions then 'ANALYSIS_BACKLOG' else 'CURRENT' end,
 'lastJobAt',f.last_job,'lastCollectionAt',f.last_collection,'lastFeedAt',f.last_feed,
 'lastAnalysisAt',f.last_analysis,'pendingJobs',f.pending_jobs,'articles',f.articles,
 'revisions',f.revisions,'analyses',f.analyses,'candidates',f.candidates,
 'plannerHints',f.planner_hints,'canonicalHandoffs',f.canonical_handoffs,
 'recoveryCondition',case when not public.qa_s28_read_agent_control('WATCHER') then 'ENABLE_WATCHER_IN_FLIGHT_CONTROL'
 else 'SCHEDULED_COLLECTION_AND_BUDGETED_ANALYSIS' end,
 'historicalCoverage','CURRENT_FEED_ONLY_HISTORICAL_GAPS_REQUIRE_ARCHIVED_SOURCE') from p cross join facts f;
$fn$;

create function public.qa_watcher_schedule_tick() returns jsonb
language plpgsql set search_path='' as $fn$
declare p public.qa_execution_policy_revisions;v jsonb;inserted_count integer:=0;missing_count integer:=0;start_at timestamptz;
begin
 perform pg_advisory_xact_lock(28301230);
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.paused or not public.qa_s28_read_agent_control('WATCHER') then
  v:=public.qa_watcher_chain_health()||jsonb_build_object('inserted',0,'aiCalls',0);
 else
  -- Keep the original two source windows. The cron checks catch-up every five minutes.
  select greatest(coalesce(min(window_utc),now()-interval '1 day'),now()-interval '31 days') into start_at from public.watcher_schedule_jobs;
  with slots as materialized (
   select (date_trunc('day',d at time zone 'UTC') at time zone 'UTC')+h*interval '1 hour' slot
   from generate_series(date_trunc('day',start_at),now(),interval '1 day') d cross join unnest(array[11,23]) h
  ), missing as materialized(select slot from slots where slot<=now() and not exists(
   select from public.watcher_schedule_jobs j where j.source_id='motor1-br-pilot' and j.window_utc=slot)),
  added as (insert into public.watcher_schedule_jobs(source_id,window_utc)
   select 'motor1-br-pilot',slot from missing order by slot limit 4 on conflict(source_id,window_utc) do nothing returning id)
  select (select count(*) from missing),(select count(*) from added) into missing_count,inserted_count;
  v:=public.qa_watcher_chain_health()||jsonb_build_object('status',case when missing_count>inserted_count then 'CATCHING_UP' else 'ADMITTED' end,
   'inserted',inserted_count,'remainingWindows',missing_count-inserted_count,'aiCalls',0,'coverage','CURRENT_FEED_ONLY');
 end if;
 insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt) values(p.version,v->>'status',v);
 return v;
end $fn$;

create function public.qa_watcher_recover_candidates() returns jsonb
language plpgsql set search_path='' as $fn$
declare e record;candidate jsonb;key text;cid uuid;added integer:=0;attached integer:=0;before_count bigint;proof text;proposal text;
begin
 perform pg_advisory_xact_lock(28301231);
 select count(*) into before_count from public.watcher_candidates;
 for e in
  with events as (
   select j.revision_id,r.item_payload,x value from public.watcher_ai_revision_jobs j
   join public.watcher_article_revisions r on r.id=j.revision_id
   join public.watcher_feed_items i on i.current_revision_id=r.id
   cross join lateral jsonb_array_elements(j.events) x where j.state='COMPLETED'
  ) select distinct revision_id,item_payload,value from events
  where value->>'market'='BR' and value->>'uncertain'='false'
   and value->>'category' in('NEW_MODEL','NEW_VERSION','MARKET_ENTRY')
   and length(btrim(value->>'brand')) between 1 and 100
   and length(btrim(value->>'model')) between 1 and 100
   and public.qa_legacy_mmv_label(value->>'model') not in('novo','nova','suv','sedan','hatch','carro','modelo','nova versao','eletrico','picape')
   and length(value->>'evidence') between 1 and 1000
   and position(lower(value->>'evidence') in lower(coalesce(item_payload->>'title','')||E'\n'||coalesce(item_payload->>'excerpt','')))>0
   and position(lower(value->>'brand') in lower(coalesce(item_payload->>'title','')||E'\n'||coalesce(item_payload->>'excerpt','')))>0
   and position(lower(value->>'model') in lower(coalesce(item_payload->>'title','')||E'\n'||coalesce(item_payload->>'excerpt','')))>0
 loop
  key:=public.watcher_array_digest('watcher-candidate/1',array[public.qa_s28f_key(e.value->>'brand'),'BR',public.qa_legacy_mmv_label(e.value->>'model')]);
  select id into cid from public.watcher_candidates where identity_key=key;
  if cid is null then cid:=md5(key)::uuid;
   candidate:=public.watcher_stage_candidate(jsonb_build_object('id',cid,'identityKey',key,'brand',e.value->>'brand',
    'modelHint',e.value->>'model','projectCode',null,'aliases','[]'::jsonb,'status','OBSERVED'),null);
  else select to_jsonb(c) into candidate from public.watcher_candidates c where id=cid;
  end if;
  if candidate->>'status'='DISMISSED' then continue;end if;
  proposal:=case when nullif(e.value->>'version','') is not null and position(lower(e.value->>'version') in lower(e.item_payload::text))>0 then e.value->>'version' else null end;
  proof:=jsonb_build_object('origin','AI_HISTORY_RECOVERY','quote',left(e.value->>'evidence',300),'commercialVersionProposal',left(proposal,100),'requiresHumanReview',true)::text;
  if not exists(select from public.watcher_candidate_evidence where candidate_id=cid and candidate_version=(candidate->>'version')::bigint and revision_id=e.revision_id and assertion='MENTION') then
   perform public.watcher_attach_evidence(jsonb_build_object('candidateId',cid,'candidateVersion',(candidate->>'version')::bigint,
    'revisionId',e.revision_id,'assertion','MENTION','actorId',null,'note',proof));attached:=attached+1;
  end if;
 end loop;
 select count(*)-before_count into added from public.watcher_candidates;
 return jsonb_build_object('status','RECOVERED_REVIEW_ONLY','candidatesCreated',added,'evidenceAttached',attached,'canonicalWrites',0,'aiCalls',0);
end $fn$;
revoke all on function public.qa_watcher_chain_health(),public.qa_watcher_schedule_tick(),public.qa_watcher_recover_candidates() from public,anon,authenticated;
grant execute on function public.qa_watcher_chain_health(),public.qa_watcher_schedule_tick(),public.qa_watcher_recover_candidates() to service_role;
