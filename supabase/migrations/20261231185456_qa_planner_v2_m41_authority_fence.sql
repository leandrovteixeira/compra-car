-- QA M4.1. No V2 dispatch. Financial policy and historical ledgers are untouched.
create schema if not exists bootsy_authority;
revoke all on schema bootsy_authority from public, anon, authenticated, service_role;

create table bootsy_authority.control (
  singleton boolean primary key default true check(singleton),
  authority text not null default 'V1' check(authority = 'V1'),
  epoch bigint not null default 1 check(epoch between 1 and 9007199254740991),
  revision bigint not null default 1 check(revision between 1 and 9007199254740991),
  protocol text not null default 'PLANNER_AUTHORITY_V1' check(protocol='PLANNER_AUTHORITY_V1'),
  changed_at timestamptz not null default clock_timestamp()
);
insert into bootsy_authority.control(singleton) values(true);
create table bootsy_authority.transitions (
  revision bigint primary key,
  previous_epoch bigint not null,
  epoch bigint not null,
  authority text not null,
  reason text not null check(length(btrim(reason)) between 8 and 500),
  actor text not null,
  created_at timestamptz not null default clock_timestamp()
);
create table bootsy_authority.execution_fences (
  execution_table text not null,
  execution_id uuid not null,
  authority text not null check(authority='V1'),
  epoch bigint not null,
  created_at timestamptz not null default clock_timestamp(),
  primary key(execution_table,execution_id)
);
alter table bootsy_authority.control enable row level security;
alter table bootsy_authority.transitions enable row level security;
alter table bootsy_authority.execution_fences enable row level security;
revoke all on all tables in schema bootsy_authority from public, anon, authenticated, service_role;

-- Lock lives until the caller's transaction commits. CAS cannot overtake admission.
-- Untagged pre-M4.1 producers are explicitly V1/1, NEVER the current epoch.
create function bootsy_authority.assert_current() returns bigint
language plpgsql security definer set search_path='' as $fn$
declare h jsonb; c bootsy_authority.control; a text; e text; v text;
begin
  select * into strict c from bootsy_authority.control where singleton for share;
  h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
  if not (h ?| array['x-bootsy-protocol','x-bootsy-authority','x-bootsy-epoch']) then
    a:='V1';e:='1';v:='PLANNER_AUTHORITY_V1';
  else
    a:=h->>'x-bootsy-authority'; e:=h->>'x-bootsy-epoch';v:=h->>'x-bootsy-protocol';
  end if;
  if v is distinct from c.protocol or e is null or e !~ '^[1-9][0-9]{0,15}$'
    then raise exception 'PLANNER_AUTHORITY_TOKEN_INVALID' using errcode='55000';end if;
  if a is distinct from 'V1' then
    raise exception 'PLANNER_V2_DISPATCH_FORBIDDEN' using errcode='55000';end if;
  if a is distinct from c.authority or e::numeric is distinct from c.epoch::numeric then
    raise exception 'PLANNER_AUTHORITY_STALE' using errcode='55000';end if;
  return c.epoch;
end $fn$;

-- Administrative CAS is deliberately PRIVATE, not an API/Worker permission.
-- M4.2 must supply a separately reviewed migration before DRAINING/V2 is possible.
create function bootsy_authority.cas(p_epoch bigint,p_revision bigint,p_reason text) returns bigint
language plpgsql security definer set search_path='' as $fn$
declare c bootsy_authority.control;
begin
  if length(btrim(coalesce(p_reason,''))) not between 8 and 500
    then raise exception 'PLANNER_AUTHORITY_REASON_REQUIRED';end if;
  select * into strict c from bootsy_authority.control where singleton for update;
  if c.epoch is distinct from p_epoch or c.revision is distinct from p_revision
    then raise exception 'PLANNER_AUTHORITY_CAS_CONFLICT' using errcode='40001';end if;
  update bootsy_authority.control set epoch=epoch+1,revision=revision+1,changed_at=clock_timestamp()
    where singleton returning * into c;
  insert into bootsy_authority.transitions(revision,previous_epoch,epoch,authority,reason,actor)
    values(c.revision,p_epoch,c.epoch,c.authority,p_reason,session_user);
  return c.epoch;
end $fn$;

create function bootsy_authority.assert_execution(p_table text,p_id uuid) returns void
language plpgsql security definer set search_path='' as $fn$
declare e bigint; f bootsy_authority.execution_fences;
begin
  e:=bootsy_authority.assert_current();
  if p_id is null then raise exception 'PLANNER_AUTHORITY_EXECUTION_REQUIRED';end if;
  select * into f from bootsy_authority.execution_fences
    where execution_table=p_table and execution_id=p_id;
  if not found then
    -- Existing execution can be adopted only in its original V1/1 environment.
    -- After any epoch change adoption requires a separately certified operation.
    if e<>1 then raise exception 'PLANNER_AUTHORITY_ADOPTION_REQUIRED';end if;
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(p_table,p_id,'V1',e) on conflict do nothing;
    select * into strict f from bootsy_authority.execution_fences
      where execution_table=p_table and execution_id=p_id;
  end if;
  if f.epoch<>e then raise exception 'PLANNER_AUTHORITY_EXECUTION_STALE' using errcode='55000';end if;
end $fn$;

create function bootsy_authority.guard_execution() returns trigger
language plpgsql security definer set search_path='' as $fn$
declare e bigint; active boolean;
begin
  if tg_op='INSERT' then
    e:=bootsy_authority.assert_current();
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(tg_table_name,new.id,'V1',e) on conflict do nothing;
    perform bootsy_authority.assert_execution(tg_table_name,new.id);
  else
    active:= new.status in ('QUEUED','RUNNING','CLAIMED');
    if tg_table_name='agent_handoff_tasks' then
      active:=active or new.dispatch_enabled or new.claim_owner is distinct from old.claim_owner
        or new.lease_until is distinct from old.lease_until;
    elsif tg_table_name='agent_jobs' then
      active:=active or new.input is distinct from old.input;
    end if;
    -- Terminal settlement may finish an old execution; it grants no new work.
    if active then perform bootsy_authority.assert_execution(tg_table_name,new.id);end if;
  end if;
  return new;
end $fn$;
create trigger qa_m41_execution_fence before insert or update on public.agent_jobs
  for each row execute function bootsy_authority.guard_execution();
create trigger qa_m41_execution_fence before insert or update on public.watcher_schedule_jobs
  for each row execute function bootsy_authority.guard_execution();
create trigger qa_m41_execution_fence before insert or update on public.agent_handoff_tasks
  for each row execute function bootsy_authority.guard_execution();

create function bootsy_authority.guard_source_lease() returns trigger
language plpgsql security definer set search_path='' as $fn$
declare e bigint;
begin
  if new.lease_token is null then return new;end if;
  if tg_op='INSERT' then
    e:=bootsy_authority.assert_current();
  elsif new.lease_token is distinct from old.lease_token then
    e:=bootsy_authority.assert_current();
  elsif new.lease_expires_at is distinct from old.lease_expires_at then
    perform bootsy_authority.assert_execution('watcher_source_state',new.lease_token);
    return new;
  else return new;end if;
  insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
    values('watcher_source_state',new.lease_token,'V1',e) on conflict do nothing;
  perform bootsy_authority.assert_execution('watcher_source_state',new.lease_token);
  return new;
end $fn$;
create trigger qa_m41_source_lease_fence before insert or update on public.watcher_source_state
  for each row execute function bootsy_authority.guard_source_lease();

create function bootsy_authority.guard_finance() returns trigger
language plpgsql security definer set search_path='' as $fn$
begin
  if tg_table_name='agent_spend_reservations' and tg_op='UPDATE' then
    -- Measured spend/UNKNOWN settlement remains governed by existing validators.
    -- Moving a reservation or increasing exposure is a fresh authorization.
    if new.amount_usd is not distinct from old.amount_usd
      and new.job_id is not distinct from old.job_id
      and new.budget_key is not distinct from old.budget_key
      and new.model is not distinct from old.model
      and not (new.status='PENDING' and old.status is distinct from 'PENDING') then return new;end if;
  end if;
  if tg_table_name='qa_openai_send_decisions' then
    if new.result not in ('ALLOWED','COUNT_ALLOWED') then return new;end if;
  end if;
  perform bootsy_authority.assert_current();
  if new.job_id is not null then perform bootsy_authority.assert_execution('agent_jobs',new.job_id);end if;
  return new;
end $fn$;
create trigger qa_m41_financial_fence before insert or update on public.agent_spend_reservations
  for each row execute function bootsy_authority.guard_finance();
create trigger qa_m41_financial_fence before insert or update on public.qa_execution_authorizations
  for each row execute function bootsy_authority.guard_finance();
create trigger qa_m41_financial_fence before insert on public.qa_openai_send_decisions
  for each row execute function bootsy_authority.guard_finance();
create trigger qa_m41_financial_fence before insert or update on public.qa_supervised_price_permits
  for each row execute function bootsy_authority.guard_finance();

revoke all on all functions in schema bootsy_authority from public, anon, authenticated, service_role;
comment on schema bootsy_authority is 'M4.1 V1-only authority fence. No operational V2 dispatcher. Legacy callers pinned to V1 epoch 1.';
