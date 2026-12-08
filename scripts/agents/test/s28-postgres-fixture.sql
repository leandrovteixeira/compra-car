-- Disposable PostgreSQL only. Minimal external contracts used by admission.
create role anon;
create role authenticated;
create role service_role;
create table profiles(id uuid primary key,status text,role text);
create table agent_jobs(id uuid primary key default gen_random_uuid(),job_type text,status text,market text,brand text,
  input jsonb default '{}',claimed_at timestamptz,completed_at timestamptz,run_id uuid);
create table agent_ai_usage_events(job_id uuid,run_id uuid,intended_run_id uuid,estimated_cost_usd numeric,
  input_tokens integer,output_tokens integer,web_search_count integer);
create view qa_agent_job_cost_observability as select id from agent_jobs;
drop view qa_agent_job_cost_observability;
