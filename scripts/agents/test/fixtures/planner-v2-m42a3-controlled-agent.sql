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

