set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.qa_s28_paid_plan(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare step bigint;
begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if;
 insert into public.qa_runtime_preflight_cursor(stage,brand) values('PAID_PLAN_PHASE','*') on conflict do nothing;
 select cursor_id into strict step from public.qa_runtime_preflight_cursor where stage='PAID_PLAN_PHASE' and brand='*' for update;
 case mod(step,4)
 when 0 then perform public.qa_watcher_flight_plan(p);
 when 1 then perform public.qa_s28_paid_source_phase(public.qa_runtime_planning_policy(p));
 when 2 then perform public.qa_s28_paid_price_phase(public.qa_runtime_planning_policy(p));
 else perform public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(public.qa_runtime_planning_policy(p));
 end case;
 update public.qa_runtime_preflight_cursor set cursor_id=step+1,checked_at=clock_timestamp(),
  state=jsonb_build_object('phase',mod(step,4),'nextPhase',mod(step+1,4),'checkpoint','COMMITTED_PHASE_NO_FINANCIAL_BYPASS'),
  input_version=p.version::text where stage='PAID_PLAN_PHASE' and brand='*';
end $function$
;
set check_function_bodies=on;
