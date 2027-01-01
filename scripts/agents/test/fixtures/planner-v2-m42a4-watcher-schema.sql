-- Observed QA Watcher defaults. Disposable fixtures only.
create table public.qa_watcher_flight_state(revision_id uuid primary key references public.watcher_article_revisions(id),policy_version bigint not null,brand text,state text not null,reason text not null,recovery text not null,job_id uuid references public.agent_jobs(id),retry_at timestamptz,checked_at timestamptz not null default now(),details jsonb not null default '{}');
alter table public.qa_watcher_flight_state enable row level security;
revoke all on public.qa_watcher_flight_state from public,anon,authenticated;
grant all on public.qa_watcher_flight_state to service_role;
alter table public.qa_watcher_flight_state alter column checked_at set default now();
alter table public.qa_watcher_flight_state alter column details set default '{}'::jsonb;
alter table public.watcher_ai_revision_jobs alter column state set default 'RUNNING'::text;
alter table public.watcher_ai_revision_jobs alter column claimed_at set default now();
alter table public.watcher_article_revisions alter column created_at set default clock_timestamp();
