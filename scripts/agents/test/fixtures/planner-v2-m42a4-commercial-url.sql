-- Actual QA official-source allowlist helper. Fixture-only.
CREATE OR REPLACE FUNCTION public.qa_commercial_url_allowed(b text, u text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(u ~ '^https://[a-zA-Z0-9.-]+/' and exists(
  select from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id
  cross join lateral unnest(c.allowed_domains) d
  where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(b)
  and (lower(substring(u from '^https://([^/]+)'))=lower(d)
    or lower(substring(u from '^https://([^/]+)')) like '%.'||lower(d))),false)
$function$

;
