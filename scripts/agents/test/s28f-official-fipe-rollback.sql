-- Staging only, before pilot on revision 540. Both transactions roll back.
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
 v:=public.qa_s28_edit_flight_policy(v,a,'S28F Volkswagen QA official FIPE and downstream reuse','{"mode":"SUPERVISED","paused":false}');
 select * into strict p from public.qa_execution_policy_revisions where version=v;
 if (select array_agg(key) from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true') is distinct from array['VOLKSWAGEN']
 or (select count(*) from jsonb_each_text(p.profiles->'agentControls') where value='true')<>6
 or exists(select from unnest(agents) k where public.qa_s28_brand_policy_reason(p,'VW',k,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 or p.profiles#>>array['agentSchedules',k,'autoRun'] is distinct from 'true') then raise exception 'SCOPE_MISMATCH';end if;
end $test$;
-- Simulate a dependency hold without touching human decisions.
do $isolate$
declare mid uuid; other_id uuid; n int; j public.agent_jobs;
begin
 select (o->>'mmv')::uuid into mid from public.qa_s28f_official() o where o->>'product'='1075';
 update public.agent_dependency_nodes set state='BLOCKED' where node_key='fipe-candidate:'||(select o->>'candidate' from public.qa_s28f_official() o where o->>'mmv'=mid::text);
 if public.qa_s28f_target('FIPE_DISCOVERY',mid) is not null then raise exception 'DEPENDENCY_IGNORED';end if;
 if public.qa_s28f_target('PRODUCT_YEAR',mid) is not null or public.qa_s28f_target('PRICE_INTELLIGENCE',mid) is not null then raise exception 'DAG_IGNORED';end if;
 select count(*) into n from public.qa_s28f_official() o where public.qa_s28f_target('FIPE_DISCOVERY',(o->>'mmv')::uuid) is not null;
 if n<>8 then raise exception 'BLOCK_SPILLOVER %',n;end if;
 select * into strict j from public.claim_next_agent_job();
 if j.input->>'mmvId'=mid::text or j.job_type<>'FIPE_DISCOVERY' then raise exception 'WRONG_TARGET';end if;
 if exists(select from public.claim_next_agent_job()) then raise exception 'DOUBLE_CLAIM';end if;
end $isolate$;
select status,job_type from public.agent_jobs where created_at>=now();
rollback;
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
 v:=public.qa_s28_edit_flight_policy(v,a,'S28F Volkswagen QA official FIPE and downstream reuse','{"mode":"SUPERVISED","paused":false}');
 select * into strict p from public.qa_execution_policy_revisions where version=v;
 if (select array_agg(key) from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true') is distinct from array['VOLKSWAGEN']
 or (select count(*) from jsonb_each_text(p.profiles->'agentControls') where value='true')<>6
 or exists(select from unnest(agents) k where public.qa_s28_brand_policy_reason(p,'VW',k,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 or p.profiles#>>array['agentSchedules',k,'autoRun'] is distinct from 'true') then raise exception 'SCOPE_MISMATCH';end if;
end $test$;
set local role service_role;
do $proof$
declare j public.agent_jobs; i int; n int:=0;
begin
 for i in 1..37 loop
  select * into j from public.claim_next_agent_job();
  if not found then exit;end if;
  if j.input->>'provider' is distinct from 'vw-catalog-evidence' or j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY') then raise exception 'UNEXPECTED % %',j.job_type,j.input->>'provider';end if;
  perform public.qa_s28f_execute(j.id,j.claimed_at);n:=n+1;
 end loop;
 if n<>32 then raise exception 'EXPECTED 32 GOT %, last %, stages %',n,j.job_type,(select jsonb_object_agg(job_type,njobs) from (select job_type,count(*) njobs from public.agent_jobs where created_at>=now() group by 1) z);end if;
end $proof$;
select job_type,count(*),count(distinct input->>'mmvId') mmvs from public.agent_jobs where created_at>=now() group by 1;
rollback;
