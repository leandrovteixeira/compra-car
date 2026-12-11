-- QA only. The 28A revision and admission locks remain the source of truth.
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

  -- Keep the approved 28A envelope. Display scales are independent of these bounds.
  if next_month not between .000001 and 100 or next_day not between .000001 and 3
    or next_agent_day not between .000001 and 1 or next_slots not between 1 and 3
    or next_agent_day > next_day or next_day > next_month or next_slots <> trunc(next_slots)
    or next_month <> trunc(next_month,6) or next_day <> trunc(next_day,6)
    or next_agent_day <> trunc(next_agent_day,6) then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  insert into public.qa_execution_policy_revisions(
    mode, paused, month_usd, day_usd, agent_day_usd, global_slots, brand_slots, profiles, actor_id, reason
  ) values (
    next_mode, next_paused, next_month, next_day, next_agent_day, next_slots::integer,
    current_policy.brand_slots, current_policy.profiles, p_actor, btrim(p_reason)
  ) returning version into next_version;
  return next_version;
end $$;
revoke all on function public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28_edit_flight_policy(bigint,uuid,text,jsonb) to service_role;
