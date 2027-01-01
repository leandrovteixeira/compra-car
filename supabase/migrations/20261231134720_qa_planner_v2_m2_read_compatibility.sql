-- QA-only pure compatibility reads. No job/admission/financial preflight is called.
set local lock_timeout='3s';
set local statement_timeout='30s';
create function public.qa_planner_v2_read_context() returns jsonb language sql stable security definer set search_path='' as $f$
with p as materialized(select * from public.qa_execution_policy_revisions order by version desc limit 1),
b as materialized(select key as brand from p,jsonb_each(profiles->'brandControls') where value->>'enabled'='true'),
a as(select * from unnest(array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE']) agent),
schedule as materialized(select b.brand,a.agent,
 public.qa_s28_brand_policy_reason(p,b.brand,a.agent,false) as policy_reason,
 public.qa_s28e_open(public.qa_runtime_planning_policy(p),jsonb_populate_record(null::public.agent_jobs,
  jsonb_build_object('job_type',a.agent,'brand',b.brand,'market','BR','input',jsonb_build_object('provider',case a.agent when 'SPEC_INTELLIGENCE' then 'runtime-spec-source' else 'flight-paid' end)))) as is_open,
 (select next_at from public.qa_s28e_windows w where w.agent=a.agent and w.brand=b.brand) as next_at
 from p cross join b cross join a),
sources as materialized(select b.brand,a.agent,
 case when a.agent='FIPE_DISCOVERY' then true else exists(
  select from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id
  cross join lateral jsonb_array_elements(c.source_entries) e where t.enabled and t.market='BR' and c.status='ACTIVE'
  and public.qa_s28f_key(t.brand)=b.brand and public.qa_commercial_url_allowed(b.brand,e->>'url')
 ) end as configured,
 case when a.agent='FIPE_DISCOVERY' then 'SECONDARY_DISCOVERY' else 'REGISTERED_OFFICIAL_RESEARCH' end as authority,
 (select count(*) from public.agent_source_snapshots ss where public.qa_s28f_key(ss.brand)=b.brand and ss.market='BR'
   and ss.http_status=200 and ss.content_sha256 ~ '^[a-f0-9]{64}$' and public.qa_commercial_url_allowed(b.brand,ss.source_url)) as snapshot_count
 from b cross join a),
review_targets as materialized(select q.entity_kind,q.entity_id from public.qa_review_readiness q
 where q.entity_kind in('CASE','FINDING','FIPE') and public.qa_review_active(q.entity_kind,q.entity_id)
 order by q.entity_kind,q.entity_id limit 100),
reviews as materialized(select q.entity_kind,q.entity_id,public.qa_review_actionability(q.entity_kind,q.entity_id) as contract,
 coalesce(f.subject->>'productId',sr.input->>'targetProductId') as product_id,
 coalesce(f.subject->>'mmvId',v.mmv_id::text,fc.mmv_id::text) as mmv_id,
 coalesce(f.subject->>'modelYear',sr.input->>'modelYear') as model_year
 from review_targets q
 left join public.agent_review_cases c on q.entity_kind='CASE' and c.id=q.entity_id
 left join public.agent_findings f on f.id=case when q.entity_kind='FINDING' then q.entity_id
  when c.source_ref ~ '^[a-f0-9-]{36}$' then c.source_ref::uuid end
 left join public.agent_spec_source_validities v on v.source_review_case_id=c.id
 left join public.agent_runs sr on sr.id=v.source_run_id
 left join public.agent_fipe_mapping_candidates fc on q.entity_kind='FIPE' and fc.id=q.entity_id),
jobs as materialized(select j.* from public.agent_jobs j join b on public.qa_s28f_key(j.brand)=b.brand
 order by j.created_at desc,j.id limit 500),
attempts as materialized(select j.id,j.job_type,j.brand,j.status,j.input->>'provider' as provider,
 coalesce(j.input->>'productId',j.input#>>'{target,productId}') as product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') as mmv_id,
 coalesce(j.input->>'scope',j.input->>'evidenceVersion') as evidence_revision,
 coalesce(s.contract->>'failureClass',j.error->>'failureClass') as failure_class,
 coalesce(s.contract->>'code',j.error->>'code') as failure_code,s.retry_at,
 null::timestamptz as lease_valid_until,
 r.summary->>'outcome' as outcome,
 exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED') as paid_send_recorded,
 exists(select from public.agent_spend_reservations x where x.job_id=j.id and x.status in('PENDING','UNKNOWN')) as unresolved_reservation
 from jobs j left join public.qa_runtime_job_state s on s.job_id=j.id left join public.agent_runs r on r.id=j.run_id)
select jsonb_build_object('version','PLANNER_V2_M2_CONTEXT_V1','projectId','shfsjyjxmgwnlexmdkcs','capturedAt',statement_timestamp(),
 'policyVersion',(select version from p),'schedules',coalesce((select jsonb_agg(to_jsonb(s) order by brand,agent) from schedule s),'[]'),
 'watcherSchedule',public.qa_watcher_schedule_contract(),
 'sources',coalesce((select jsonb_agg(to_jsonb(s) order by brand,agent) from sources s),'[]'),
 'reviews',coalesce((select jsonb_agg(to_jsonb(r) order by entity_kind,entity_id) from reviews r),'[]'),
 'reviewReadLimit',100,'attemptReadLimit',500,
 'attempts',coalesce((select jsonb_agg(to_jsonb(j) order by id) from attempts j),'[]'),
 'workers',coalesce((select jsonb_agg(jsonb_build_object('commit',commit_sha,'capabilities',capabilities,
  'live',disabled_at is null and last_seen_at>now()-interval '3 minutes') order by boot_at)
  from public.qa_runtime_worker_capabilities),'[]'),
 'authority','V1','executionAuthorized',false)
$f$;
revoke all on function public.qa_planner_v2_read_context() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_read_context() to service_role;

-- A real compatibility activation is a fact, not a fictional vehicle change.
insert into bootsy_planner_v2.compatibility_revisions(contract_id,revision,capabilities)
values('READ_ADAPTERS','PLANNER_V2_M2_CONTEXT_V1','["SCHEDULE_READ","LIVE_REVIEW_READ","OUTCOME_RETRY_READ","WORKER_CAPABILITY_READ"]');
do $activate$ declare b text;ref jsonb;begin
 for b in select key from public.qa_execution_policy_revisions p,jsonb_each(p.profiles->'brandControls')
 where p.version=(select max(version) from public.qa_execution_policy_revisions) and value->>'enabled'='true' order by key loop
  ref:=jsonb_build_object('kind','BRAND','id',b,'brand',b,'market','BR');
  perform bootsy_planner_v2.append_event(ref,'compatibility_revisions','READ_ADAPTERS','ACTIVATE',array['CAPABILITY'],null,ref,
   encode(sha256(convert_to('PLANNER_V2_M2_CONTEXT_V1','UTF8')),'hex'),null);
 end loop;
end $activate$;
