/** Read-only reporting. A cached V1 admission is explicitly not a live lease/adoption proof. */
export const PLANNER_V2_READINESS_COMPARISON_SQL = `
select jsonb_build_object('capturedAt',clock_timestamp(),'authority',
 (select to_jsonb(c) from bootsy_authority.control c where singleton),
 'phase','READINESS_ONLY','executionAuthorized',false,
 'obligations',coalesce((select jsonb_agg(jsonb_build_object(
  'id',o.id,'revision',o.revision,'entity',o.entity_ref,'goal',o.goal,
  'state',o.decision->>'state','capability',o.decision->>'capability',
  'financialClass',o.decision->>'financialClass','workKey',o.decision->>'workKey',
  'factsRevision',o.decision->>'factsRevision','evidenceRevision',o.decision->>'evidenceRevision',
  'recovery',o.decision->'recovery','snapshotAt',o.snapshot_at,
  'v1Attempts',coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'status',j.status,
    'claimedAt',j.claimed_at,'admissionCached',s.contract,'retryAt',s.retry_at,
    'leaseCertified',false,'adoptionAuthorized',false))
   from public.agent_jobs j left join public.qa_runtime_job_state s on s.job_id=j.id
   where (j.input#>>'{entityResearch,kind}'=o.entity_ref->>'kind'
     and j.input#>>'{entityResearch,id}'=o.entity_ref->>'id'
     and j.input#>>'{entityResearch,goal}'=o.goal)
    or (o.entity_ref->>'kind'='PRODUCT' and j.input->>'productId'=o.entity_ref->>'id'
     and j.job_type=case o.goal when 'PRICE' then 'PRICE_INTELLIGENCE' when 'SPEC' then 'SPEC_INTELLIGENCE'
       when 'FIPE' then 'FIPE_DISCOVERY' when 'MY' then 'PRODUCT_YEAR' else null end)), '[]'))
  order by o.goal_key) from bootsy_planner_v2.obligations o),'[]'),
 'pendingFactEvents',(select count(*) from bootsy_planner_v2.outbox e where not exists(
  select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=e.event_id)),
 'v2Bindings',(select count(*) from bootsy_planner_v2.job_bindings),
 'v2Leases',(select count(*) from bootsy_planner_v2.job_leases),
 'v2Receipts',(select count(*) from bootsy_planner_v2.dispatch_receipts)) receipt`;
