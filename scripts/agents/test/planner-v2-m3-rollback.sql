-- QA ONLY. Pause SHADOW metadata reconciliation; V1 remains the operational authority.
-- Preserve obligations, evaluations, events, financial exposure and all source history.
begin;
select public.qa_planner_v2_m3_pause(true);
commit;
-- Resume only metadata processing with qa_planner_v2_m3_pause(false), same frame IDs/cursors.
-- Never reset clocks, restore catalog snapshots or release UNKNOWN as part of rollback.
