-- QA only: extend the existing batch authorizer to permit a singleton SX.
-- Existing envelopes, slots, financial admission, Gate and closure remain authoritative.
create or replace function public.qa_s28_authorize_price_batch(
  p_expected bigint,p_actor uuid,p_approval uuid,p_entries jsonb,p_reason text
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; version_open bigint; capacity numeric;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_entries) is distinct from 'array'
  then raise exception 'PRICE_BATCH_INVALID'; end if;
  if jsonb_array_length(p_entries) not in (1,2) or
    (jsonb_array_length(p_entries)=1 and p_entries#>>'{0,target,productId}' is distinct from '1233') or
    (select count(distinct e#>>'{target,productId}') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries)
    or exists(select from jsonb_array_elements(p_entries) e where not public.qa_s28_price_batch_entry_valid(e))
  then raise exception 'PRICE_BATCH_STALE_SCOPE'; end if;
  if p.mode<>'DISABLED' or not p.paused or p.global_slots<>1 or p.brand_slots<>1
    or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5
    or public.qa_s28_fipe_batch_open(p)
    or not public.qa_s28_agent_enabled(p.profiles,'PRICE_INTELLIGENCE')
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or not exists(select from public.qa_financial_baseline where singleton)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.agent_spend_reservations where budget_key like 'qa:%' and status='PENDING')
    or exists(select from public.qa_execution_policy_revisions where profiles#>>'{priceBatch,approval}'=p_approval::text)
  then raise exception 'PRICE_BATCH_NOT_ISOLATED'; end if;
  select least(p.day_usd-u.day_used,p.month_usd-u.month_used,p.agent_day_usd-u.agent_used,
    coalesce(public.qa_s28_key_available('qa:BR:KIA:PRICE_INTELLIGENCE'),0))
    into capacity from public.qa_s28_window_usage('PRICE_INTELLIGENCE') u;
  if capacity<.022640 then raise exception 'COST_BUDGET_EXHAUSTED'; end if;

  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('SUPERVISED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object(
      'priceCompact',jsonb_build_object('model','gpt-5.6-luna','inputTokens',20000,'outputTokens',1100,
        'inputUsdPerMillion',1,'outputUsdPerMillion',2.4,'marginBasisPoints',2000,'maximumUsd',.022640),
      'priceBatch',jsonb_build_object('status','OPEN','approval',p_approval,'actorId',p_actor,
        'entries',p_entries,'expiresAt',clock_timestamp()+interval '15 minutes',
        'previousPriceCompact',p.profiles->'priceCompact',
        'previousPilotBrand',(select pilot_brand from public.qa_budget_policy where singleton))),
    p_actor,btrim(p_reason)) returning version into version_open;
  update public.qa_budget_policy set enabled=true,pilot_brand='KIA' where singleton;
  return version_open;
end $$;
