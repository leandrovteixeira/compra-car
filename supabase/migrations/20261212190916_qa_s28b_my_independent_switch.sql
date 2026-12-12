-- Completed upstream evidence does not require its agent switch to stay ON.
-- Each entry still requires its own switch and existing planner stage.
CREATE OR REPLACE FUNCTION public.qa_s28_fipe_batch_ready(p qa_execution_policy_revisions)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(public.qa_s28_fipe_batch_open(p) and p.mode='DISABLED' and not p.paused
    and p.global_slots=1 and p.brand_slots=1
    and not exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
      where not public.qa_s28_agent_enabled(p.profiles,coalesce(e->>'agent','FIPE_DISCOVERY'))
        or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? coalesce(e->>'agent','FIPE_DISCOVERY'),false))
    and exists(select from public.qa_budget_policy where singleton and not enabled),false)
$function$;
CREATE OR REPLACE FUNCTION public.qa_s28_authorize_fipe_batch(p_expected bigint, p_actor uuid, p_approval uuid, p_entries jsonb, p_reason text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; v bigint; item jsonb; receipt jsonb; stage text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_entries) is distinct from 'array'
  then raise exception 'FIPE_BATCH_INVALID'; end if;
  if jsonb_array_length(p_entries) not between 1 and 11
    or (select count(distinct e->>'mmvId') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries)
  then raise exception 'FIPE_BATCH_INVALID'; end if;
  if p.mode not in ('DISABLED','SHADOW') or not p.paused or p.global_slots<>1 or p.brand_slots<>1
    or public.qa_s28_fipe_batch_open(p)
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.agent_spend_reservations where budget_key like 'qa:%' and status='PENDING')
    or exists(select from public.qa_supervised_price_permits where policy_version=p.version)
    or exists(select from public.qa_execution_policy_revisions where profiles#>>'{fipePilot,approval}'=p_approval::text)
  then raise exception 'FIPE_BATCH_NOT_ISOLATED'; end if;
  for item in select value from jsonb_array_elements(p_entries) loop
    if not coalesce(item->>'mmvId' ~ '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$',false)
      or not coalesce(item->>'evidenceVersion' ~ '^[a-f0-9]{32}$',false)
    then raise exception 'FIPE_BATCH_INVALID_ENTRY'; end if;
    stage:=coalesce(item->>'agent','FIPE_DISCOVERY');
    if stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR')
      or not public.qa_s28_agent_enabled(p.profiles,stage)
      or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false)
    then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    receipt:=public.qa_s28b_fipe_proposal((item->>'mmvId')::uuid);
    if stage='PRODUCT_YEAR' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',receipt->'target',null);
      if receipt->>'eligibility' is distinct from 'true' then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
      receipt:=receipt||jsonb_build_object('eligibility','ELIGIBLE','reviewBlocked',false);
    end if;
    if not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false)
      or receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion'
      or receipt->>'eligibility' is distinct from 'ELIGIBLE'
      or receipt->>'reviewBlocked' is distinct from 'false'
      or nullif(btrim(receipt#>>'{target,model}'),'') is null
      or nullif(btrim(receipt#>>'{target,version}'),'') is null
    then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('fipePilot',jsonb_build_object(
      'kind','BATCH','status','OPEN','approval',p_approval,'actorId',p_actor,'entries',p_entries)),
    p_actor,btrim(p_reason)) returning version into v;
  return v;
end $function$;

