import { PLANNER_V2_M2_SELECT } from './planner-v2-m2-compatibility';

/** One read-only MVCC statement. Historical references are not satisfaction proofs. */
export const PLANNER_V2_M3_SNAPSHOT_BODY = `with compatible as (${PLANNER_V2_M2_SELECT}),
b as materialized(select jsonb_array_elements_text(compatible_snapshot#>'{snapshot,brands}') brand from compatible),
j as materialized(select j.id,j.job_type,j.status,j.brand,j.run_id,
 coalesce(j.input->>'productId',j.input#>>'{target,productId}') product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') mmv_id,
 j.input->>'modelId' model_id,j.input->>'modelYear' model_year,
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
 'authority','V1','executionAuthorized',false)) as m3_snapshot from compatible`;

/** Service-only RPC retains private schema isolation and a single MVCC statement. */
export const PLANNER_V2_M3_SELECT = 'select public.qa_planner_v2_m3_snapshot() as m3_snapshot';
