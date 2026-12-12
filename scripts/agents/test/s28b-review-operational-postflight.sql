-- Real operator decisions and Worker-generated replans. Read-only; never decides findings.
begin read only;
do $test$
declare n int;
begin
  select count(*) into n from public.agent_jobs j join public.agent_findings f on f.run_id=j.run_id
    join public.agent_reviews rv on rv.finding_id=f.id and rv.decision='ACCEPT'
    join public.catalog_mmv_model_years y on y.source_finding_id=f.id and y.model_year=2027
    join public.products pr on pr.mmv_id=y.mmv_id and pr.model_year=2027 and pr.is_active
  where f.id in ('e3555365-2fa9-4f25-b66c-4e5597ae7976','8394ac09-1c57-4726-a1e6-9fb66a724a66')
    and j.input#>>'{s28Planner,reviewReceipt,id}'=rv.id::text
    and j.input#>>'{s28Planner,downstream,0,reason}'='SPEC_SOURCE_NOT_APPLICABLE'
    and j.input#>>'{s28Planner,downstream,1,reason}'='PRICE_COMPACT_PERMIT_REQUIRED'
    and j.input#>>'{s28Planner,downstream,1,target,productId}'=pr.id::text;
  if n<>2 then raise exception 'REAL_REVIEW_CANONICAL_REPLAN_NOT_OBSERVED'; end if;
  if exists(select from public.agent_reviews where finding_id in (
    '46577c3d-f866-4759-964f-8e06379b5af7','af6588c3-0a6e-46db-ac8a-fe72349ec408','60902bd1-05f2-4f3e-91a8-d4a9ba0eec01'))
    or exists(select from public.agent_jobs where created_at>'2026-12-12T20:00:00Z')
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
  then raise exception 'UNAUTHORIZED_DECISION_OR_DISPATCH'; end if;
  if (select count(*) from public.agent_spend_reservations where status='UNKNOWN' and job_id in (
    '51b05c0b-4fa3-47d5-9940-563def84dc56','d9e1a43a-5454-4f8f-8038-708e4ad192e8',
    '11006ef3-f421-49e8-ae24-192c52616110') and actual_cost_usd is null)<>3
  then raise exception 'PRICE_RESERVES_CHANGED'; end if;
  if not exists(select from public.qa_execution_policy_revisions where version=71 and mode='DISABLED' and paused)
    or (select max(version) from public.qa_execution_policy_revisions)<>71
    or exists(select from public.qa_budget_policy where enabled)
  then raise exception 'POLICY_CHANGED_BY_REVIEW'; end if;
end $test$;
select 'TWO_REAL_HUMAN_REVIEWS_ATOMIC_MY_APPLIED_AUTOMATIC_REPLAN_GATES_PRESERVED' as result;
rollback;
