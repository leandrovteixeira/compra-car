-- QA only. All changes, including simulated Gate edits, are rolled back.
begin;
-- Restart must be a no-op on both settled and uncertain historical Flight jobs.
do $$
declare j public.agent_jobs; before_state jsonb; after_state jsonb; seen text[]:='{}'; state text;
begin
 for j in select x.* from public.agent_jobs x where x.input->>'provider'='flight-paid' and x.status in ('COMPLETED','FAILED')
 and x.claimed_at is not null loop
  select to_jsonb(r),r.status into before_state,state from public.agent_spend_reservations r where job_id=j.id;
  if state is null then continue;end if;
  seen:=array_append(seen,state);
  if public.qa_s28_flight_finish(j.id,j.claimed_at,null) is distinct from j.run_id then raise exception 'REPLAY';end if;
  select to_jsonb(r) into after_state from public.agent_spend_reservations r where job_id=j.id;
  if before_state is distinct from after_state then raise exception 'RESERVATION_CHANGED';end if;
 end loop;
 if not (seen @> array['UNKNOWN','COMPLETED']) then raise exception 'MISSING_HISTORY';end if;
end $$;
do $$
declare p public.qa_execution_policy_revisions; test public.qa_execution_policy_revisions; a text; v bigint; gate boolean; cfg jsonb;
begin
 select enabled into strict gate from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'SUPERVISED' or p.paused or not gate then raise exception 'QA_BASELINE_REQUIRED';end if;
 foreach a in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  test:=p;
  test.profiles:=jsonb_set(test.profiles,array['agentSchedules',a,'autoRun'],'true');
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,500)<>'ELIGIBLE' then raise exception 'EXPECTED_ELIGIBLE %',a;end if;
  if public.qa_s28i_finance(test,'KIA',0.11,false,a,500)<>'JOB_LIMIT' then raise exception 'JOB_LIMIT';end if;
  test.global_slots:=0;
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,500)<>'SLOT_BUSY' then raise exception 'SLOT';end if;
  test:=p;test.day_usd:=0.000001;
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,500)<>'DAY_LIMIT' then raise exception 'DAY';end if;
  test:=p;test.profiles:=jsonb_set(p.profiles,array['agentControls',a],'false');
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,500)<>'AGENT_DISABLED' then raise exception 'AGENT';end if;
  test.profiles:=jsonb_set(p.profiles,'{brandControls,KIA,enabled}','false');
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,500)<>'BRAND_DISABLED' then raise exception 'BRAND';end if;
  test.profiles:=jsonb_set(p.profiles,array['brandPlanner','limitsByStage',a,'maxOutputTokens'],'0');
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,500)<>'TOKEN_LIMIT' then raise exception 'TOKENS';end if;
 end loop;
 v:=public.qa_s28_save_finance_policy(p.version,p.actor_id,'QA regression rollback','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
 cfg:=p.profiles#>'{brandControls,KIA}';
 v:=public.qa_s28_edit_brand_control(v,p.actor_id,'KIA',false,cfg->>'mode',array(select key from jsonb_each(cfg->'agents') where value='true'));
 select * into strict test from public.qa_execution_policy_revisions where version=v;
 if test.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'false'
 or public.qa_s28i_finance(test,'JEEP',0.002,false,a,500)<>'GATE_OFF' then raise exception 'OFF_RECEIPT';end if;
 v:=public.qa_s28_save_finance_policy(v,p.actor_id,'QA regression rollback','{"mode":"SUPERVISED","paused":false,"aiGate":true}');
 v:=public.qa_s28_edit_brand_control(v,p.actor_id,'KIA',true,cfg->>'mode',array(select key from jsonb_each(cfg->'agents') where value='true'));
 select * into strict test from public.qa_execution_policy_revisions where version=v;
 if test.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' then raise exception 'ON_RECEIPT';end if;
 v:=public.qa_s28_save_finance_policy(v,p.actor_id,'QA regression rollback','{"dayUsd":0.10,"monthUsd":10,"agentDayUsd":0.10,"jobUsd":0.04,"globalSlots":1}');
 select * into strict test from public.qa_execution_policy_revisions where version=v;
 foreach a in array array['MMV_DISCOVERY','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE','BRAND_CONNECTOR','PRODUCT_YEAR'] loop
  if (test.profiles#>>array['brandPlanner','limitsByStage',a,'maximumExposureUsd'])::numeric is distinct from 0.04 then raise exception 'CAP';end if;
 end loop;
end $$;
select public.qa_s28_finance_status()->'stages' effective;
rollback;
