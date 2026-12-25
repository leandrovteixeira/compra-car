-- QA contract regression. Every simulated writer call is rolled back.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$
declare p public.qa_execution_policy_revisions; original public.qa_execution_policy_revisions;
 a text;b text;v bigint;reserves jsonb;old_gate boolean;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;original:=p;
 select jsonb_agg(to_jsonb(r) order by id) into reserves from public.agent_spend_reservations r;
 select enabled into old_gate from public.qa_budget_policy where singleton;
 foreach b in array array['BAIC','GWM','JEEP','KIA','VOLKSWAGEN'] loop
  foreach a in array array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
   if public.qa_s28_brand_policy_reason(p,b,a,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then raise exception 'GLOBAL_ON_BRAND_ON % %',b,a;end if;
   p.profiles:=jsonb_set(p.profiles,array['brandControls',b,'agents'],jsonb_build_object(a,false));
   if public.qa_s28_brand_policy_reason(p,b,a,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then raise exception 'LEGACY_MATRIX_BLOCKED';end if;
   p.profiles:=jsonb_set(p.profiles,array['agentControls',a],'false');
   if public.qa_s28_brand_policy_reason(p,b,a,false)<>'AGENT_DISABLED' then raise exception 'GLOBAL_OFF_IGNORED';end if;
   p:=original;
  end loop;
  p.profiles:=jsonb_set(p.profiles,array['brandControls',b,'enabled'],'false');
  if public.qa_s28_brand_policy_reason(p,b,'FIPE_DISCOVERY',false)<>'BRAND_DISABLED' then raise exception 'BRAND_OFF_IGNORED';end if;p:=original;
 end loop;
 foreach a in array array['WATCHER','GENERATION_CLASSIFIER'] loop
  if public.qa_s28_brand_policy_reason(p,'GWM',a,false)<>'AGENT_DISABLED' then raise exception 'GLOBAL_SPECIALIST_OFF_IGNORED';end if;
  p.profiles:=jsonb_set(p.profiles,array['agentControls',a],'true');
  if public.qa_s28_brand_policy_reason(p,'BAIC',a,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then raise exception 'LEGACY_SPECIALIST_BLOCKED';end if;p:=original;
 end loop;
 -- Existing compatibility RPC ignores legacy payload and is idempotent.
 v:=public.qa_s28_edit_brand_control(p.version,p.actor_id,'BAIC',true,'DISABLED',array['INVALID_LEGACY']);
 if v<>p.version then raise exception 'COMPAT_RPC_RECREATED_MATRIX';end if;
 update public.qa_budget_policy set enabled=false where singleton;
 if public.qa_s28_brand_policy_reason(p,'BAIC','FIPE_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 then raise exception 'GATE_BLOCKED_DETERMINISTIC_POLICY';end if;
 if exists(select from public.agent_jobs j where j.input->>'provider'='flight-paid'
  and public.qa_s28_job_start_allowed(p,j)) then raise exception 'GATE_ALLOWED_PAID_JOB';end if;
 if not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR' and j.brand='BAIC'
  and public.qa_s28_job_start_allowed(p,j)) then raise exception 'GATE_BLOCKED_SOURCE_MONITOR';end if;
 if (select jsonb_agg(to_jsonb(r) order by id) from public.agent_spend_reservations r) is distinct from reserves then raise exception 'RESERVATIONS_CHANGED';end if;
 if exists(select from jsonb_each(p.profiles->'agentSchedules') s where (s.value->>'frequency')::int<>4) then raise exception 'FREQUENCY_CHANGED';end if;
end $test$;
select 'PASS: 5 brands / global agents / legacy ignored / specialists / gate paid vs deterministic / idempotent writer / budget / frequency; ROLLBACK' regression;
rollback;
