-- Actual QA compatibility gate; never opens or broadens an old permit.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.qa_s28_price_batch_job_allowed(p qa_execution_policy_revisions, j agent_jobs, require_permit boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(p.mode='SUPERVISED' and not p.paused
    and p.profiles#>>'{priceBatch,status}'='OPEN'
    and (p.profiles#>>'{priceBatch,expiresAt}')::timestamptz>statement_timestamp()
    and public.qa_s28_agent_enabled(p.profiles,'PRICE_INTELLIGENCE')
    and exists(select from public.qa_budget_policy where singleton and enabled and pilot_brand='KIA')
    and j.job_type='PRICE_INTELLIGENCE' and j.market='BR' and j.brand='KIA'
    and j.input->>'provider'='compact-match' and j.input->>'supervisedPrice'='true'
    and j.input->>'priceBatchApproval'=p.profiles#>>'{priceBatch,approval}'
    and j.input#>>'{frozenPrice,policyRevision}'=p.version::text
    and j.created_by::text=p.profiles#>>'{priceBatch,actorId}'
    and (not require_permit or exists(
      select from public.qa_supervised_price_permits q where q.job_id=j.id and q.policy_version=p.version))
    and exists(select from jsonb_array_elements(p.profiles#>'{priceBatch,entries}') item
      where item->>'hash'=j.input->>'expectedRequestHash'
        and item->>'wire'=j.input#>>'{frozenPrice,wire}'
        and item->>'countHash'=j.input->>'priceCountHash'
        and item#>>'{target,productId}'=j.input#>>'{frozenPrice,productId}'
        and item#>>'{target,mmvId}'=j.input#>>'{frozenPrice,mmvId}'
        and item#>>'{target,modelYear}'=j.input#>>'{frozenPrice,modelYear}'
        and item#>>'{target,model}'=j.input#>>'{frozenPrice,model}'
        and item#>>'{target,version}'=j.input#>>'{frozenPrice,version}'
        and item->>'evidenceVersion'=j.input#>>'{frozenPrice,evidenceVersion}'
        and public.qa_s28_price_batch_entry_valid(item)),false);
$function$
;
