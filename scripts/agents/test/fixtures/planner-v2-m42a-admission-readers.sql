-- Actual QA read-only helper definitions. No authorization/reservation/send substitute.
create function public.qa_operator_fipe_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs) returns boolean language plpgsql as $f$begin raise exception 'UNEXPECTED_OPERATOR_FIPE_PATH';end$f$;
CREATE OR REPLACE FUNCTION public.qa_s28_controlled_agent(p_type text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_type='MODEL_YEAR' then 'PRODUCT_YEAR'
    when p_type in ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER',
      'FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') then p_type
  end
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_agent_enabled(p_profiles jsonb, p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case when public.qa_s28_controlled_agent(p_type) is null then true
    when not coalesce(p_profiles ? 'agentControls',false) then true
    when not (p_profiles->'agentControls' ? public.qa_s28_controlled_agent(p_type))
      then true
    else coalesce(p_profiles#>array['agentControls',public.qa_s28_controlled_agent(p_type)]='true'::jsonb,false)
  end
$function$
;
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
CREATE OR REPLACE FUNCTION public.qa_watcher_execution_policy(p qa_execution_policy_revisions)
 RETURNS qa_execution_policy_revisions
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
begin
 if p.profiles#>'{brandPlanner,limitsByStage,WATCHER}' is null then
  p.profiles:=jsonb_set(p.profiles,'{brandPlanner,limitsByStage,WATCHER}',jsonb_build_object(
   'maxInputTokens',8192,'maxOutputTokens',800,'maxAttempts',1,
   'maximumExposureUsd',least(0.005,p.day_usd,p.agent_day_usd,p.month_usd,(p.profiles->>'jobUsd')::numeric)));
 end if;
 return p;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_runtime_planning_policy(p qa_execution_policy_revisions)
 RETURNS qa_execution_policy_revisions
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin p.profiles:=p.profiles-array['priceBatch','fipePilot'];return public.qa_watcher_execution_policy(p);end $function$
;
CREATE OR REPLACE FUNCTION public.qa_runtime_worker_ready(capability text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select from public.qa_runtime_worker_capabilities where disabled_at is null
  and last_seen_at>now()-interval '3 minutes' and capabilities ? capability)
$function$
;
CREATE OR REPLACE FUNCTION public.qa_commercial_previous_qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select (j.input->>'provider'='operator-fipe' and public.qa_operator_fipe_allowed(p,j)) or coalesce(p.profiles#>>array['agentSchedules',a,'autoRun']='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent=a and w.brand=public.qa_s28f_key(j.brand)
    and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 from (select case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end a) s
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when j.job_type='SOURCE_MONITOR' and j.input->>'provider'='commercial-source' then
 coalesce(p.profiles#>>'{agentSchedules,PRICE_INTELLIGENCE,autoRun}'='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent='PRICE_INTELLIGENCE'
  and w.brand=public.qa_s28f_key(j.brand) and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 else public.qa_commercial_previous_qa_s28e_open(p,j) end
$function$
;
