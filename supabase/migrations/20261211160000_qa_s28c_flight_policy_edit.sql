-- QA only. The 28A revision and admission locks remain the source of truth.
-- The initial revision remains untouched. The constraint owns the administrative envelope.
set local lock_timeout = '5s';

alter table public.qa_execution_policy_revisions
  drop constraint qa_execution_policy_revisions_month_usd_check,
  drop constraint qa_execution_policy_revisions_day_usd_check,
  drop constraint qa_execution_policy_revisions_agent_day_usd_check,
  drop constraint qa_execution_policy_revisions_global_slots_check,
  add constraint qa_execution_policy_revisions_admin_envelope_check check (
    month_usd between .000001 and 2000
    and day_usd between .000001 and 60
    and agent_day_usd between .000001 and 20
    and agent_day_usd <= day_usd and day_usd <= month_usd
    and global_slots between 1 and 6
  );

-- Profile-only revisions must carry forward the financial policy.
create or replace function public.qa_s28_record_policy(
  p_expected bigint, p_profile jsonb, p_actor uuid, p_reason text
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  current_policy public.qa_execution_policy_revisions;
  next_version bigint;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict current_policy from public.qa_execution_policy_revisions order by version desc limit 1;
  if p_expected is distinct from current_policy.version then raise exception 'COST_POLICY_STALE'; end if;
  if jsonb_typeof(p_profile) is distinct from 'object' then raise exception 'COST_POLICY_PROFILE_INVALID'; end if;
  insert into public.qa_execution_policy_revisions(
    mode, paused, month_usd, day_usd, agent_day_usd, global_slots, brand_slots, profiles, actor_id, reason
  ) values (
    'SHADOW', true, current_policy.month_usd, current_policy.day_usd, current_policy.agent_day_usd,
    current_policy.global_slots, current_policy.brand_slots, p_profile, p_actor, p_reason
  ) returning version into next_version;
  return next_version;
end $$;

create function public.qa_s28_edit_flight_policy(
  p_expected bigint, p_actor uuid, p_reason text, p_changes jsonb
) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  current_policy public.qa_execution_policy_revisions;
  admission_enabled boolean;
  next_mode text;
  next_paused boolean;
  next_month numeric;
  next_day numeric;
  next_agent_day numeric;
  next_slots numeric;
  next_version bigint;
  violated_constraint text;
begin
  select enabled into strict admission_enabled from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id = p_actor and status = 'active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;

  select * into strict current_policy from public.qa_execution_policy_revisions order by version desc limit 1;
  if current_policy.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if admission_enabled or current_policy.mode not in ('DISABLED','SHADOW') then
    raise exception 'COST_POLICY_EDIT_LOCKED';
  end if;
  if p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_changes) is distinct from 'object' then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  next_mode := current_policy.mode;
  next_paused := current_policy.paused;
  next_month := current_policy.month_usd;
  next_day := current_policy.day_usd;
  next_agent_day := current_policy.agent_day_usd;
  next_slots := current_policy.global_slots;

  if p_changes ? 'mode' and p_changes ? 'paused'
    and p_changes - array['mode','paused'] = '{}'::jsonb then
    next_mode := p_changes->>'mode';
    if next_mode is null or next_mode not in ('DISABLED','SHADOW') then
      raise exception 'COST_POLICY_MODE_DENIED';
    end if;
    if jsonb_typeof(p_changes->'paused') is distinct from 'boolean' then
      raise exception 'COST_POLICY_EDIT_INVALID';
    end if;
    next_paused := (p_changes->>'paused')::boolean;
  elsif p_changes ?& array['monthUsd','dayUsd','agentDayUsd','globalSlots']
    and p_changes - array['monthUsd','dayUsd','agentDayUsd','globalSlots'] = '{}'::jsonb then
    if exists (select 1 from jsonb_each(p_changes) e where jsonb_typeof(e.value) <> 'number') then
      raise exception 'COST_POLICY_EDIT_INVALID';
    end if;
    next_month := (p_changes->>'monthUsd')::numeric;
    next_day := (p_changes->>'dayUsd')::numeric;
    next_agent_day := (p_changes->>'agentDayUsd')::numeric;
    next_slots := (p_changes->>'globalSlots')::numeric;
  else
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  -- Check input precision before the column casts could round it.
  if next_slots <> trunc(next_slots)
    or next_month <> trunc(next_month,6) or next_day <> trunc(next_day,6)
    or next_agent_day <> trunc(next_agent_day,6) then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  begin
    insert into public.qa_execution_policy_revisions(
      mode, paused, month_usd, day_usd, agent_day_usd, global_slots, brand_slots, profiles, actor_id, reason
    ) values (
      next_mode, next_paused, next_month, next_day, next_agent_day, next_slots::integer,
      current_policy.brand_slots, current_policy.profiles, p_actor, btrim(p_reason)
    ) returning version into next_version;
  exception
    when numeric_value_out_of_range then raise exception 'COST_POLICY_EDIT_INVALID';
    when check_violation then
      get stacked diagnostics violated_constraint = CONSTRAINT_NAME;
      if violated_constraint = 'qa_execution_policy_revisions_admin_envelope_check' then
        raise exception 'COST_POLICY_EDIT_INVALID';
      end if;
      raise;
  end;
  return next_version;
end $$;
revoke all on function public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb) to service_role;
