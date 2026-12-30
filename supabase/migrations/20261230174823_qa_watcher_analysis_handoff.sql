-- Future completed analyses feed the same idempotent proposal recovery; financial receipts survive downstream failures.
create function public.qa_watcher_analysis_handoff() returns trigger language plpgsql set search_path='' as $fn$
declare v jsonb;p bigint;
begin
 if new.state='COMPLETED' and old.state is distinct from new.state and public.qa_s28_read_agent_control('WATCHER') then
  select version into p from public.qa_execution_policy_revisions order by version desc limit 1;
  begin
   v:=public.qa_watcher_recover_candidates();
   insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt)
    values(p,'CANDIDATE_RECOVERY_COMPLETED',v||jsonb_build_object('revisionId',new.revision_id));
  exception when others then
   insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt)
    values(p,'CANDIDATE_RECOVERY_PENDING',jsonb_build_object('revisionId',new.revision_id,'sqlstate',sqlstate,'aiCalls',0,'recoveryCondition','REASSESS_COMPLETED_SOURCE_REVISION'));
  end;
 end if;
 return new;
end $fn$;
revoke all on function public.qa_watcher_analysis_handoff() from public,anon,authenticated;
grant execute on function public.qa_watcher_analysis_handoff() to service_role;
create trigger qa_watcher_completed_analysis_handoff after update of state on public.watcher_ai_revision_jobs
 for each row execute function public.qa_watcher_analysis_handoff();
create or replace function public.qa_watcher_chain_health() returns jsonb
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
   when coalesce((select max(observed_at) from public.qa_watcher_scheduler_receipts where status='CANDIDATE_RECOVERY_PENDING'),'-infinity'::timestamptz)
     > coalesce((select max(observed_at) from public.qa_watcher_scheduler_receipts where status='CANDIDATE_RECOVERY_COMPLETED'),'-infinity'::timestamptz)
     then 'CANDIDATE_RECOVERY_PENDING'
   when f.analyses<f.revisions then 'ANALYSIS_BACKLOG' else 'CURRENT' end,
 'lastJobAt',f.last_job,'lastCollectionAt',f.last_collection,'lastFeedAt',f.last_feed,
 'lastAnalysisAt',f.last_analysis,'pendingJobs',f.pending_jobs,'articles',f.articles,
 'revisions',f.revisions,'analyses',f.analyses,'candidates',f.candidates,
 'plannerHints',f.planner_hints,'canonicalHandoffs',f.canonical_handoffs,
 'recoveryCondition',case when not public.qa_s28_read_agent_control('WATCHER') then 'ENABLE_WATCHER_IN_FLIGHT_CONTROL'
 else 'SCHEDULED_COLLECTION_AND_BUDGETED_ANALYSIS' end,
 'historicalCoverage','CURRENT_FEED_ONLY_HISTORICAL_GAPS_REQUIRE_ARCHIVED_SOURCE') from p cross join facts f;
$fn$;

revoke all on function public.qa_watcher_chain_health() from public,anon,authenticated;
grant execute on function public.qa_watcher_chain_health() to service_role;
