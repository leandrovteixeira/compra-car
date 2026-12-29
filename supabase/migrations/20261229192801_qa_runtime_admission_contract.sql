-- QA only. Preserve every policy row, permit, reservation and publication contract.
do $$ begin
 if md5(pg_get_functiondef('public.qa_s28_job_start_allowed(qa_execution_policy_revisions,agent_jobs)'::regprocedure))<>'10d554d5d8ebf9f762330ebab1d2f701' then raise exception 'RUNTIME_PARALLEL_CHANGE:qa_s28_job_start_allowed';end if;
 if md5(pg_get_functiondef('public.qa_s28_flight_job_blocks(uuid[])'::regprocedure))<>'183588908ba4ff174e26559cb14240a5' then raise exception 'RUNTIME_PARALLEL_CHANGE:qa_s28_flight_job_blocks';end if;
 if md5(pg_get_functiondef('public.qa_s28_guard_agent_job()'::regprocedure))<>'dbc81d9c706612e62cb53d3c4d62c572' then raise exception 'RUNTIME_PARALLEL_CHANGE:qa_s28_guard_agent_job';end if;
 if not exists(select from public.qa_execution_policy_revisions where version=696 and mode='SUPERVISED' and day_usd=.1 and month_usd=10 and global_slots=1)
 then raise exception 'QA_696_REQUIRED';end if;
end $$;

create table public.qa_runtime_job_state (
 job_id uuid primary key references public.agent_jobs(id),
 contract jsonb not null,checked_at timestamptz not null default now(),retry_at timestamptz
);
alter table public.qa_runtime_job_state enable row level security;
revoke all on public.qa_runtime_job_state from public,anon,authenticated;
grant select,insert,update on public.qa_runtime_job_state to service_role;

create table public.qa_runtime_worker_capabilities (
 boot_at timestamptz primary key,commit_sha text not null check(commit_sha ~ '^[a-f0-9]{40}$'),
 capabilities jsonb not null,last_seen_at timestamptz not null default now(),disabled_at timestamptz
);
alter table public.qa_runtime_worker_capabilities enable row level security;
revoke all on public.qa_runtime_worker_capabilities from public,anon,authenticated;
grant select,insert,update on public.qa_runtime_worker_capabilities to service_role;
create function public.qa_runtime_register_worker(p_boot timestamptz,p_commit text)
returns void language plpgsql security definer set search_path='' as $$ begin
 if p_commit !~ '^[a-f0-9]{40}$' or p_boot>now()+interval '1 minute' then raise exception 'RUNTIME_WORKER_IDENTITY_INVALID';end if;
 insert into public.qa_runtime_worker_capabilities(boot_at,commit_sha,capabilities)
 values(p_boot,p_commit,'["RUNTIME_ADMISSION_V1","RUNTIME_SPEC_V1","RUNTIME_FAILURE_V1"]')
 on conflict(boot_at) do update set last_seen_at=now() where qa_runtime_worker_capabilities.commit_sha=p_commit;
 if to_regprocedure('public.qa_runtime_recover_stale()') is not null then perform public.qa_runtime_recover_stale();end if;
end $$;
create function public.qa_runtime_worker_ready(capability text)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.qa_runtime_worker_capabilities where disabled_at is null
  and last_seen_at>now()-interval '3 minutes' and capabilities ? capability)
$$;

-- A transient evaluation context, never a policy write. Legacy permits keep their
-- exact original scope; their presence no longer suspends unrelated normal work.
create function public.qa_runtime_planning_policy(p public.qa_execution_policy_revisions)
returns public.qa_execution_policy_revisions language plpgsql immutable set search_path='' as $$
begin p.profiles:=p.profiles-array['priceBatch','fipePilot'];return p;end $$;

create function public.qa_runtime_job_lane(j public.agent_jobs)
returns text language sql immutable set search_path='' as $$
 select case
 when j.input ? 'priceBatchApproval' or j.input#>>'{s28Planner,batchApproval}' is not null
  or j.input->>'provider' in ('vw-catalog-evidence','source-first','classified-sources','compact-match')
  or j.input ?| array['supervisedSpecSource','supervisedPdfSource','xlsMatrixStageOnly','xlsCoordinateProbeOnly',
   'xlsFusionOnly','xlsReviewPreviewOnly','specApprovedAliasFindingId','officialLeapmotorHtmlSpecProductId',
   'leapmotorConfiguratorSpec','specCarryoverFusionRunId','specDocumentInbox','specDocumentSemanticReplayRunId','specInboxConfiguratorReview',
   'brandPriceSourceRefresh','benchmarkModel','xlsMatrixProductId','specCarryoverProductId','launchWatchId','launchWatchAuditMmvId','shadowConnectorRunId','marketReconcile']
 then 'LEGACY_COMPATIBILITY'
 when j.input->>'provider' in ('flight-paid','commercial-source','runtime-spec-source','semantic-evidence',
  'canonical-cached-evidence','legacy-product-reconciliation','fipe-reference','reused-evidence','official-panel',
  'deterministic-expansion','operator-fipe')
  or (j.input->>'provider' is null and j.job_type in ('SOURCE_MONITOR','FIPE_DISCOVERY')) then 'NORMAL'
 else 'UNSUPPORTED_CAPABILITY' end
$$;

do $$ declare d text;begin
 select pg_get_functiondef('public.qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28_job_start_allowed(','FUNCTION public.qa_runtime_prev_job_start_allowed(');
end $$;

create function public.qa_runtime_job_contract(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns jsonb language plpgsql stable set search_path='' as $$
declare lane text:=public.qa_runtime_job_lane(j);controller text;reason text;recovery text;executor text;
 q public.qa_execution_policy_revisions;ok boolean:=false;paid boolean:=j.input->>'provider'='flight-paid';
begin
 executor:=case when j.input->>'provider' in ('official-panel','canonical-cached-evidence','legacy-product-reconciliation','fipe-reference') then 'DATABASE' else 'WORKER' end;
 controller:=case when j.input->>'provider'='commercial-source' then 'PRICE_INTELLIGENCE'
  when j.input->>'provider'='runtime-spec-source' then 'SPEC_INTELLIGENCE'
  when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end;
 reason:=case when p.version is distinct from (select max(version) from public.qa_execution_policy_revisions) then 'STALE_POLICY'
  when p.paused then 'GLOBAL_PAUSED' when p.mode='SHADOW' then 'SHADOW_PLAN_ONLY'
  when p.mode not in ('SUPERVISED','AUTONOMOUS') then 'GLOBAL_DISABLED'
  when j.market<>'BR' then 'MARKET_UNSUPPORTED'
  when p.global_slots<>1 or p.brand_slots<>1 then 'CONCURRENCY_POLICY_UNSUPPORTED'
  when lane='UNSUPPORTED_CAPABILITY' then lane
  when public.qa_s28_brand_policy_reason(p,j.brand,controller,paid)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   then public.qa_s28_brand_policy_reason(p,j.brand,controller,paid)
  when exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
    or exists(select from public.watcher_schedule_jobs where status='RUNNING') then 'GLOBAL_CONCURRENCY_BUSY'
  else null end;
 q:=case when lane='NORMAL' then public.qa_runtime_planning_policy(p) else p end;
 if reason is null and lane='NORMAL' and not public.qa_s28e_open(q,j) then reason:='SCHEDULE_WAIT';end if;
 if reason is null then
  if lane='LEGACY_COMPATIBILITY' and j.input->>'provider' in ('commercial-source','runtime-spec-source','flight-paid') then
   ok:=false; -- New automatic providers never inherit an unrelated historical permit.
  elsif j.input->>'provider'='runtime-spec-source' then
   ok:=j.job_type='SPEC_INTELLIGENCE' and j.input->>'revision'=p.version::text and j.created_by=p.actor_id
    and j.input->>'maximumProviderCalls'='0' and j.input->>'maximumUsd'='0' and public.qa_runtime_worker_ready('RUNTIME_SPEC_V1');
  else ok:=public.qa_runtime_prev_job_start_allowed(q,j);end if;
  if coalesce(ok,false) then reason:='ELIGIBLE';
  elsif lane='LEGACY_COMPATIBILITY' then reason:='LEGACY_SCOPED_PERMIT_REQUIRED';
  elsif paid then
   reason:=public.qa_s28i_finance(q,j.brand,(j.input->>'usd')::numeric,false,j.job_type,0);
   if reason in ('ELIGIBLE','NO_NEW_EVIDENCE') then reason:='DEPENDENCY_OR_EVIDENCE_CHANGED';end if;
  else reason:='DEPENDENCY_OR_SOURCE_REQUIRED';end if;
 end if;
 recovery:=case
  when reason='ELIGIBLE' then 'CLAIM_AND_REVALIDATE'
  when reason='SCHEDULE_WAIT' then 'NEXT_ELIGIBLE_AGENT_WINDOW'
  when reason='GLOBAL_CONCURRENCY_BUSY' then 'RUNNING_JOB_OR_WATCHER_COMPLETION'
  when reason like '%BUDGET%' or reason like '%LIMIT%' or reason like '%EXPOSURE%' then 'BUDGET_CAPACITY_OR_UNKNOWN_RECONCILIATION'
  when reason in ('GLOBAL_PAUSED','GLOBAL_DISABLED','SHADOW_PLAN_ONLY','BRAND_DISABLED','AGENT_DISABLED','STALE_POLICY') then 'AUTHORIZED_POLICY_CHANGE'
  when reason='LEGACY_SCOPED_PERMIT_REQUIRED' then 'ORIGINAL_SCOPED_COMPATIBILITY_PERMIT_OR_RETIREMENT'
  when reason='UNSUPPORTED_CAPABILITY' then 'IMPLEMENT_VERIFIED_CAPABILITY_OR_RETIRE_JOB'
  else 'CANONICAL_REVIEW_SOURCE_OR_EVIDENCE_CHANGE' end;
 return jsonb_build_object('version','RUNTIME_ADMISSION_V1','lane',lane,'controller',controller,
  'allowed',reason='ELIGIBLE','reason',reason,'recovery',recovery,'policyVersion',p.version,
  'executor',executor,'workerClaimable',reason='ELIGIBLE' and executor='WORKER',
  'financialPreflightRequired',coalesce(paid,false) or (lane='LEGACY_COMPATIBILITY' and j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
   and j.input->>'provider' is distinct from 'source-first' and j.input->>'provider' is distinct from 'classified-sources' and j.input->>'provider' is distinct from 'vw-catalog-evidence'));
exception when invalid_text_representation or numeric_value_out_of_range or invalid_parameter_value then
 return jsonb_build_object('version','RUNTIME_ADMISSION_V1','lane',lane,'controller',controller,'allowed',false,
  'reason','INVALID_FROZEN_SCOPE','recovery','REPLAN_VERIFIED_SCOPE','sqlstate',sqlstate,'policyVersion',p.version);
end $$;

create or replace function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select coalesce((public.qa_runtime_job_contract(p,j)->>'allowed')::boolean,false)
$$;

create function public.qa_runtime_queue_busy(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.agent_jobs j left join public.qa_runtime_job_state s on s.job_id=j.id
  where j.status='RUNNING' or (j.status='QUEUED' and (s.job_id is null or s.contract->>'allowed'='true')))
$$;

create function public.qa_runtime_claim_ready(p public.qa_execution_policy_revisions)
returns setof public.agent_jobs language plpgsql set search_path='' as $$
declare j public.agent_jobs;c jsonb;begin
 if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 for j in select a.* from public.agent_jobs a left join public.qa_runtime_job_state s on s.job_id=a.id
  where a.status='QUEUED' and (s.retry_at is null or s.retry_at<=now() or s.contract->>'policyVersion'<>p.version::text)
  order by case a.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 else 2 end,
   s.checked_at nulls first,a.created_at,a.id limit 4 for update of a skip locked
 loop
  c:=public.qa_runtime_job_contract(p,j);
  if c->>'executor'='DATABASE' then c:=c||'{"allowed":false,"reason":"INLINE_DATABASE_EXECUTION_ONLY","recovery":"ATOMIC_DATABASE_CONTROLLER_RECOVERY"}'::jsonb;end if;
  insert into public.qa_runtime_job_state(job_id,contract,retry_at) values(j.id,c,
   case when c->>'allowed'='true' then null else now()+interval '30 seconds' end)
  on conflict(job_id) do update set contract=excluded.contract,checked_at=now(),retry_at=excluded.retry_at;
  if c->>'workerClaimable'='true' and c->>'allowed'='true' then
   return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now() where id=j.id and status='QUEUED' returning *;
   return;
  end if;
 end loop;
end $$;

create function public.qa_runtime_assert_claim(p_job uuid,p_claimed timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions;j public.agent_jobs;c jsonb;begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed and status='RUNNING';
 c:=public.qa_runtime_job_contract(p,j);
 if c->>'allowed' is distinct from 'true' or c->>'executor' is distinct from 'WORKER' then raise exception 'RUNTIME_ADMISSION_CHANGED';end if;
 return c;
end $$;

create function public.qa_runtime_record_failure(p_job uuid,p_claimed timestamptz,p_failure jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;begin
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed for update;
 if p_failure->>'version' is distinct from 'RUNTIME_FAILURE_V1'
  or p_failure->>'failureClass' not in ('SOURCE_UNAVAILABLE','EXTRACTION_INCOMPLETE','INSUFFICIENT_EVIDENCE',
   'AMBIGUOUS_IDENTITY','BLOCKED_BUDGET','TIMEOUT','INFRASTRUCTURE_FAILURE')
  or p_failure->>'code' !~ '^[A-Z][A-Z0-9_]{2,100}$' or length(p_failure::text)>1200
 then raise exception 'RUNTIME_FAILURE_INVALID';end if;
 insert into public.qa_runtime_job_state(job_id,contract,retry_at) values(j.id,p_failure,
  case when p_failure->>'retryAfterMs' ~ '^[0-9]{1,9}$' then now()+interval '1 millisecond'*greatest(60000,(p_failure->>'retryAfterMs')::int) end)
 on conflict(job_id) do update set contract=excluded.contract,checked_at=now(),retry_at=excluded.retry_at;
 -- A receipt is appended without rewriting historical failures or financial outcome.
 update public.agent_jobs set input=input||jsonb_build_object('runtimeFailure',p_failure) where id=j.id;
end $$;

do $$ declare d text;begin
 select pg_get_functiondef('public.qa_s28_flight_job_blocks(uuid[])'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28_flight_job_blocks(','FUNCTION public.qa_runtime_prev_job_blocks(');
end $$;
create or replace function public.qa_s28_flight_job_blocks(p_jobs uuid[])
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_object_agg(j.id::text,case when c->>'executor'='DATABASE' then 'INLINE_DATABASE_EXECUTION_ONLY' when c->>'allowed'='true' then null else c->>'reason' end),'{}')
 from public.agent_jobs j cross join lateral (select p from public.qa_execution_policy_revisions p order by version desc limit 1) latest
 cross join lateral (select public.qa_runtime_job_contract(latest.p,j) c) proof
 where j.id=any(p_jobs) and j.status='QUEUED'
$$;

-- Scope-affecting inputs are immutable after insertion; telemetry and receipts may
-- be appended. This protects reuse and concurrent decisions without recharging a job.
create function public.qa_runtime_job_scope(j public.agent_jobs)
returns jsonb language sql immutable set search_path='' as $$
 select jsonb_build_array(j.job_type,j.market,j.brand,j.created_by,j.claimed_at,
  (select jsonb_object_agg(k,j.input->k) from unnest(array['provider','revision','scope','hash','usd','mmvId','productId',
    'priceBatchApproval','expectedRequestHash','frozenPrice','frozenSpec','maximumUsd','maximumProviderCalls']) k),
  (j.input->'s28Planner')-array['replanCheckpoint','replanCheckedAt','replanInputRevision','replanHistory','reviewReplanError','replanRetryAt','preflightRecovery'])
$$;
do $$ declare d text;begin
 select pg_get_functiondef('public.qa_s28_guard_agent_job()'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28_guard_agent_job(','FUNCTION public.qa_runtime_prev_guard_agent_job(');
 d:=replace(d,'if new.status=old.status and new.job_type=old.job_type then return new; end if;',
  'if new.status=old.status and new.job_type=old.job_type then
    if public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old) then raise exception ''RUNTIME_SCOPE_IMMUTABLE'';end if;
    return new; end if;');
 execute d;
end $$;

create function public.qa_runtime_guard_job_scope()
returns trigger language plpgsql security definer set search_path='' as $$ begin
 if old.status in ('QUEUED','RUNNING') and new.status=old.status
  and public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old)
 then raise exception 'RUNTIME_SCOPE_IMMUTABLE';end if;
 return new;
end $$;
create trigger qa_runtime_guard_job_scope before update of input,brand,market,created_by,claimed_at,job_type
on public.agent_jobs for each row execute function public.qa_runtime_guard_job_scope();

do $$ declare n record;begin
 for n in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_runtime_%' loop
  execute format('revoke all on function %s from public,anon,authenticated',n.sig);
  execute format('grant execute on function %s to service_role',n.sig);
 end loop;
end $$;
