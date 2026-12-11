-- QA only. Keep the cumulative ledger counter for settlement and audit.
-- Only QA's shared admission applies a cutoff and independently enforces the key cap.
alter table public.agent_spend_budgets drop constraint agent_spend_budgets_check;
alter table public.agent_spend_budgets add constraint agent_spend_budgets_check
  check (budget_key like 'qa:%' or reserved_usd<=cap_usd);

create function public.qa_s28_key_available(p_budget_key text)
returns numeric language sql stable security invoker set search_path='' as $$
  select greatest(0,b.cap_usd-case when baseline.cutoff_at is null then b.reserved_usd
    else coalesce((
      select sum(greatest(o.confirmed_usd,case when r.status='COMPLETED'
        then coalesce(r.actual_cost_usd,r.amount_usd) else r.amount_usd end))
      from public.agent_spend_reservations r
      left join public.qa_budget_overage_evidence o on o.reservation_id=r.id
      where r.budget_key=b.budget_key and r.created_at>=baseline.cutoff_at
        and (r.status<>'COMPLETED' or r.actual_cost_usd is null or
          r.created_at>=date_trunc('month',statement_timestamp(),'UTC'))
    ),0) end)
  from public.agent_spend_budgets b
  left join public.qa_financial_baseline baseline on baseline.singleton
  where b.budget_key=p_budget_key and b.budget_key like 'qa:%';
$$;
revoke all on function public.qa_s28_key_available(text) from public,anon,authenticated;
grant execute on function public.qa_s28_key_available(text) to service_role;

CREATE OR REPLACE FUNCTION public.agent_spend_reserve(p_budget_key text, p_model text, p_amount_usd numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_cap numeric; v_reserved numeric; v_id uuid;
begin
  if p_budget_key like 'qa:%' and exists(select 1 from public.qa_financial_baseline where singleton)
    then raise exception 'COST_SHARED_ADMISSION_REQUIRED'; end if;
  if p_budget_key is null or length(p_budget_key) not between 1 and 120
     or p_model is null or length(p_model) not between 1 and 120
     or p_amount_usd is null or p_amount_usd <= 0 then
    raise exception 'COST_INVALID_RESERVATION';
  end if;
  select cap_usd, reserved_usd into v_cap, v_reserved
  from public.agent_spend_budgets where budget_key = p_budget_key for update;
  if not found then raise exception 'COST_BUDGET_NOT_CONFIGURED'; end if;
  if v_reserved + p_amount_usd > v_cap then raise exception 'COST_BUDGET_EXHAUSTED'; end if;
  update public.agent_spend_budgets set reserved_usd = reserved_usd + p_amount_usd
    where budget_key = p_budget_key;
  insert into public.agent_spend_reservations (budget_key, model, amount_usd)
    values (p_budget_key, p_model, p_amount_usd) returning id into v_id;
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.agent_spend_reserve_remaining(p_budget_key text, p_model text, p_max_amount_usd numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_cap numeric;
  v_reserved numeric;
  v_amount numeric;
  v_id uuid;
begin
  if p_budget_key like 'qa:%' and exists(select 1 from public.qa_financial_baseline where singleton)
    then raise exception 'COST_SHARED_ADMISSION_REQUIRED'; end if;
  if p_budget_key is null or p_budget_key not like 'qa:%'
     or length(p_budget_key) not between 1 and 120
     or p_model is null or length(p_model) not between 1 and 120
     or p_max_amount_usd is null or p_max_amount_usd<=0
     or p_max_amount_usd>2 then
    raise exception 'COST_INVALID_RESERVATION';
  end if;

  select cap_usd,reserved_usd into v_cap,v_reserved
  from public.agent_spend_budgets where budget_key=p_budget_key for update;
  if not found then raise exception 'COST_BUDGET_NOT_CONFIGURED'; end if;

  v_amount=least(p_max_amount_usd,v_cap-v_reserved);
  if v_amount<0.01 then raise exception 'COST_BUDGET_EXHAUSTED'; end if;

  update public.agent_spend_budgets
    set reserved_usd=reserved_usd+v_amount
  where budget_key=p_budget_key;
  insert into public.agent_spend_reservations (budget_key,model,amount_usd)
    values (p_budget_key,p_model,v_amount) returning id into v_id;

  return jsonb_build_object('id',v_id,'reservedUsd',v_amount);
end $function$;

CREATE OR REPLACE FUNCTION public.qa_agent_spend_admit_job(p_job_id uuid, p_budget_key text, p_model text, p_max_amount_usd numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs; existing public.agent_spend_reservations; admission jsonb; reservation_id uuid;
begin
  select * into j from public.agent_jobs where id=p_job_id for update;
  if not found or j.status<>'RUNNING' or p_model is distinct from j.job_type
    or p_budget_key is distinct from concat('qa:',upper(j.market),':',
      regexp_replace(upper(btrim(j.brand)),'\s+',' ','g'),':',j.job_type)
  then raise exception 'COST_INVALID_SCOPE'; end if;
  select * into existing from public.agent_spend_reservations where job_id=p_job_id;
  if found then
    -- A worker replay cannot prove the original attempt never reached the provider.
    raise exception 'COST_JOB_ALREADY_ADMITTED';
  end if;
  if exists(select 1 from public.qa_financial_baseline where singleton) then
    if p_max_amount_usd is null or p_max_amount_usd<=0 or p_max_amount_usd>2
      or p_max_amount_usd<>round(p_max_amount_usd,6)
    then raise exception 'COST_INVALID_RESERVATION'; end if;
    perform 1 from public.agent_spend_budgets where budget_key=p_budget_key for update;
    if not found then raise exception 'COST_BUDGET_NOT_CONFIGURED'; end if;
    if public.qa_s28_key_available(p_budget_key)<p_max_amount_usd
      then raise exception 'COST_BUDGET_EXHAUSTED'; end if;

    update public.agent_spend_budgets set reserved_usd=reserved_usd+p_max_amount_usd
      where budget_key=p_budget_key;
    insert into public.agent_spend_reservations(budget_key,model,amount_usd,job_id,created_at)
      values(p_budget_key,p_model,p_max_amount_usd,p_job_id,clock_timestamp())
      returning id into reservation_id;
    return jsonb_build_object('id',reservation_id,'reservedUsd',p_max_amount_usd);
  end if;

  admission:=public.agent_spend_reserve_remaining(p_budget_key,p_model,p_max_amount_usd);
  update public.agent_spend_reservations set job_id=p_job_id where id=(admission->>'id')::uuid;
  return admission;
end $function$;

-- The low-level job reservation is internal to the policy-aware entry point.
revoke execute on function public.qa_agent_spend_admit_job(uuid,text,text,numeric)
  from public,anon,authenticated,service_role;

create function public.qa_s28_window_usage(p_model text)
returns table(day_used numeric,month_used numeric,agent_used numeric)
language sql stable security invoker set search_path='' as $$
  with bounds as (
    select date_trunc('day',statement_timestamp(),'UTC') day_start,
      date_trunc('month',statement_timestamp(),'UTC') month_start
  ), exposure as (
    select r.*,greatest(o.confirmed_usd,case when r.status='COMPLETED' and r.actual_cost_usd is not null
      then r.actual_cost_usd else r.amount_usd end) charge,
      r.status<>'COMPLETED' or r.actual_cost_usd is null unresolved
    from public.agent_spend_reservations r left join public.qa_budget_overage_evidence o on o.reservation_id=r.id
    where r.budget_key like 'qa:%'
      and r.created_at>=coalesce((select cutoff_at from public.qa_financial_baseline where singleton),'-infinity'::timestamptz)
  )
  select coalesce(sum(charge) filter(where unresolved or created_at>=bounds.day_start),0),
    coalesce(sum(charge) filter(where unresolved or created_at>=bounds.month_start),0),
    coalesce(sum(charge) filter(where model=p_model and (unresolved or created_at>=bounds.day_start)),0)
  from exposure cross join bounds;
$$;
revoke all on function public.qa_s28_window_usage(text) from public,anon,authenticated;
grant execute on function public.qa_s28_window_usage(text) to service_role;

CREATE OR REPLACE FUNCTION public.qa_s28_admit_job(p_job_id uuid, p_budget_key text, p_model text, p_max_amount_usd numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  policy public.qa_budget_policy;
  job public.agent_jobs;
  day_used numeric; month_used numeric; agent_used numeric;
  active_jobs bigint; active_brand bigint;
  available numeric; reason text; result jsonb; limits jsonb;
  current_revision public.qa_execution_policy_revisions;
begin
  select * into strict policy from public.qa_budget_policy where singleton for update;
  if not policy.enabled then
    if exists(select 1 from public.qa_financial_baseline where singleton)
      then return jsonb_build_object('blocked','COST_POLICY_NOT_ACTIVE'); end if;
    return public.qa_agent_spend_admit_job(p_job_id,p_budget_key,p_model,p_max_amount_usd);
  end if;
  select * into strict job from public.agent_jobs where id=p_job_id for update;
  if job.status<>'RUNNING' or p_model is distinct from job.job_type
    or p_max_amount_usd is null or p_max_amount_usd<=0 or p_max_amount_usd>2
  then raise exception 'COST_INVALID_SCOPE'; end if;
  select usage.day_used,usage.month_used,usage.agent_used
    into day_used,month_used,agent_used from public.qa_s28_window_usage(p_model) usage;
  select count(*),count(*) filter(where upper(btrim(j.brand))=upper(btrim(job.brand)))
    into active_jobs,active_brand from public.agent_spend_reservations r
    join public.agent_jobs j on j.id=r.job_id
    where r.budget_key like 'qa:%' and r.status='PENDING';
  select * into current_revision from public.qa_execution_policy_revisions order by version desc limit 1;
  limits:=to_jsonb(current_revision);
  if limits is null or limits->>'mode' is distinct from 'SUPERVISED'
    or limits->>'paused' is distinct from 'false'
  then raise exception 'COST_POLICY_NOT_ACTIVE'; end if;
  available:=least((limits->>'day_usd')::numeric-day_used,
    (limits->>'month_usd')::numeric-month_used,(limits->>'agent_day_usd')::numeric-agent_used);
  reason:=case
    when exists(select 1 from public.qa_financial_baseline where singleton)
      and not coalesce(public.qa_s28_job_start_allowed(current_revision,job),false)
      then 'COST_JOB_NOT_PERMITTED'
    when exists(select 1 from public.agent_spend_reservations where job_id=p_job_id) then 'COST_JOB_ALREADY_ADMITTED'
    when upper(btrim(job.brand))<>upper(btrim(policy.pilot_brand)) then 'COST_PILOT_SCOPE_DENIED'
    when available<p_max_amount_usd then 'COST_BUDGET_EXHAUSTED'
    when active_jobs>=(limits->>'global_slots')::integer
      or active_brand>=(limits->>'brand_slots')::integer then 'COST_CONCURRENCY_LIMIT'
  end;
  if reason is null then
    begin
      result:=public.qa_agent_spend_admit_job(p_job_id,p_budget_key,p_model,p_max_amount_usd);
      if (result->>'reservedUsd')::numeric<p_max_amount_usd then
        raise exception 'COST_BUDGET_EXHAUSTED';
      end if;
    exception when raise_exception then
      if sqlerrm not in ('COST_BUDGET_EXHAUSTED','COST_BUDGET_NOT_CONFIGURED','COST_JOB_ALREADY_ADMITTED') then raise; end if;
      reason:=sqlerrm;
      result:=null;
    end;
  end if;
  insert into public.qa_budget_admission_events(job_id,reservation_id,reason)
    values(p_job_id,(result->>'id')::uuid,coalesce(reason,'ADMITTED'));
  return coalesce(result,jsonb_build_object('blocked',reason));
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_permit_price(p_job uuid, p_expected bigint, p_actor uuid, p_reason text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; j public.agent_jobs; v bigint;
  b public.qa_financial_baseline; profile jsonb; available numeric;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  select * into strict b from public.qa_financial_baseline where singleton;
  select * into strict j from public.agent_jobs where id=p_job for update;
  if p.version is distinct from p_expected or p.mode<>'SHADOW' or not p.paused
    or j.status<>'QUEUED' or j.market<>'BR' or j.job_type<>'PRICE_INTELLIGENCE'
    or j.input->>'provider' is distinct from 'compact-match'
    or j.input->>'supervisedPrice' is distinct from 'true'
    or coalesce(j.input->>'expectedRequestHash','') !~ '^[a-f0-9]{64}$'
    or not exists(select 1 from public.qa_budget_policy where enabled
      and upper(btrim(pilot_brand))=upper(btrim(j.brand)))
    or exists(select 1 from public.qa_supervised_price_permits where job_id=p_job)
  then raise exception 'COST_SUPERVISION_NOT_READY'; end if;
  profile:=p.profiles->'priceCompact';
  if not coalesce(profile->>'model'='gpt-5.6-luna'
    and (profile->>'inputTokens')::integer=20000 and (profile->>'outputTokens')::integer=1100
    and (profile->>'marginBasisPoints')::integer=2000
    and (profile->>'inputUsdPerMillion')::numeric>=1
    and (profile->>'outputUsdPerMillion')::numeric>=2.4
    and (profile->>'maximumUsd')::numeric between .02264 and .03,false)
  then raise exception 'COST_EXECUTION_POLICY_INVALID'; end if;
  select least(p.day_usd-u.day_used,p.month_usd-u.month_used,p.agent_day_usd-u.agent_used)
    into available from public.qa_s28_window_usage(j.job_type) u;
  if available<(profile->>'maximumUsd')::numeric
    or not exists(select 1 from public.agent_spend_budgets where
      budget_key=concat('qa:BR:',regexp_replace(upper(btrim(j.brand)),'\s+',' ','g'),':PRICE_INTELLIGENCE')
      and public.qa_s28_key_available(budget_key)>=(profile->>'maximumUsd')::numeric)
  then raise exception 'COST_BUDGET_EXHAUSTED'; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,
    global_slots,brand_slots,profiles,actor_id,reason)
  values('SUPERVISED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles,p_actor,p_reason) returning version into v;
  insert into public.qa_supervised_price_permits(job_id,policy_version,actor_id) values(p_job,v,p_actor);
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_agent_spend_snapshot(p_budget_key text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object('budgetKey',b.budget_key,'capUsd',b.cap_usd,
    'availableUsd',public.qa_s28_key_available(b.budget_key),'committedUsd',b.reserved_usd,
    'historicalCutoffAt',(select cutoff_at from public.qa_financial_baseline where singleton),
    'reservations',coalesce((
      select jsonb_agg(jsonb_build_object('id',r.id,'jobId',r.job_id,'runId',j.run_id,
        'reservedUsd',r.amount_usd,'status',r.status,'settledUsd',r.actual_cost_usd,
        'settlementSource',r.reconciliation_source,'createdAt',r.created_at,
        'estimatedUsd',usage.estimated,'calls',usage.calls,'inputTokens',usage.input_tokens,
        'outputTokens',usage.output_tokens,'searches',usage.searches) order by r.created_at desc)
      from public.agent_spend_reservations r left join public.agent_jobs j on j.id=r.job_id
      left join lateral (
        select sum(u.estimated_cost_usd) estimated,count(*) calls,sum(u.input_tokens) input_tokens,
          sum(u.output_tokens) output_tokens,sum(u.web_search_count) searches
        from public.agent_ai_usage_events u where u.job_id=j.id or u.run_id=j.run_id
          or u.intended_run_id=j.run_id
      ) usage on j.id is not null
      where r.budget_key=b.budget_key
    ),'[]'::jsonb))
  from public.agent_spend_budgets b where b.budget_key=p_budget_key and b.budget_key like 'qa:%';
$function$;

CREATE OR REPLACE FUNCTION public.enqueue_price_agent_ai_job(
 p_brand text, p_created_by uuid DEFAULT NULL
) RETURNS public.agent_jobs
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO ''
AS $$
DECLARE result public.agent_jobs;
        b text := btrim(coalesce(p_brand,''));
BEGIN
 IF EXISTS(SELECT 1 FROM public.qa_financial_baseline WHERE singleton) THEN
   RAISE EXCEPTION 'COST_SHARED_ADMISSION_REQUIRED';
 END IF;
 IF length(b) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'PRICE_JOB_INVALID_INPUT'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('S26_PRICE:BR:'||upper(b),0));
 SELECT * INTO result FROM public.agent_jobs
 WHERE job_type='PRICE_INTELLIGENCE' AND market='BR' AND upper(brand)=upper(b)
 AND status IN ('QUEUED','RUNNING') ORDER BY created_at DESC,id DESC LIMIT 1;
 IF FOUND THEN
   IF result.input->>'provider'<>'openai' THEN
     RAISE EXCEPTION 'PRICE_JOB_ALREADY_ACTIVE';
   END IF;
   RETURN result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.agent_spend_budgets
    WHERE budget_key='qa:BR:'||upper(b)||':PRICE_INTELLIGENCE'
      AND cap_usd>reserved_usd) THEN
   RAISE EXCEPTION 'COST_BUDGET_NOT_CONFIGURED_OR_EXHAUSTED';
 END IF;
 INSERT INTO public.agent_jobs(job_type,status,market,brand,input,created_by)
 VALUES ('PRICE_INTELLIGENCE','QUEUED','BR',b,
 jsonb_build_object('provider','openai','persistFindings',true,
 'reason','S26_PRICE_AI_QA_PILOT','maxCostUsd',2),p_created_by)
 RETURNING * INTO result;
 RETURN result;
END $$;
