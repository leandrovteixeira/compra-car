-- QA ONLY. Provider usage (minute) and billed cost (day) are separate ledgers.
-- No agent secret keys are stored, only provider API key IDs.
create table public.qa_openai_agent_key_registry (
  api_key_id text primary key check (length(btrim(api_key_id)) between 4 and 200),
  agent_type text not null check (agent_type in (
    'BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE',
    'PRICE_INTELLIGENCE','WATCHER_AI','MEDIA_ENRICHMENT','BATCH_RESEARCH','DIRECT_CLI')),
  project_id text,
  enabled boolean not null default true,
  registered_at timestamptz not null default now()
);
create index qa_openai_agent_key_registry_agent on public.qa_openai_agent_key_registry(agent_type);

create table public.qa_openai_usage_minute (
  api_key_id text not null,
  project_id text not null default '',
  model text not null default '',
  minute_start timestamptz not null,
  minute_end timestamptz not null,
  requests bigint not null check (requests >= 0),
  input_tokens bigint not null check (input_tokens >= 0),
  output_tokens bigint not null check (output_tokens >= 0),
  cached_input_tokens bigint not null default 0 check (cached_input_tokens >= 0),
  provider_collected_at timestamptz not null default now(),
  primary key(api_key_id,project_id,model,minute_start),
  constraint qa_openai_usage_minute_window check (minute_end=minute_start+interval '1 minute')
);
create index qa_openai_usage_minute_time on public.qa_openai_usage_minute(minute_start desc);

create table public.qa_openai_cost_daily (
  api_key_id text not null default '',
  project_id text not null default '',
  cost_date date not null,
  currency text not null default 'usd' check (currency='usd'),
  confirmed_usd numeric(20,9) not null check (confirmed_usd >= 0),
  provider_collected_at timestamptz not null default now(),
  primary key(api_key_id,project_id,cost_date)
);
create index qa_openai_cost_daily_date on public.qa_openai_cost_daily(cost_date desc);

-- Explicit type mapping, never infer agent identity from a token or time overlap.
create view public.qa_openai_agent_daily_finance
with (security_invoker=true) as
select c.cost_date,c.api_key_id,c.project_id,
  coalesce(k.agent_type,'UNMAPPED') as agent_type,
  c.confirmed_usd,
  coalesce(u.input_tokens,0)::bigint as input_tokens,
  coalesce(u.output_tokens,0)::bigint as output_tokens,
  coalesce(u.requests,0)::bigint as requests,
  c.provider_collected_at
from public.qa_openai_cost_daily c
left join public.qa_openai_agent_key_registry k on k.api_key_id=c.api_key_id and k.enabled
left join lateral (
  select sum(m.input_tokens) input_tokens,sum(m.output_tokens) output_tokens,
    sum(m.requests) requests
  from public.qa_openai_usage_minute m
  where m.api_key_id=c.api_key_id and m.project_id=c.project_id
    and (m.minute_start at time zone 'UTC')::date=c.cost_date
) u on true;

-- The operational ledger retains per-job estimates without claiming invoice attribution.
create view public.qa_agent_job_cost_observability
with (security_invoker=true) as
select j.id job_id,j.job_type agent_type,j.brand,j.market,j.status,
  j.claimed_at,j.completed_at,j.run_id,
  coalesce(sum(e.input_tokens),0)::bigint input_tokens,
  coalesce(sum(e.output_tokens),0)::bigint output_tokens,
  coalesce(sum(e.web_search_count),0)::bigint web_searches,
  coalesce(sum(e.estimated_cost_usd),0)::numeric(20,9) estimated_usd,
  r.id reservation_id,r.amount_usd reserved_max_usd,
  r.status reservation_status,r.actual_cost_usd settled_job_usd
from public.agent_jobs j
left join public.agent_ai_usage_events e
  on e.job_id=j.id or (j.run_id is not null and (e.run_id=j.run_id or e.intended_run_id=j.run_id))
left join public.agent_spend_reservations r on r.job_id=j.id
group by j.id,j.job_type,j.brand,j.market,j.status,j.claimed_at,j.completed_at,
  j.run_id,r.id,r.amount_usd,r.status,r.actual_cost_usd;

alter table public.qa_openai_agent_key_registry enable row level security;
alter table public.qa_openai_usage_minute enable row level security;
alter table public.qa_openai_cost_daily enable row level security;
revoke all on public.qa_openai_agent_key_registry,public.qa_openai_usage_minute,
  public.qa_openai_cost_daily from public,anon,authenticated;
grant select,insert,update on public.qa_openai_agent_key_registry,
  public.qa_openai_usage_minute,public.qa_openai_cost_daily to service_role;
revoke all on public.qa_openai_agent_daily_finance,
  public.qa_agent_job_cost_observability from public,anon,authenticated;
grant select on public.qa_openai_agent_daily_finance,
  public.qa_agent_job_cost_observability to service_role;
