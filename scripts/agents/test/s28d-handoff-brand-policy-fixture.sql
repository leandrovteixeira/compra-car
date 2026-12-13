-- Existing QA brand policy predicate, used only in the isolated fixture.
CREATE OR REPLACE FUNCTION public.qa_s28_brand_policy_reason(p qa_execution_policy_revisions, p_brand text, p_agent text, p_paid boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare b jsonb:=p.profiles#>array['brandControls',upper(btrim(p_brand))];
begin
  if p.paused then return 'GLOBAL_PAUSED'; end if;
  if p.mode='DISABLED' then return 'GLOBAL_DISABLED'; end if;
  if p.mode='SHADOW' then return 'SHADOW_PLAN_ONLY'; end if;
  if b is null or b->>'enabled' is distinct from 'true' then return 'BRAND_DISABLED'; end if;
  if b->>'mode' in ('DISABLED','SHADOW') or b->>'mode' is null then return 'BRAND_PLAN_ONLY'; end if;
  if not public.qa_s28_agent_enabled(p.profiles,p_agent) then return 'AGENT_DISABLED'; end if;
  if b#>>array['agents',p_agent] is distinct from 'true' then return 'BRAND_AGENT_DISABLED'; end if;
  if b->>'mode'='WATCH' and p_paid then return 'WATCH_DETERMINISTIC_ONLY'; end if;
  return 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
end $function$;
