-- Synthetic fixture only. Never apply these stubs to QA or Production.
do $$ begin if current_setting('bootsy.synthetic_fixture',true) is distinct from 's28d-handoff'
 then raise exception 'ISOLATED_POSTGRES_FIXTURE_REQUIRED'; end if; end $$;
create table public.agent_source_snapshots(id uuid primary key,market text,brand text,source_url text,source_type text,http_status int,content_sha256 text);
create table public.brand_connectors(id uuid,target_id uuid,status text,fingerprint text);
alter table public.agent_jobs add primary key(id);
alter table public.agent_runs add primary key(id);
alter table public.agent_findings add primary key(id);
alter table public.catalog_mmvs add primary key(id);
alter table public.catalog_mmvs add unique(market,identity_key);
alter table public.catalog_mmvs alter status set default 'ACTIVE';
alter table public.catalog_mmvs alter visibility set default 'PRIVATE';
alter table public.catalog_mmvs alter updated_at set default now();
create or replace function public.qa_s28_fipe_batch_open(p public.qa_execution_policy_revisions) returns boolean language sql as 'select false';
create or replace function public.qa_s28_fipe_pilot_current(p public.qa_execution_policy_revisions) returns boolean language sql as 'select false';
create or replace function public.qa_s28_price_batch_job_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs) returns boolean language sql as 'select false';
create or replace function public.qa_s28_fipe_batch_ready(p public.qa_execution_policy_revisions) returns boolean language sql as 'select false';
create or replace function public.qa_s28_fipe_batch_contains(p public.qa_execution_policy_revisions,m text,e text) returns boolean language sql as 'select false';
create or replace function public.qa_s28b_stage_proposal(p_agent text,p_brand text,p_target jsonb,p_handoff uuid default null) returns jsonb language plpgsql as 'begin return null; end';
create or replace function public.qa_s28b_spec_source_entry_valid(e jsonb,a boolean) returns boolean language sql as 'select false';
create or replace function public.qa_s28b_fipe_proposal(p_mmv uuid) returns jsonb language plpgsql as 'begin return null; end';
create or replace function public.qa_s28b_replan_fingerprint(j public.agent_jobs) returns text language sql as 'select null::text';
create or replace function public.qa_s28b_reassess_completed_job(j uuid) returns void language plpgsql as 'begin return; end';
create or replace function public.qa_s28b_materialize_work(v bigint,p jsonb,a uuid,s boolean) returns jsonb language sql as 'select null::jsonb';
create or replace function public.enqueue_source_monitor_job(b text,a uuid) returns public.agent_jobs language plpgsql as 'begin raise exception ''NO_CONNECTOR_IN_FIXTURE''; end';
grant all on all tables in schema public to service_role;
grant usage,select on all sequences in schema public to service_role;
