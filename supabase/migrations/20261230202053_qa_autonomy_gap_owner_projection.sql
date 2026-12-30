-- Diagnostic ownership only. Never writes catalog, findings, decisions or financial reservations.
create table public.qa_autonomy_gap_owners(
 product_id bigint primary key references public.products(id),policy_version bigint not null,
 checked_at timestamptz not null default now(),facts_hash text not null,stages jsonb not null);
alter table public.qa_autonomy_gap_owners enable row level security;
revoke all on public.qa_autonomy_gap_owners from public,anon,authenticated;
grant all on public.qa_autonomy_gap_owners to service_role;
create policy qa_autonomy_gap_service on public.qa_autonomy_gap_owners to service_role using(true) with check(true);

create function public.qa_autonomy_reconcile_one() returns boolean language plpgsql set search_path='' as $fn$
declare p public.qa_execution_policy_revisions;pr public.products;f jsonb;stages jsonb:='{}';s text;a text;
 done boolean;state text;reason text;recovery text;next_at timestamptz;job public.agent_jobs;review jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select target.* into pr from public.products target left join public.qa_autonomy_gap_owners own on own.product_id=target.id
 where target.is_active and p.profiles#>>array['brandControls',public.qa_s28f_key(target.brand),'enabled']='true'
 and (own.product_id is null or own.policy_version<>p.version or own.checked_at<now()-interval '5 minutes')
 order by own.checked_at nulls first,target.id limit 1;
 if pr.id is null then return false;end if;
 select value into f from jsonb_array_elements(public.qa_autonomy_coverage()->'products') where value->>'id'=pr.id::text;
 foreach s in array array['MM','MMV','FIPE','MY','PRICE','SPEC'] loop
  a:=case s when 'MM' then 'BRAND_CONNECTOR' when 'MMV' then 'MMV_DISCOVERY' when 'FIPE' then 'FIPE_DISCOVERY'
   when 'MY' then 'PRODUCT_YEAR' when 'PRICE' then 'PRICE_INTELLIGENCE' else 'SPEC_INTELLIGENCE' end;
  done:=coalesce(case s when 'MM' then (f->>'mm')::boolean when 'MMV' then (f->>'mmv')::boolean
   when 'FIPE' then (f->>'fipe')::boolean when 'MY' then (f->>'my')::boolean
   when 'PRICE' then (f->>'current_price')::boolean else f#>>'{spec_coverage,status}'='CONFIRMED'
    and f#>>'{spec_coverage,pending}'='0' end,false);
  state:=case when done then 'RESOLVED' else 'INVESTIGATING' end;
  reason:=case when f is null then 'COVERAGE_READ_BOUND_REQUIRES_TARGETED_AUDIT'
   when done then 'CANONICAL_FACT_RECONCILED'
   when s='MM' then 'OFFICIAL_MODEL_IDENTITY_REQUIRED'
   when s='MMV' then 'OFFICIAL_COMMERCIAL_IDENTITY_OR_HUMAN_LINK_REQUIRED'
   when s in('FIPE','MY','PRICE','SPEC') and f->>'mmv'<>'true' then 'CANONICAL_MMV_REQUIRED'
   when s in('PRICE','SPEC') and f->>'my'<>'true' then 'CANONICAL_MODEL_YEAR_EVIDENCE_REQUIRED'
   when s='FIPE' then 'CONFIRMED_FIPE_CORRESPONDENCE_REQUIRED'
   when s='MY' then 'LITERAL_MODEL_YEAR_EVIDENCE_REQUIRED'
   when s='PRICE' then 'OFFICIAL_TRIM_MY_PRICE_PERIOD_REQUIRED'
   else 'VERIFIED_SPEC_COVERAGE_OR_DICTIONARY_REVIEW_REQUIRED' end;
  if s='SPEC' and done and f#>>'{spec_coverage,reason}' like 'PARTIAL_%' then
   state:='PARTIAL';reason:='CONFIRMED_PARTIAL_SPEC_FIELDS';done:=false;
  end if;
  recovery:=case when done then 'NEW_EVIDENCE_OR_ELIGIBLE_SCHEDULED_REFRESH'
   when reason='CANONICAL_MMV_REQUIRED' then 'MMV_AGENT_OR_MANUAL_CANONICAL_LINK_THEN_REPLAN'
   when reason='CANONICAL_MODEL_YEAR_EVIDENCE_REQUIRED' then 'MY_AGENT_OR_DOCUMENTED_MANUAL_YEAR_THEN_REPLAN'
   else 'ASSIGNED_AGENT_SOURCE_INVESTIGATION_OR_DOCUMENTED_MANUAL_INPUT' end;
  review:=null;
  if not done then
   select contract into review from (
    select public.qa_review_actionability('FINDING',x.id) contract from (
     select af.id from public.agent_findings af join public.agent_runs ar on ar.id=af.run_id
     where ar.agent_type=a and af.requires_review and public.qa_review_active('FINDING',af.id)
      and (af.subject->>'productId'=pr.id::text or (pr.mmv_id is not null and af.subject->>'mmvId'=pr.mmv_id::text))
      and (af.subject->>'modelYear' is null or af.subject->>'modelYear'=pr.model_year::text)
     order by af.created_at desc,af.id limit 6
    ) x
   ) live where contract->>'status' in('READY','HUMAN') limit 1;
   if review is not null then state:='WAITING_HUMAN';reason:=review->>'reason';recovery:='EXECUTABLE_EXISTING_REVIEW';end if;
  end if;
  select * into job from public.agent_jobs j where j.status in('QUEUED','RUNNING') and j.job_type=a
   and public.qa_s28f_key(j.brand)=public.qa_s28f_key(pr.brand) order by j.created_at desc limit 1;
  select min(w.next_at) into next_at from public.qa_s28e_windows w where w.agent=a and w.brand=public.qa_s28f_key(pr.brand);
  stages:=stages||jsonb_build_object(s,jsonb_build_object('state',state,'reason',reason,'ownerAgent',a,
   'recovery',recovery,'nextScheduledAssessment',next_at,'activeBrandJobId',job.id,
   'jobScope',case when job.input->>'productId'=pr.id::text or job.input#>>'{s28Planner,target,productId}'=pr.id::text
    then 'PRODUCT' when job.id is not null then 'BRAND_INVESTIGATION_NOT_PRODUCT_SUCCESS' end,
   'manualUrl','/admin/products/'||pr.id||case when s='SPEC' then '/specs' else '/edit' end,
   'humanDecisionExecutable',review is not null));
 end loop;
 insert into public.qa_autonomy_gap_owners(product_id,policy_version,facts_hash,stages)
 values(pr.id,p.version,md5(coalesce(f::text,'COVERAGE_READ_BOUND:'||pr.id)),stages)
 on conflict(product_id) do update set policy_version=excluded.policy_version,facts_hash=excluded.facts_hash,
  stages=excluded.stages,checked_at=now();
 return true;
end $fn$;
revoke all on function public.qa_autonomy_reconcile_one() from public,anon,authenticated,service_role;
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
