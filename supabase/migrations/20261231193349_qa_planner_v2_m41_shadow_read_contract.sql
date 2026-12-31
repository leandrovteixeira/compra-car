-- Shared SHADOW reader; no operational dispatch or mutation.
do $check$ begin
 if md5(pg_get_functiondef('public.qa_planner_v2_m3_snapshot()'::regprocedure))<>'46db1b26a0e45cd5aec0c3a4a3d999d0'
 then raise exception 'M41_SHADOW_READ_DRIFT';end if;end $check$;
CREATE OR REPLACE FUNCTION bootsy_authority.m3_snapshot_v3()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with compatible as (with baseline as (
with policy as materialized (
 select * from public.qa_execution_policy_revisions order by version desc limit 1
), brands as materialized (
 select key as brand from policy, jsonb_each(profiles->'brandControls') where value->>'enabled'='true'
), models as materialized (
 select m.id,m.brand,m.market,m.model from public.catalog_models m join brands b on public.qa_s28f_key(m.brand)=b.brand
 where m.status='ACTIVE' and m.market='BR'
), mmvs as materialized (
 select m.id,m.model_id,m.brand,m.market,m.model,m.official_version_label
 from public.catalog_mmvs m join brands b on public.qa_s28f_key(m.brand)=b.brand where m.status='ACTIVE' and m.market='BR'
), products as materialized (
 select p.id,p.brand,p.model,p.version,p.model_year,p.mmv_id,p.is_public,
 (select md5(coalesce(string_agg((to_jsonb(s)-'created_at'-'updated_at')::text,'' order by (to_jsonb(s)-'created_at'-'updated_at')::text),''))
  from public.product_specs s where s.product_id=p.id) as spec_values_revision
 from public.products p join brands b on public.qa_s28f_key(p.brand)=b.brand where p.is_active
), years as materialized (
 select y.id,y.mmv_id,y.model_year,y.source_finding_id,y.last_confirmed_finding_id
 from public.catalog_mmv_model_years y join mmvs m on m.id=y.mmv_id where y.status='ACTIVE'
), jobs as materialized (
 select j.id,j.job_type,j.status,j.brand,j.input->>'productId' as product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') as mmv_id,
 coalesce(j.input->>'scope',j.input->>'evidenceVersion') as evidence_revision,
 j.created_at,j.completed_at,j.error->>'code' as error_code
 from public.agent_jobs j join brands b on public.qa_s28f_key(j.brand)=b.brand
 where j.input->>'productId' in (select id::text from products)
 or coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') in (select id::text from mmvs)
), relevant_jobs as materialized (
 select * from (select j.*,row_number() over(partition by job_type,product_id,mmv_id order by created_at desc,id) as rn from jobs j) x where rn<=5
)
select jsonb_build_object(
 'version','PLANNER_V2_QA_READ_V1','projectId','shfsjyjxmgwnlexmdkcs','capturedAt',statement_timestamp(),
 'policy',(select jsonb_build_object('version',version,'hash',md5(row_to_json(policy)::text),'paused',paused,'mode',mode,
  'dayUsd',day_usd,'monthUsd',month_usd,'globalSlots',global_slots,
  'agents',profiles->'agentControls','schedules',profiles->'agentSchedules','limits',profiles#>'{brandPlanner,limitsByStage}') from policy),
 'brands',coalesce((select jsonb_agg(brand order by brand) from brands),'[]'),
 'models',coalesce((select jsonb_agg(to_jsonb(m) order by id) from models m),'[]'),
 'mmvs',coalesce((select jsonb_agg(to_jsonb(m) order by id) from mmvs m),'[]'),
 'years',coalesce((select jsonb_agg(to_jsonb(y) order by id) from years y),'[]'),
 'fipe',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'mmv_id',f.mmv_id,'fipe_code',f.fipe_code,
  'reference_period',f.reference_period,'source_kind',f.source_kind,'source_finding_id',f.source_finding_id) order by f.id)
  from public.catalog_mmv_fipe_mappings f join mmvs m on m.id=f.mmv_id where f.status='CONFIRMED'),'[]'),
 'products',coalesce((select jsonb_agg(to_jsonb(p) order by id) from products p),'[]'),
 'prices',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'product_id',v.product_id,'starts_on',v.starts_on,'ends_on',v.ends_on,
  'next_starts_on',v.next_starts_on,'is_current',coalesce(c.is_current,false),
  'value_revision',md5(jsonb_build_object('amount',v.amount,'currency',v.currency_code,'source',v.source,'terms',v.commercial_terms)::text)) order by v.id)
  from public.vw_product_public_price_periods v join products p on p.id=v.product_id
  left join public.vw_current_product_public_prices c on c.id=v.id),'[]'),
 'spec',coalesce((select jsonb_agg(jsonb_build_object('product_id',c.product_id,'model_year',c.model_year,'status',c.status,'reason',c.status_reason,
  'confirmed',c.confirmed_count,'pending',c.pending_count,'inherited',c.inherited_count) order by c.product_id)
  from public.agent_spec_coverage c join products p on p.id=c.product_id and p.model_year=c.model_year),'[]'),
 'opportunities',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'brand',c.brand,'market',c.market,'model',c.model_hint,'status',c.status) order by c.id)
  from public.watcher_candidates c join brands b on public.qa_s28f_key(c.brand)=b.brand where c.market='BR'),'[]'),
 'v1Products',coalesce((select jsonb_agg(jsonb_build_object('product_id',o.product_id,'policy_version',o.policy_version,'checked_at',o.checked_at,'stages',o.stages) order by o.product_id)
  from public.qa_autonomy_gap_owners o join products p on p.id=o.product_id),'[]'),
 'v1Models',coalesce((select jsonb_agg(jsonb_build_object('id',c.model_id,'status',c.status,'next_at',c.next_at) order by c.model_id)
  from public.qa_canonical_model_checks c join models m on m.id=c.model_id),'[]'),
 'v1Mmvs',coalesce((select jsonb_agg(jsonb_build_object('id',c.mmv_id,'next_at',c.next_at,'attempts',c.attempts,'receipt',c.receipt) order by c.mmv_id)
  from public.qa_legacy_mmv_dependency_checks c join mmvs m on m.id=c.mmv_id),'[]'),
 'jobs',coalesce((select jsonb_agg(to_jsonb(j) order by id) from relevant_jobs j),'[]'),
 'reservations',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'job_id',r.job_id,'status',r.status,'actual_cost_usd',r.actual_cost_usd) order by r.id)
  from public.agent_spend_reservations r join relevant_jobs j on j.id=r.job_id),'[]'),
 'controls',jsonb_build_object('jobs',(select count(*) from public.agent_jobs),'reservations',(select count(*) from public.agent_spend_reservations),
  'unknown',(select count(*) from public.agent_spend_reservations where status='UNKNOWN'),
  'financialHistoryHash',(select md5(coalesce(string_agg(row_to_json(r)::text,'' order by id),'')) from public.agent_spend_reservations r),
  'catalogHash',(select md5(coalesce(string_agg(to_jsonb(p)::text,'' order by id),'')) from products p))
) as snapshot) select jsonb_build_object('snapshot',baseline.snapshot,'context',public.qa_planner_v2_read_context()) as compatible_snapshot from baseline),
b as materialized(select jsonb_array_elements_text(compatible_snapshot#>'{snapshot,brands}') brand from compatible),
j as materialized(select j.id,j.job_type,j.status,j.brand,j.run_id,
 coalesce(j.input->>'productId',j.input#>>'{target,productId}',case when j.input#>>'{entityResearch,kind}'='PRODUCT' then j.input#>>'{entityResearch,id}' end) product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}',case when j.input#>>'{entityResearch,kind}'='MMV' then j.input#>>'{entityResearch,id}' end) mmv_id,
 coalesce(j.input->>'modelId',case when j.input#>>'{entityResearch,kind}'='MM' then j.input#>>'{entityResearch,id}' end) model_id,j.input->>'modelYear' model_year,
 j.input->>'scope' evidence_scope,j.error->>'code' error_code,j.created_at,j.completed_at,
 r.summary->>'state' outcome,r.summary->>'outcome' result,r.summary->>'costUsd' cost_usd,
 s.retry_at,s.contract->>'failureClass' failure_class
 from public.agent_jobs j left join public.agent_runs r on r.id=j.run_id
 left join public.qa_runtime_job_state s on s.job_id=j.id
 where exists(select from b where b.brand=public.qa_s28f_key(j.brand))
 or exists(select from public.agent_spend_reservations x where x.job_id=j.id and x.status in('PENDING','UNKNOWN'))),
f as materialized(select f.id,f.run_id,f.finding_type,f.subject,
 f.fingerprint,f.requires_review from public.agent_findings f
 where exists(select from j where j.run_id=f.run_id)
 or exists(select from b where b.brand=public.qa_s28f_key(f.subject->>'brand'))),
h as materialized(
 select 'JOB' kind,j.id::text id,to_jsonb(j) data from j
 union all select 'RESERVATION',r.id::text,to_jsonb(r) from public.agent_spend_reservations r
 union all select 'FINDING',f.id::text,to_jsonb(f) from f
 union all select 'EVIDENCE',e.id::text,jsonb_build_object('id',e.id,'finding_id',e.finding_id,'fingerprint',e.evidence_fingerprint,'source_type',e.source_type,'source_url',e.source_url) from public.agent_evidence e join f on f.id=e.finding_id
 union all select 'REVIEW_DECISION',r.id::text,to_jsonb(r)-'note'-'reviewed_by' from public.agent_reviews r join f on f.id=r.finding_id
 union all select 'CASE_DECISION',d.id::text,to_jsonb(d)-'note'-'actor_id' from public.agent_decision_events d
 union all select 'HANDOFF',t.id::text,to_jsonb(t)-'claim_owner' from public.agent_handoff_tasks t
 union all select 'REVIEW',q.entity_kind||':'||q.entity_id::text,jsonb_build_object('entity_kind',q.entity_kind,'entity_id',q.entity_id,
 'cached_status',q.contract->>'status','finding_id',coalesce(f.id::text,case when c.source_ref ~ '^[a-f0-9-]{36}$' then c.source_ref end),
 'subject',f.subject,'case_status',c.status)
 from public.qa_review_readiness q left join public.agent_review_cases c on q.entity_kind='CASE' and c.id=q.entity_id
 left join public.agent_findings f on f.id=case when q.entity_kind='FINDING' then q.entity_id when c.source_ref ~ '^[a-f0-9-]{36}$' then c.source_ref::uuid end
)
select compatible_snapshot || jsonb_build_object('m3',jsonb_build_object(
 'version','PLANNER_V2_M3_READ_V1','capturedAt',statement_timestamp(),
 'frontier',coalesce((select jsonb_agg(jsonb_build_object('key',entity_key,'revision',revision,'factsVersion',facts_version) order by entity_key collate "C") from bootsy_planner_v2.entity_clock),'[]'),
 'history',coalesce((select jsonb_agg(jsonb_build_object('kind',kind,'id',id,'data',data) order by kind collate "C",id collate "C") from h),'[]'),
 'authority','V1','executionAuthorized',false)) as m3_snapshot from compatible
$function$;
revoke all on function bootsy_authority.m3_snapshot_v3() from public,anon,authenticated,service_role;
create or replace function public.qa_planner_v2_m3_snapshot() returns jsonb
language sql stable security definer set search_path='' as $read$
 with old as materialized(select bootsy_authority.m3_snapshot_v3() snapshot),
 new as materialized(with b as (with baseline as (
with policy as materialized (
 select * from public.qa_execution_policy_revisions order by version desc limit 1
), brands as materialized (
 select key as brand from policy, jsonb_each(profiles->'brandControls') where value->>'enabled'='true'
), models as materialized (
 select m.id,m.brand,m.market,m.model from public.catalog_models m join brands b on public.qa_s28f_key(m.brand)=b.brand
 where m.status='ACTIVE' and m.market='BR'
), mmvs as materialized (
 select m.id,m.model_id,m.brand,m.market,m.model,m.official_version_label
 from public.catalog_mmvs m join brands b on public.qa_s28f_key(m.brand)=b.brand where m.status='ACTIVE' and m.market='BR'
), products as materialized (
 select p.id,p.brand,p.model,p.version,p.model_year,p.mmv_id,p.is_public,
 (select md5(coalesce(string_agg((to_jsonb(s)-'created_at'-'updated_at')::text,'' order by (to_jsonb(s)-'created_at'-'updated_at')::text),''))
  from public.product_specs s where s.product_id=p.id) as spec_values_revision
 from public.products p join brands b on public.qa_s28f_key(p.brand)=b.brand where p.is_active
), years as materialized (
 select y.id,y.mmv_id,y.model_year,y.source_finding_id,y.last_confirmed_finding_id
 from public.catalog_mmv_model_years y join mmvs m on m.id=y.mmv_id where y.status='ACTIVE'
), jobs as materialized (
 select j.id,j.job_type,j.status,j.brand,j.input->>'productId' as product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') as mmv_id,
 coalesce(j.input->>'scope',j.input->>'evidenceVersion') as evidence_revision,
 j.created_at,j.completed_at,j.error->>'code' as error_code
 from public.agent_jobs j join brands b on public.qa_s28f_key(j.brand)=b.brand
 where j.input->>'productId' in (select id::text from products)
 or coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') in (select id::text from mmvs)
), relevant_jobs as materialized (
 select * from (select j.*,row_number() over(partition by job_type,product_id,mmv_id order by created_at desc,id) as rn from jobs j) x where rn<=5
)
select jsonb_build_object(
 'version','PLANNER_V2_QA_READ_V1','projectId','shfsjyjxmgwnlexmdkcs','capturedAt',statement_timestamp(),
 'policy',(select jsonb_build_object('version',version,'hash',md5(row_to_json(policy)::text),'paused',paused,'mode',mode,
  'dayUsd',day_usd,'monthUsd',month_usd,'globalSlots',global_slots,
  'agents',profiles->'agentControls','schedules',profiles->'agentSchedules','limits',profiles#>'{brandPlanner,limitsByStage}') from policy),
 'brands',coalesce((select jsonb_agg(brand order by brand) from brands),'[]'),
 'models',coalesce((select jsonb_agg(to_jsonb(m) order by id) from models m),'[]'),
 'mmvs',coalesce((select jsonb_agg(to_jsonb(m) order by id) from mmvs m),'[]'),
 'years',coalesce((select jsonb_agg(to_jsonb(y) order by id) from years y),'[]'),
 'fipe',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'mmv_id',f.mmv_id,'fipe_code',f.fipe_code,
  'reference_period',f.reference_period,'source_kind',f.source_kind,'source_finding_id',f.source_finding_id) order by f.id)
  from public.catalog_mmv_fipe_mappings f join mmvs m on m.id=f.mmv_id where f.status='CONFIRMED'),'[]'),
 'products',coalesce((select jsonb_agg(to_jsonb(p) order by id) from products p),'[]'),
 'prices',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'product_id',v.product_id,'starts_on',v.starts_on,'ends_on',v.ends_on,
  'next_starts_on',v.next_starts_on,'is_current',coalesce(c.is_current,false),
  'value_revision',md5(jsonb_build_object('amount',v.amount,'currency',v.currency_code,'source',v.source,'terms',v.commercial_terms)::text)) order by v.id)
  from public.vw_product_public_price_periods v join products p on p.id=v.product_id
  left join public.vw_current_product_public_prices c on c.id=v.id),'[]'),
 'spec',coalesce((select jsonb_agg(jsonb_build_object('product_id',c.product_id,'model_year',c.model_year,'status',c.status,'reason',c.status_reason,
  'confirmed',c.confirmed_count,'pending',c.pending_count,'inherited',c.inherited_count) order by c.product_id)
  from public.agent_spec_coverage c join products p on p.id=c.product_id and p.model_year=c.model_year),'[]'),
 'opportunities',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'brand',c.brand,'market',c.market,'model',c.model_hint,'status',c.status) order by c.id)
  from public.watcher_candidates c join brands b on public.qa_s28f_key(c.brand)=b.brand where c.market='BR'),'[]'),
 'v1Products',coalesce((select jsonb_agg(jsonb_build_object('product_id',o.product_id,'policy_version',o.policy_version,'checked_at',o.checked_at,'stages',o.stages) order by o.product_id)
  from public.qa_autonomy_gap_owners o join products p on p.id=o.product_id),'[]'),
 'v1Models',coalesce((select jsonb_agg(jsonb_build_object('id',c.model_id,'status',c.status,'next_at',c.next_at) order by c.model_id)
  from public.qa_canonical_model_checks c join models m on m.id=c.model_id),'[]'),
 'v1Mmvs',coalesce((select jsonb_agg(jsonb_build_object('id',c.mmv_id,'next_at',c.next_at,'attempts',c.attempts,'receipt',c.receipt) order by c.mmv_id)
  from public.qa_legacy_mmv_dependency_checks c join mmvs m on m.id=c.mmv_id),'[]'),
 'jobs',coalesce((select jsonb_agg(to_jsonb(j) order by id) from relevant_jobs j),'[]'),
 'reservations',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'job_id',r.job_id,'status',r.status,'actual_cost_usd',r.actual_cost_usd) order by r.id)
  from public.agent_spend_reservations r join relevant_jobs j on j.id=r.job_id),'[]'),
 'controls',jsonb_build_object('jobs',(select count(*) from public.agent_jobs),'reservations',(select count(*) from public.agent_spend_reservations),
  'unknown',(select count(*) from public.agent_spend_reservations where status='UNKNOWN'),
  'financialHistoryHash',(select md5(coalesce(string_agg(row_to_json(r)::text,'' order by id),'')) from public.agent_spend_reservations r),
  'catalogHash',(select md5(coalesce(string_agg(to_jsonb(p)::text,'' order by id),'')) from products p))
) as snapshot)
select jsonb_build_object('snapshot',baseline.snapshot,'context',public.qa_planner_v2_read_context()) as compatible_snapshot from baseline),
certificates as (
 select j.id job_id,p.id::text product_id,p.mmv_id::text mmv_id,j.input->>'scope' evidence_revision,
  a.request_hash,r.id reservation_id,r.actual_cost_usd,
  'TERMINAL_PAID_NO_REPLAY_V1'::text contract,false satisfies_coverage,false authorizes_execution
 from public.agent_jobs j join public.products p on p.id::text=j.input->>'productId'
 join public.qa_execution_authorizations a on a.job_id=j.id and a.request_hash=j.input->>'hash'
 join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
 where j.status in ('COMPLETED','FAILED') and j.input->>'provider'='flight-paid'
  and j.input->>'mmvId'=p.mmv_id::text and nullif(j.input->>'scope','') is not null
  and r.status='COMPLETED' and r.actual_cost_usd is not null and r.actual_cost_usd>=0
  and (select count(*) from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')=1
)
select compatible_snapshot||jsonb_build_object('m41',jsonb_build_object(
 'version','PLANNER_V2_M41_READ_V1','certificates',coalesce((select jsonb_agg(to_jsonb(c) order by job_id) from certificates c),'[]'),
 'researchAttempts',coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'scope',j.input->'entityResearch',
  'status',j.status,'outcome',j.input#>>'{entityResearchReceipt,outcome}','evidence_revision',j.input->>'evidenceRevision',
  'paid',exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED'),
  'unknown',exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status in ('PENDING','UNKNOWN'))))
  from (select id,input,status from public.agent_jobs where input->>'provider'='entity-source-research' order by created_at desc,id limit 1000) j),'[]'),
 'authority',(select jsonb_build_object('authority',authority,'epoch',epoch,'revision',revision) from bootsy_authority.control where singleton)
)) as compatible_snapshot from b)
 select old.snapshot||new.compatible_snapshot from old cross join new
$read$;
revoke all on function public.qa_planner_v2_m3_snapshot() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_snapshot() to service_role;

