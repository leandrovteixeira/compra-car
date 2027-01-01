-- Current authoritative outcome projection. No domain application, financial mutation or dispatch.
set local lock_timeout='2s';set local statement_timeout='8s';
create function bootsy_planner_v2.classify_execution_outcome(e jsonb) returns jsonb
language plpgsql immutable set search_path='' as $f$
declare r jsonb:=jsonb_build_object('version','PLANNER_EXECUTION_OUTCOME_V1','verified',false,
 'outcome','UNKNOWN','satisfiesCoverage',false,'reason','EXECUTOR_OUTCOME_UNVERIFIED','recovery','EXECUTOR_CONTRACT_CHANGE');
 s jsonb:=coalesce(e->'summary','{}');z jsonb:=coalesce(e->'entityReceipt','{}');state text:=s->>'state';why text:=s->>'reason';c text;
begin
 if e->>'version' is distinct from 'BOUND_EXECUTION_CURRENT_READ_V1' then return r;end if;
 if e->>'unknown'='true' then return r||jsonb_build_object('reason','FINANCIAL_EXPOSURE_UNRESOLVED','recovery','FINANCIAL_RECONCILIATION');end if;
 if e->>'status' not in('COMPLETED','FAILED') then return r||jsonb_build_object('reason','LIVE_EXECUTION','recovery','EXACT_LEASE');end if;
 if e->>'paidSeen'='true' and e->>'paidConfirmed' is distinct from 'true' then
  return r||jsonb_build_object('reason','FINANCIAL_RECEIPT_NOT_CONFIRMED','recovery','FINANCIAL_RECONCILIATION');end if;
 if e->>'status'='FAILED' then
  c:=case when e#>>'{failure,version}'='RUNTIME_FAILURE_V1' then e#>>'{failure,failureClass}' end;
  if c='EXTRACTION_INCOMPLETE' then c:='INSUFFICIENT_EVIDENCE';end if;
  if c in('BLOCKED_BUDGET','SOURCE_UNAVAILABLE','INSUFFICIENT_EVIDENCE','AMBIGUOUS_IDENTITY','TIMEOUT','INFRASTRUCTURE_FAILURE') then
   return r||jsonb_build_object('verified',true,'outcome',c,'reason',c,'recovery',case c when 'BLOCKED_BUDGET' then 'BUDGET_AVAILABLE' when 'INSUFFICIENT_EVIDENCE' then 'NEW_EVIDENCE' else 'EXISTING_CLASSIFIED_RETRY' end);
  end if;return r;end if;
 if e->>'inputProvider'='entity-source-research' and e->>'zeroEnvelope'='true' and e->>'paidSeen'='false'
  and z->>'version'='ENTITY_SOURCE_RESEARCH_V1' and z->>'providerCalls'='0' and z->>'costUsd'='0'
  and z->>'satisfiesCoverage'='false' and z->>'applicationAuthorized'='false' then
  c:=case z->>'outcome' when 'SOURCE_UNAVAILABLE' then 'SOURCE_UNAVAILABLE'
   when 'SOURCE_INVESTIGATION_FAILED' then 'INFRASTRUCTURE_FAILURE'
   when 'SOURCE_OBSERVED_APPLICABILITY_NOT_ESTABLISHED' then 'INSUFFICIENT_EVIDENCE'
   when 'INVESTIGATING' then 'INSUFFICIENT_EVIDENCE' end;
  if c is not null then return r||jsonb_build_object('verified',true,'outcome',c,'reason',z->>'outcome','recovery','NEW_SOURCE_OR_ELIGIBLE_REFRESH');end if;
 end if;
 if e->>'runValid' is distinct from 'true' or e->>'runScopeValid' is distinct from 'true' then return r;end if;
 if e->>'jobType'='FIPE_DISCOVERY' and e->>'runProvider'='parallelum-v2' and e->>'paidSeen'='false' and s->>'aiCalls'='0'
  and s->>'requests' ~ '^[0-9]{1,3}$' and s->>'targets' ~ '^[0-9]{1,3}$'
  and (s->>'requests')::int between 1 and 100 and (s->>'targets')::int>0
  and s->>'candidatesObserved' ~ '^[0-9]{1,8}$' and s->>'valuationsObserved' ~ '^[0-9]{1,8}$' then
  c:=case when (s->>'candidatesObserved')::int+(s->>'valuationsObserved')::int>0 then 'PARTIAL' else 'INSUFFICIENT_EVIDENCE' end;
  return r||jsonb_build_object('verified',true,'outcome',c,'reason',case when c='PARTIAL' then 'FIPE_SECONDARY_CANDIDATES_OBSERVED' else 'FIPE_SECONDARY_NO_MATCH' end,
   'recovery','NEW_SECONDARY_EVIDENCE_OR_ELIGIBLE_REFRESH','evidenceAuthority','SECONDARY_DISCOVERY');
 end if;
 if e->>'inputProvider'='flight-paid' and e->>'runProvider'='openai' and e->>'paidConfirmed'='true' then
  if state='NO_MATCH' then return r||jsonb_build_object('verified',true,'outcome','INSUFFICIENT_EVIDENCE','reason','VERIFIED_NO_MATCH','recovery','NEW_EVIDENCE_OR_ELIGIBLE_REFRESH');end if;
  if state='AWAITING_REVIEW' and e->>'findingWritten'='true' then return r||jsonb_build_object('verified',true,'outcome','PARTIAL','reason','CANDIDATE_REQUIRES_DOMAIN_REVIEW','recovery','ACTIONABLE_DOMAIN_REVIEW');end if;
  if state in('STALE_EVIDENCE','STALE_POLICY','UNSUPPORTED') then
   return r||jsonb_build_object('verified',true,'outcome','INSUFFICIENT_EVIDENCE','reason',state,'recovery','RECONCILE_CURRENT_FACTS_NO_UNCHANGED_PAID_REPLAY');end if;
  if state='REVIEW_ERROR' then
   c:=case when s->>'sqlstate'='57014' then 'TIMEOUT' when left(s->>'sqlstate',2) in('08','42','53','57','58') then 'INFRASTRUCTURE_FAILURE' else null end;
   if c is not null then return r||jsonb_build_object('verified',true,'outcome',c,'reason','NATIVE_RESULT_PROCESSING_FAILED','sqlstate',s->>'sqlstate','recovery','REPLAY_SAVED_RESULT_WITHOUT_PROVIDER_SEND');end if;
  end if;
  if e->>'jobType'='PRICE_INTELLIGENCE' and state in('INVESTIGATING','WAIT_CHANGED_EVIDENCE','BLOCKED_SOURCE')
   and why in('PRICE_NOT_FOUND_IN_OFFICIAL_EVIDENCE','INSUFFICIENT_OFFICIAL_EVIDENCE','AMBIGUOUS_COMMERCIAL_TRIM','NO_CURRENT_OFFICIAL_SOURCE','EXPIRED_PRICE_CAMPAIGN') then
   return r||jsonb_build_object('verified',true,'outcome',case when why='AMBIGUOUS_COMMERCIAL_TRIM' then 'AMBIGUOUS_IDENTITY' else 'INSUFFICIENT_EVIDENCE' end,
    'reason',why,'recovery','NEW_OFFICIAL_EVIDENCE_OR_ELIGIBLE_REFRESH');end if;
  if e->>'jobType'='WATCHER' and (s->>'reason'='VERIFIED_NO_ACTIONABLE_EVENT' or e->>'watcherReason'='VERIFIED_NO_ACTIONABLE_EVENT') then
   return r||jsonb_build_object('verified',true,'outcome','INSUFFICIENT_EVIDENCE','reason','VERIFIED_NO_ACTIONABLE_EVENT','recovery','NEW_ARTICLE_REVISION');end if;
 end if;
 return r;
end $f$;
revoke all on function bootsy_planner_v2.classify_execution_outcome(jsonb) from public,anon,authenticated,service_role;

alter function public.qa_planner_v2_m3_snapshot() rename to m44_before_execution_outcome_snapshot;
revoke all on function public.m44_before_execution_outcome_snapshot() from public,anon,authenticated,service_role;
create function public.qa_planner_v2_m3_snapshot() returns jsonb
language sql stable security definer set search_path='' as $f$
 with base as materialized(select public.m44_before_execution_outcome_snapshot() s),
 attempts as materialized(select a from base cross join lateral jsonb_array_elements(s#>'{m43,attempts}') a),
 envelopes as materialized(
 select a,bootsy_planner_v2.classify_execution_outcome(jsonb_build_object(
  'version','BOUND_EXECUTION_CURRENT_READ_V1','status',j.status,'jobType',j.job_type,'inputProvider',j.input->>'provider',
  'runProvider',r.provider,'summary',r.summary,'entityReceipt',j.input->'entityResearchReceipt','failure',coalesce(j.input->'runtimeFailure',j.error),
  'zeroEnvelope',j.input->>'maximumProviderCalls'='0' and j.input->>'maximumUsd'='0',
  'unknown',a->'unknownReservation','paidSeen',a->'paidSendRecorded',
  'runValid',r.id is not null and r.status='COMPLETED' and r.agent_type=j.job_type and r.market=j.market
    and public.qa_s28f_key(r.brand)=public.qa_s28f_key(j.brand) and r.completed_at>=j.claimed_at,
  'runScopeValid',case when j.input->>'provider'='flight-paid' then r.input->>'hash'=j.input->>'hash' and r.input->>'scope'=j.input->>'scope'
    when j.job_type='FIPE_DISCOVERY' then r.input->>'jobId'=j.id::text and r.input->>'mmvId'=j.input->>'mmvId' else false end,
  'paidConfirmed',exists(select from public.qa_execution_authorizations auth join public.agent_spend_reservations reserved
    on reserved.id=auth.reservation_id and reserved.job_id=auth.job_id
    join public.qa_agent_spend_evidence ev on ev.reservation_id=reserved.id and ev.confirmed_cost_usd=reserved.actual_cost_usd
    where auth.job_id=j.id and auth.request_hash=j.input->>'hash' and reserved.status='COMPLETED' and reserved.actual_cost_usd>=0
    and ev.evidence_kind in('PROVIDER_USAGE','OPERATOR_CONFIRMED_OPENAI_USAGE','PROVIDER_NO_CHARGE','PROVEN_NOT_SENT')
    and (select count(*) from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')=1),
  'findingWritten',exists(select from public.agent_findings f where f.run_id=r.id and f.id::text=r.summary->>'finding' and f.requires_review),
  'watcherReason',(select w.reason from public.qa_watcher_flight_state w where w.job_id=j.id limit 1)
 )) outcome
 from attempts join public.agent_jobs j on j.id=(a->>'id')::uuid left join public.agent_runs r on r.id=j.run_id
 )
 select jsonb_set(s,'{m43,attempts}',coalesce((select jsonb_agg(a||jsonb_build_object(
  'outcome',case when outcome->>'verified'='true' then outcome->>'outcome' else a->>'outcome' end,
  'outcomeReceipt',outcome) order by a->>'id') from envelopes),'[]')) from base
$f$;
revoke all on function public.qa_planner_v2_m3_snapshot() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_snapshot() to service_role;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
where signature='qa_planner_v2_m3_snapshot()';
notify pgrst,'reload schema';
