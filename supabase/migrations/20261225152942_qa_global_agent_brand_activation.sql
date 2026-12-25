-- QA only. Activation = global agent switch AND brand switch; other guards unchanged.
CREATE OR REPLACE FUNCTION public.qa_s28_brand_policy_reason(p qa_execution_policy_revisions, p_brand text, p_agent text, p_paid boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare b jsonb:=p.profiles#>array['brandControls',public.qa_s28f_key(p_brand)];
begin
  if p.paused then return 'GLOBAL_PAUSED'; end if;
  if p.mode='DISABLED' then return 'GLOBAL_DISABLED'; end if;
  if p.mode='SHADOW' then return 'SHADOW_PLAN_ONLY'; end if;
  if b is null or b->>'enabled' is distinct from 'true' then return 'BRAND_DISABLED'; end if;
  if not public.qa_s28_agent_enabled(p.profiles,p_agent) then return 'AGENT_DISABLED'; end if;
  return 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_edit_brand_control(p_expected bigint, p_actor uuid, p_brand text, p_enabled boolean, p_mode text, p_agents text[])
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; k text:=public.qa_s28f_key(p_brand); cfg jsonb; prior jsonb; gate boolean; v bigint;
begin
  select enabled into strict gate from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_enabled is null or not exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b where b->>'key'=k)
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  -- Deprecated mode/agents arguments are ignored for rolling-client compatibility.
  cfg:=jsonb_build_object('enabled',p_enabled);
  prior:=p.profiles#>array['brandControls',k];
  if prior=cfg then return p.version; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
    values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
      p.profiles||jsonb_build_object('brandControls',coalesce(p.profiles->'brandControls','{}'::jsonb)||jsonb_build_object(k,cfg),
        'operationalChange',jsonb_build_object('previousRevision',p.version,'brand',k,'before',prior,'after',cfg||jsonb_build_object('aiGate',gate))),
      p_actor,'Flight Control: configuração de marca confirmada na UX') returning version into v;
  if k='BAIC' then
    update public.brand_connector_targets set enabled=p_enabled,updated_at=now()
    where market='BR' and brand_key='baic' and brand='BAIC';
    if p_enabled then
      -- Reviewed static bootstrap URLs, independent of agent proposals.
      insert into public.brand_connectors(target_id,version,status,fingerprint,allowed_domains,source_entries)
      select t.id,1,'ACTIVE','1c880f03a3376c4c36bb8ff0b424d7bec754baa3863f9c953497b9f553d9582b',
       array['baicauto.com.br'],'[{"url":"https://www.baicauto.com.br/","priority":1,"type":"MODEL_INDEX"},{"url":"https://www.baicauto.com.br/veiculos/arcfox-t1","priority":2,"type":"MODEL_PAGE"},{"url":"https://www.baicauto.com.br/veiculos/arcfox-t5","priority":3,"type":"MODEL_PAGE"}]'::jsonb
      from public.brand_connector_targets t where t.market='BR' and t.brand_key='baic' and t.enabled
       and not exists(select from public.brand_connectors c where c.target_id=t.id);
    end if;
  end if;
  return v;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_toggle_flight_control(p_expected bigint, p_actor uuid, p_kind text, p_key text, p_enabled boolean)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; cfg jsonb; agents text[]; mode text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_enabled is null or p_key is null or p_kind is null then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  if p_kind='agent' then
    return public.qa_s28_edit_agent_control(p_expected,p_actor,'Flight Control: switch de agente salvo diretamente',p_key,p_enabled);
  elsif p_kind='brand' then
    return public.qa_s28_edit_brand_control(p_expected,p_actor,p_key,p_enabled,null,null);
  end if;
  raise exception 'COST_POLICY_EDIT_INVALID';
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_job_blocks(p_jobs uuid[])
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_object_agg(j.id::text,case
    when public.qa_s28_job_start_allowed(latest.p,j) then case when (public.qa_s28e_open(latest.p,j) or public.qa_s28_fipe_batch_open(latest.p) or coalesce((latest.p).profiles#>>'{priceBatch,status}'='OPEN',false)) then null else 'SCHEDULE_WAIT' end
    when (latest.p).paused then 'GLOBAL_PAUSED'
    when (latest.p).mode='DISABLED' then 'GLOBAL_DISABLED'
    when (latest.p).mode='SHADOW' then 'SHADOW_PLAN_ONLY'
    when not public.qa_s28_agent_enabled((latest.p).profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end) then 'AGENT_DISABLED'
    when (latest.p).profiles#>>array['brandControls',public.qa_s28f_key(j.brand),'enabled'] is distinct from 'true' then 'BRAND_DISABLED'
    when not exists(select from public.qa_budget_policy where singleton and enabled)
      and j.job_type not in ('FIPE_DISCOVERY','SOURCE_MONITOR') and not (((j.job_type='BRAND_CONNECTOR' and j.input->>'brandIdentitySourceRunId' in
          (select ar.id::text from public.agent_runs ar where ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market))
        or (j.job_type='MMV_DISCOVERY' and exists(select from public.agent_runs ar
          where ar.id::text=j.input->>'classifiedBrandRunId' and ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market
            and ar.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
            and ar.input->>'classificationFingerprint'=j.input#>>'{s28Planner,evidenceVersion}')))
        and j.brand='Ford' and j.market='BR' and j.input->>'provider'='classified-sources') and not (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand)))) and j.input->>'provider' is distinct from 'reused-evidence'
      and j.input->>'provider' is distinct from 'source-first' then 'AI_GATE_OFF'
    else 'DEPENDENCY_OR_ADMISSION_REQUIRED' end),'{}'::jsonb)
  from public.agent_jobs j cross join lateral (select p from public.qa_execution_policy_revisions p order by version desc limit 1) latest
  where j.id=any(p_jobs) and j.status='QUEUED';
$function$
;
do $migration$
declare p public.qa_execution_policy_revisions; brands jsonb; v bigint;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select jsonb_object_agg(key,value-'agents'-'mode') into brands from jsonb_each(p.profiles->'brandControls');
 if brands is distinct from p.profiles->'brandControls' then
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
  values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
   p.profiles||jsonb_build_object('brandControls',brands,'activationContract',
    jsonb_build_object('revision','GLOBAL_AGENT_BRAND_V1','previousRevision',p.version)),
   p.actor_id,'QA migration: activation uses global agent and brand switches; legacy matrix retired')
  returning version into v;
 end if;
end $migration$;
notify pgrst,'reload schema';
