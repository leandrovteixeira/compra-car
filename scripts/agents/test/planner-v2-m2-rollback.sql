-- QA-only operational rollback. Preserve every event/receipt; V1 was never replaced.
-- Run transactionally. Does not revert catalog, policy, jobs or financial history.
begin;
update bootsy_planner_v2.sources set enabled=false;
revoke execute on function public.qa_planner_v2_ack(text,uuid,text,text,jsonb) from service_role;
commit;
-- Pure reads and all history remain available for diagnosis/replay.
