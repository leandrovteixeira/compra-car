-- Staging only. Verify restored pilot evidence at revision 540, then roll back.
begin;
do $test$
declare p public.qa_execution_policy_revisions; v bigint; a uuid; ag text; f int;
 agents text[]:=array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'];
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 v:=p.version;a:=p.actor_id;
 if v<>540 or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) or not p.paused or p.global_slots<>1 or (select enabled from public.qa_budget_policy where singleton) then raise exception 'UNSAFE';end if;
 v:=public.qa_s28_toggle_flight_control(v,a,'brand','FORD',false);
 foreach ag in array agents loop
  v:=public.qa_s28_toggle_flight_control(v,a,'agent',ag,true);
  v:=public.qa_s28e_schedule(v,a,ag,0,0,true);
 end loop;
 v:=public.qa_s28_edit_brand_control(v,a,'VW',true,'SUPERVISED',agents);
 v:=public.qa_s28_edit_flight_policy(v,a,'S28F Volkswagen QA autonomous catalog pilot','{"mode":"SUPERVISED","paused":false}');
 select * into strict p from public.qa_execution_policy_revisions where version=v;
 if (select array_agg(key) from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true') is distinct from array['VOLKSWAGEN']
 or (select count(*) from jsonb_each_text(p.profiles->'agentControls') where value='true')<>6
 or exists(select from unnest(agents) k where public.qa_s28_brand_policy_reason(p,'VW',k,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 or p.profiles#>>array['agentSchedules',k,'autoRun'] is distinct from 'true') then raise exception 'SCOPE_MISMATCH';end if;
end $test$;
do $proof$
declare p public.qa_execution_policy_revisions;v bigint;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 if exists(select from public.claim_next_agent_job()) or exists(select from public.claim_next_agent_job()) then raise exception 'DUPLICATE'; end if;
 if exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b where b->>'key'='VW')
 or (select count(*) from public.qa_s28f_candidates())<>9 then raise exception 'IDENTITY';end if;
 v:=public.qa_s28_toggle_flight_control(p.version,p.actor_id,'brand','VOLKSWAGEN',false);
 select * into p from public.qa_execution_policy_revisions where version=v;
 if public.qa_s28_brand_policy_reason(p,'VW','MMV_DISCOVERY',false)<>'BRAND_DISABLED' then raise exception 'OFF_FAIL';end if;
 v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'brand','vw',true);
 select * into p from public.qa_execution_policy_revisions where version=v;
 if public.qa_s28_brand_policy_reason(p,'Volkswagen','MMV_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 or p.profiles#>'{brandControls,VW}' is not null then raise exception 'ON_FAIL';end if;
end $proof$;
select count(*) active from public.agent_jobs where status in ('QUEUED','RUNNING');
rollback;
