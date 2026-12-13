-- Existing deterministic Brand replay must not be admitted as paid research.
-- Exact Worker branch and completed same-brand parent required; Gate/caps unchanged.
CREATE OR REPLACE FUNCTION public.qa_s28_flight_job_blocks(p_jobs uuid[])
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_object_agg(j.id::text,case
    when public.qa_s28_job_start_allowed(latest.p,j) then null
    when (latest.p).paused then 'GLOBAL_PAUSED'
    when (latest.p).mode='DISABLED' then 'GLOBAL_DISABLED'
    when (latest.p).mode='SHADOW' then 'SHADOW_PLAN_ONLY'
    when not public.qa_s28_agent_enabled((latest.p).profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end) then 'AGENT_DISABLED'
    when (latest.p).profiles#>>array['brandControls',upper(btrim(j.brand)),'enabled'] is distinct from 'true' then 'BRAND_DISABLED'
    when (latest.p).profiles#>>array['brandControls',upper(btrim(j.brand)),'agents',case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end] is distinct from 'true' then 'BRAND_AGENT_DISABLED'
    when not exists(select from public.qa_budget_policy where singleton and enabled)
      and j.job_type not in ('FIPE_DISCOVERY','SOURCE_MONITOR') and not (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand)))) and j.input->>'provider' is distinct from 'reused-evidence'
      and j.input->>'provider' is distinct from 'source-first' then 'AI_GATE_OFF'
    else 'DEPENDENCY_OR_ADMISSION_REQUIRED' end),'{}'::jsonb)
  from public.agent_jobs j cross join lateral (select p from public.qa_execution_policy_revisions p order by version desc limit 1) latest
  where j.id=any(p_jobs) and j.status='QUEUED';
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce((not exists(select from public.agent_jobs running where running.status='RUNNING' and running.id<>j.id)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or public.qa_s28_brand_policy_reason(p,j.brand,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end,
        not coalesce((j.job_type in ('FIPE_DISCOVERY','SOURCE_MONITOR') or (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand)))) or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence') or (j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and j.input->>'provider'='source-first')),false))
        ='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
    and public.qa_s28_agent_enabled(p.profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or j.job_type in ('FIPE_DISCOVERY','SOURCE_MONITOR') or (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand))))
      or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
      or (j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and j.input->>'provider'='source-first')
      or (exists(select from public.qa_budget_policy where singleton and enabled)
        and exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status='PENDING'
          and r.amount_usd>0 and r.amount_usd<=p.agent_day_usd)))
    and case
    when p.profiles#>>'{priceBatch,status}'='OPEN' then public.qa_s28_price_batch_job_allowed(p,j)
    when j.input ? 'priceBatchApproval' then false
    when public.qa_s28_fipe_batch_open(p) then coalesce(public.qa_s28_fipe_batch_ready(p)
      and (j.job_type='FIPE_DISCOVERY' or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
        or (j.job_type in ('PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') and j.input->>'provider'='source-first'))
      and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        where coalesce(e->>'agent','FIPE_DISCOVERY')=j.job_type and e->>'mmvId'=j.input->>'mmvId')
      and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') or j.input->>'allowMyFallback'='false')
      and (j.job_type='SPEC_INTELLIGENCE' or public.qa_s28_fipe_batch_contains(p,j.input->>'mmvId',j.input#>>'{s28Planner,evidenceVersion}'))
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') or j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(j.input#>>'{s28Planner,evidenceVersion}')))
      and (j.job_type<>'PRICE_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'hash'=j.input->>'expectedRequestHash'
          and e->>'wire'=j.input#>>'{frozenPrice,wire}' and e->'target'=j.input#>'{s28Planner,target}'
          and r->>'eligibility'='true' and r->>'evidenceVersion'=e->>'evidenceVersion'))
      and (j.job_type<>'SPEC_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'wire'=j.input#>>'{frozenSpec,wire}'
          and e->>'hash'=j.input->>'expectedRequestHash' and e->'target'=j.input#>'{s28Planner,target}'
          and public.qa_s28b_spec_source_entry_valid(e,true) and r->>'eligibility'='true'
          and r->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'))
      and not exists(select from public.agent_jobs other
        where other.id is distinct from j.id and other.status in ('QUEUED','RUNNING')),false)
    when j.input#>>'{s28Planner,batchApproval}' is not null then false
    when public.qa_s28_fipe_pilot_current(p) then coalesce(
      j.job_type='FIPE_DISCOVERY' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,policyRevision}'=p.version::text
      and j.input->>'mmvId'=p.profiles#>>'{fipePilot,mmvId}'
      and j.input#>>'{s28Planner,evidenceVersion}'=p.profiles#>>'{fipePilot,evidenceVersion}'
      and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(p.profiles#>>'{fipePilot,evidenceVersion}'))
      and j.input->>'allowMyFallback'='false',false)
    when j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.job_type='FIPE_DISCOVERY'
      then coalesce(not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
        and j.input#>>'{s28Planner,evidenceVersion}'=public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid)->>'evidenceVersion',false)
    else true end),false)
$function$
;
