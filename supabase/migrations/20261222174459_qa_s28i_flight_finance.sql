-- QA only. Preserve the single authoritative Gate on brand edits.
create or replace function public.qa_s28i_envelopes(config jsonb, cap numeric)
returns jsonb language plpgsql immutable strict set search_path='' as $$
declare a text; path text[];
begin
 if cap<=0 or jsonb_typeof(config#>'{brandPlanner,limitsByStage}') is distinct from 'object'
 then raise exception 'COST_POLICY_EDIT_INVALID';end if;
 foreach a in array array['MMV_DISCOVERY','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  path:=array['brandPlanner','limitsByStage',a];
  config:=jsonb_set(config,path,coalesce(config#>path,'{}')||jsonb_build_object(
   'maximumExposureUsd',cap,'maxInputTokens',8192,'maxOutputTokens',800,
   'maxAttempts',case when a='PRICE_INTELLIGENCE' then 2 else 1 end));
 end loop;
 return config||jsonb_build_object('jobUsd',cap);
end $$;
revoke all on function public.qa_s28i_envelopes(jsonb,numeric) from public,anon,authenticated;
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
  if p_enabled is null or p_mode is null or p_mode not in ('DISABLED','SHADOW','WATCH','SUPERVISED','AUTONOMOUS')
    or p_agents is null or exists(select from unnest(p_agents) a where a is null or public.qa_s28_controlled_agent(a) is distinct from a)
    or not exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b where b->>'key'=k)
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  select jsonb_build_object('enabled',p_enabled,'mode',p_mode,'agents',coalesce(jsonb_object_agg(a,a=any(p_agents)),'{}'::jsonb)) into cfg
    from unnest(array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) a;
  prior:=p.profiles#>array['brandControls',k];
  if prior=cfg then return p.version; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
    values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
      p.profiles||jsonb_build_object('brandControls',coalesce(p.profiles->'brandControls','{}'::jsonb)||jsonb_build_object(k,cfg),
        'operationalChange',jsonb_build_object('previousRevision',p.version,'brand',k,'before',prior,'after',cfg||jsonb_build_object('aiGate',gate))),
      p_actor,'Flight Control: configuração de marca confirmada na UX') returning version into v;
  return v;
end $function$;
CREATE OR REPLACE FUNCTION public.qa_s28_save_finance_policy(p_expected bigint, p_actor uuid, p_reason text, p_changes jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  current_policy public.qa_execution_policy_revisions;
  admission_enabled boolean;
  next_mode text;
  next_paused boolean;
  next_gate boolean;
  next_month numeric;
  next_day numeric;
  next_agent_day numeric;
  next_slots numeric;
  next_version bigint;
  job_cap numeric;
  config jsonb;
  violated_constraint text;
begin
  select enabled into strict admission_enabled from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id = p_actor and status = 'active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;

  select * into strict current_policy from public.qa_execution_policy_revisions order by version desc limit 1;
  if current_policy.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_changes) is distinct from 'object' then
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  config:=current_policy.profiles;
  if config#>>'{priceBatch,status}'='OPEN' or public.qa_s28_fipe_batch_open(current_policy) then
    raise exception 'COST_POLICY_EDIT_LOCKED';
  end if;
  job_cap:=coalesce((config->>'jobUsd')::numeric,0);
  next_mode := current_policy.mode;
  next_paused := current_policy.paused;
  next_gate := admission_enabled;
  next_month := current_policy.month_usd;
  next_day := current_policy.day_usd;
  next_agent_day := current_policy.agent_day_usd;
  next_slots := current_policy.global_slots;

  if p_changes ? 'mode' and p_changes ? 'paused'
    and p_changes - array['mode','paused','aiGate'] = '{}'::jsonb then
    next_mode := p_changes->>'mode';
    if next_mode is null or next_mode not in ('DISABLED','SHADOW','SUPERVISED','AUTONOMOUS') then
      raise exception 'COST_POLICY_MODE_DENIED';
    end if;
    if jsonb_typeof(p_changes->'paused') is distinct from 'boolean' then
      raise exception 'COST_POLICY_EDIT_INVALID';
    end if;
    next_paused := (p_changes->>'paused')::boolean;
    if p_changes ? 'aiGate' then
      if jsonb_typeof(p_changes->'aiGate') is distinct from 'boolean' then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
      next_gate:=(p_changes->>'aiGate')::boolean;
    end if;
  elsif p_changes ?& array['monthUsd','dayUsd','agentDayUsd','globalSlots','jobUsd']
    and p_changes - array['monthUsd','dayUsd','agentDayUsd','globalSlots','jobUsd'] = '{}'::jsonb then
    if exists (select 1 from jsonb_each(p_changes) e where jsonb_typeof(e.value) <> 'number') then
      raise exception 'COST_POLICY_EDIT_INVALID';
    end if;
    job_cap:=(p_changes->>'jobUsd')::numeric;
    if job_cap<=0 or job_cap> (p_changes->>'agentDayUsd')::numeric or job_cap<>trunc(job_cap,6)
      or config#>'{brandPlanner,limitsByStage}' is null then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
    config:=public.qa_s28i_envelopes(config,job_cap);
    next_month := (p_changes->>'monthUsd')::numeric;
    next_day := (p_changes->>'dayUsd')::numeric;
    next_agent_day := (p_changes->>'agentDayUsd')::numeric;
    next_slots := (p_changes->>'globalSlots')::numeric;
  else
    raise exception 'COST_POLICY_EDIT_INVALID';
  end if;

  if next_gate and job_cap<=0 then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  if next_month>10 or next_day>1 or next_agent_day>0.5 or next_slots<>1 then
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
      current_policy.brand_slots, config||jsonb_build_object('operationalChange',
        jsonb_build_object('previousRevision',current_policy.version,'before',jsonb_build_object('mode',current_policy.mode,'paused',current_policy.paused,'aiGate',admission_enabled,'jobUsd',current_policy.profiles->'jobUsd'),
          'after',jsonb_build_object('mode',next_mode,'paused',next_paused,'aiGate',next_gate,'jobUsd',job_cap))), p_actor, btrim(p_reason)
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
  update public.qa_budget_policy set enabled=next_gate,
    pilot_brand=case when next_gate then coalesce(nullif(trim(pilot_brand),''),'FLIGHT_CONTROL') else pilot_brand end where singleton;
  return next_version;
end $function$;
-- Shared preflight for the Finance view and the paid planner. No reservation in a read.
create or replace function public.qa_s28i_preflight(p public.qa_execution_policy_revisions,a text,b text)
returns jsonb language plpgsql stable set search_path='' as $$
declare pid text; c jsonb; why text; report jsonb; result text:='NO_ELIGIBLE_GAP';
begin
 why:=public.qa_s28i_finance(p,b,null,false,a,0);
 if why<>'NO_NEW_EVIDENCE' then return jsonb_build_object('reason',why);end if;
 select w.enrichment into report from public.qa_s28e_windows w where w.brand=b
 and w.enrichment->>'revision'=p.version::text and (w.enrichment->>'hour')::timestamptz=date_trunc('hour',now())
 order by w.agent limit 1;
 if report is null then return '{"reason":"WAIT_HOURLY_PASS"}';end if;
 for pid in select v.key from jsonb_each(report->'products') v
 where v.value->a->>'state'='AWAITING_SOURCE' or v.value->a->>'local'='NO_UNIQUE_CURRENT_PANEL' order by v.key loop
  c:=public.qa_s28i_candidate(a,b,pid);
  if c is null then
   if result='NO_ELIGIBLE_GAP' then result:='NO_NEW_EVIDENCE';end if;
   continue;
  end if;
  if exists(select from public.agent_jobs j where j.input->>'provider'='flight-paid' and j.input->>'scope'=c->>'scope'
    and (j.status='COMPLETED' or exists(select from public.qa_openai_send_decisions t where t.job_id=j.id and t.result='ALLOWED')))
  then result:='ALREADY_ATTEMPTED';continue;end if;
  if exists(select from public.agent_jobs j where j.input->>'provider'='flight-paid' and j.input->>'scope'=c->>'scope'
    and j.created_at>=now()-interval '1 hour') then result:='RETRY_WAIT';continue;end if;
  result:=public.qa_s28i_finance(p,b,(c->>'usd')::numeric,false,a,octet_length(c->>'wire'));
  if result='ELIGIBLE' then return jsonb_build_object('reason',result,'candidate',c-'wire','exposure',c->'usd');end if;
 end loop;
 return jsonb_build_object('reason',result);
end $$;
revoke all on function public.qa_s28i_preflight(public.qa_execution_policy_revisions,text,text) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.qa_s28_paid_plan(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b text; a text;c jsonb;
begin
 if p.paused or p.mode<>'SUPERVISED' or p.actor_id is null or not exists(select from public.qa_budget_policy where singleton and enabled)
 or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  c:=public.qa_s28_conflict(b);
  if public.qa_s28_finance_reason(p,b,(c->>'usd')::numeric,false)='ELIGIBLE'
   and not exists(select from public.agent_jobs j where j.input->>'provider'='flight-paid'
    and j.input->>'scope'=c->>'scope' and j.created_at>=now()-interval '1 hour') then
   insert into public.agent_jobs(job_type,market,brand,created_by,input)
    values('MMV_DISCOVERY','BR',b,p.actor_id,(c-'wire')||jsonb_build_object('revision',p.version,'provider','flight-paid'));
   return;
  end if;
 end loop;
 -- Restrict paid work to the current hourly pass. Respect independent stage switches.
 foreach a in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
   c:=public.qa_s28i_preflight(p,a,b)->'candidate';
   if c is not null then
    insert into public.agent_jobs(job_type,market,brand,created_by,input)
    values(a,'BR',b,p.actor_id,c||jsonb_build_object('revision',p.version,'provider','flight-paid'));
    return;
   end if;
  end loop;
 end loop;
end $function$;
CREATE OR REPLACE FUNCTION public.qa_s28_finance_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;u record;c jsonb;b text;last_job record;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into u from public.qa_s28_window_usage('MMV_DISCOVERY');
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  c:=public.qa_s28_conflict(b);
  exit when c is not null;
 end loop;
 select j.id,j.job_type,j.status,t.input_tokens,t.output_tokens,s.status reservation_state,
 coalesce(j.input#>'{mmvFlight,diagnostic}',j.error->'technical',r.summary->'technical') diagnostic,t.total_tokens,t.estimated_cost_usd,r.summary->>'assessment' assessment into last_job
 from public.agent_jobs j left join public.agent_runs r on r.id=j.run_id
 left join public.agent_spend_reservations s on s.job_id=j.id
 left join public.agent_ai_usage_events t on t.job_id=j.id where j.input->>'provider'='flight-paid' order by j.created_at desc limit 1;
 return jsonb_build_object('version',p.version,'day',u.day_used,'month',u.month_used,'agent',u.agent_used,
 'candidate',c->>'label','exposure',c->'usd','state',public.qa_s28_finance_reason(p,b,(c->>'usd')::numeric,false),
 'stages',(select jsonb_agg(jsonb_build_object('agent',a,'cap',p.profiles#>array['brandPlanner','limitsByStage',a,'maximumExposureUsd'],
  'used',(select agent_used from public.qa_s28_window_usage(a)),
  'brands',coalesce((select jsonb_agg(jsonb_build_object('brand',key)||(public.qa_s28i_preflight(p,a,key)-'candidate') order by key)
   from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true'),'[]'::jsonb)) order by a desc)
  from unnest(array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) a),
 'lastAgent',last_job.job_type,'lastJob',last_job.id,'lastStatus',last_job.status,'tokens',last_job.total_tokens,'cost',last_job.estimated_cost_usd,
 'assessment',last_job.assessment,'reservationState',last_job.reservation_state,
 'inputTokens',last_job.input_tokens,'outputTokens',last_job.output_tokens,
 'technicalCode',last_job.diagnostic->>'code','http',last_job.diagnostic->'http',
 'providerCode',coalesce(last_job.diagnostic->>'providerCode',last_job.diagnostic->>'providerType',last_job.diagnostic->>'transportCode'),
 'requestId',last_job.diagnostic->>'requestId','responseId',last_job.diagnostic->>'responseId')||
 (select jsonb_build_object('pending',count(*) filter(where status='PENDING'),'unknown',count(*) filter(where status='UNKNOWN'))
 from public.agent_spend_reservations where budget_key like 'qa:%' and created_at>=coalesce(
 (select cutoff_at from public.qa_financial_baseline where singleton),'-infinity'::timestamptz));
end $function$;
-- Append a technical revision. Existing policy ownership is inherited, not a new UX action.
do $$
declare p public.qa_execution_policy_revisions; gate boolean; cap numeric;
begin
 select enabled into strict gate from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 cap:=(p.profiles->>'jobUsd')::numeric;
 if p.version<>657 or p.mode<>'SUPERVISED' or p.paused or gate is not true or p.global_slots<>1
 or cap is distinct from 0.10 or p.day_usd<>0.1 or p.month_usd<>10 or p.agent_day_usd<>0.1
 or (select profiles#>>'{operationalChange,after,aiGate}' from public.qa_execution_policy_revisions
 where profiles#>'{operationalChange,after,aiGate}' is not null order by version desc limit 1) is distinct from 'true'
 or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED'))
 then raise exception 'CHECK_CURRENT_POLICY_BEFORE_REPAIR';end if;
 insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
 values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
 public.qa_s28i_envelopes(p.profiles,cap)||jsonb_build_object('operationalChange',jsonb_build_object(
 'previousRevision',p.version,'source','S28I_QA_MIGRATION','before',p.profiles#>'{brandPlanner,limitsByStage}',
 'after',jsonb_build_object('mode',p.mode,'paused',p.paused,'aiGate',gate,'jobUsd',cap))),
 p.actor_id,'Sprint 28I QA migration. Inherited policy owner and Gate. Apply existing job cap to Spec and Price.');
end $$;
