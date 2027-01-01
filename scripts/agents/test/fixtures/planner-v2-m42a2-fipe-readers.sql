-- Actual QA read-only compatibility helpers, not permission substitutes.
create table if not exists public.profiles(id uuid,role text,status text);
set check_function_bodies=false;
CREATE OR REPLACE FUNCTION public.qa_operator_fipe_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when public.qa_runtime_job_lane(j)='NORMAL' then public.qa_runtime_normal_qa_operator_fipe_allowed(public.qa_runtime_planning_policy(p),j)
 else public.qa_runtime_prev_qa_operator_fipe_allowed(p,j) end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_runtime_normal_qa_operator_fipe_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.input->>'provider'='operator-fipe'
 and j.input#>>'{fipeInvestigation,code}'~'^[0-9]{6}-[0-9]$'
 and j.input#>>'{fipeInvestigation,operatorId}'=j.created_by::text
 and exists(select from public.profiles where id=j.created_by and role='admin' and status='active')
 and exists(select from public.catalog_mmvs where id::text=j.input->>'mmvId' and market='BR' and brand=j.brand and status='ACTIVE')
 and p.mode in('SUPERVISED','AUTONOMOUS') and not p.paused
 and public.qa_s28_agent_enabled(p.profiles,j.job_type)
 and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
 and p.profiles#>>'{brandPlanner,limitsByStage,FIPE_DISCOVERY,maximumExposureUsd}'='0'
 and j.job_type='FIPE_DISCOVERY'
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_spend_reservations where job_id=j.id)
 and (j.status='QUEUED' or (not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING'))),false)
$function$

;
CREATE OR REPLACE FUNCTION public.qa_runtime_prev_qa_operator_fipe_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.input->>'provider'='operator-fipe'
 and j.input#>>'{fipeInvestigation,code}'~'^[0-9]{6}-[0-9]$'
 and j.input#>>'{fipeInvestigation,operatorId}'=j.created_by::text
 and exists(select from public.profiles where id=j.created_by and role='admin' and status='active')
 and exists(select from public.catalog_mmvs where id::text=j.input->>'mmvId' and market='BR' and brand=j.brand and status='ACTIVE')
 and p.mode in('SUPERVISED','AUTONOMOUS') and not p.paused
 and public.qa_s28_agent_enabled(p.profiles,j.job_type)
 and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
 and p.profiles#>>'{brandPlanner,limitsByStage,FIPE_DISCOVERY,maximumExposureUsd}'='0'
 and exists(select from public.qa_budget_policy where singleton and enabled)
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_spend_reservations where job_id=j.id)
 and (j.status='QUEUED' or (not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING'))),false)
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_fipe_batch_open(p qa_execution_policy_revisions)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(p.profiles#>>'{fipePilot,kind}'='BATCH'
    and p.profiles#>>'{fipePilot,status}'='OPEN'
    and p.profiles#>>'{fipePilot,approval}' is not null
    and exists(select from public.qa_execution_policy_revisions anchor
      where anchor.version=(select min(r.version) from public.qa_execution_policy_revisions r
        where r.profiles#>>'{fipePilot,approval}'=p.profiles#>>'{fipePilot,approval}')
        and anchor.profiles->'fipePilot'=p.profiles->'fipePilot'),false)
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_fipe_pilot_current(p qa_execution_policy_revisions)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(p.mode='DISABLED' and not p.paused
    and p.profiles#>>'{fipePilot,kind}' is distinct from 'BATCH'
    and public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    and (p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY')
    and exists(select from public.qa_budget_policy where singleton and not enabled)
    and p.version=(select min(r.version) from public.qa_execution_policy_revisions r
      where r.profiles#>>'{fipePilot,approval}'=p.profiles#>>'{fipePilot,approval}'),false)
$function$

;
set check_function_bodies=true;

