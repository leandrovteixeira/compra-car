-- Synthetic PostgreSQL fixture only; never provider/canonical writes.
-- All stubs are transactional and require an explicit isolated-fixture marker.
begin;
do $$ begin
 if current_setting('bootsy.synthetic_fixture',true) is distinct from 's28d' then
   raise exception 'ISOLATED_POSTGRES_FIXTURE_REQUIRED';
 end if;
end $$;
create or replace function public.qa_s28_fipe_batch_open(p public.qa_execution_policy_revisions) returns boolean language sql as 'select false';
create or replace function public.qa_s28_fipe_pilot_current(p public.qa_execution_policy_revisions) returns boolean language sql as 'select false';
create or replace function public.qa_s28_price_batch_job_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs) returns boolean language sql as 'select false';
create or replace function public.qa_s28_fipe_batch_ready(p public.qa_execution_policy_revisions) returns boolean language sql as 'select false';
create or replace function public.qa_s28_fipe_batch_contains(p public.qa_execution_policy_revisions,m text,e text) returns boolean language sql as 'select false';
create or replace function public.qa_s28b_stage_proposal(p_agent text,p_brand text,p_target jsonb,p_handoff uuid default null) returns jsonb language plpgsql as 'begin return null; end';
create or replace function public.qa_s28b_spec_source_entry_valid(e jsonb,a boolean) returns boolean language sql as 'select false';
insert into public.qa_budget_policy(singleton,enabled) values(true,false);
insert into public.agent_runs(id,agent_type,status,market,brand) values('20000000-0000-4000-8000-000000000002','BRAND_CONNECTOR','COMPLETED','BR','Ford');
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
values('SUPERVISED',false,10,1,.5,1,1,'{"agentControls":{"BRAND_CONNECTOR":true},"brandControls":{"FORD":{"enabled":true,"mode":"SUPERVISED","agents":{"BRAND_CONNECTOR":true}}}}','Synthetic source recovery');
do $$
declare p public.qa_execution_policy_revisions; j public.agent_jobs;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 j:=jsonb_populate_record(null::public.agent_jobs,'{"id":"30000000-0000-4000-8000-000000000003","job_type":"BRAND_CONNECTOR","market":"BR","brand":"Ford","status":"QUEUED","input":{"provider":"deterministic-expansion","brandSourceExpandRunId":"20000000-0000-4000-8000-000000000002"}}');
 if public.qa_s28_job_start_allowed(p,j) is distinct from true then raise exception 'deterministic replay denied'; end if;
 j.input:=jsonb_set(j.input,'{provider}','"openai"');
 if public.qa_s28_job_start_allowed(p,j) is distinct from false then raise exception 'paid path admitted'; end if;
 j.input:='{"provider":"deterministic-expansion","brandSourceExpandRunId":"malformed"}';
 if public.qa_s28_job_start_allowed(p,j) is distinct from false then raise exception 'invalid parent admitted'; end if;
 j.input:='{"provider":"deterministic-expansion","brandSourceExpandRunId":"20000000-0000-4000-8000-000000000002"}';
 j.brand:='Jeep';
 if public.qa_s28_job_start_allowed(p,j) is distinct from false then raise exception 'cross-brand admitted'; end if;
 j.brand:='Ford';p.paused:=true;
 if public.qa_s28_job_start_allowed(p,j) is distinct from false then raise exception 'pause bypassed'; end if;
 p.paused:=false;p.profiles:=jsonb_set(p.profiles,'{agentControls,BRAND_CONNECTOR}','false');
 if public.qa_s28_job_start_allowed(p,j) is distinct from false then raise exception 'agent OFF bypassed'; end if;
 p.profiles:=jsonb_set(p.profiles,'{agentControls,BRAND_CONNECTOR}','true');
 p.profiles:=jsonb_set(p.profiles,'{brandControls,FORD,enabled}','false');
 if public.qa_s28_job_start_allowed(p,j) is distinct from false then raise exception 'brand OFF bypassed'; end if;
end $$;
rollback;
