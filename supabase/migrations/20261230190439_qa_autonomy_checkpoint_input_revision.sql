CREATE OR REPLACE FUNCTION public.qa_s28e_checkpoint(p qa_execution_policy_revisions)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select md5(jsonb_build_array('28K.2',p.version,
  (select max(changed_at) from public.qa_legacy_mmv_dirty_brands),
  (select max(confirmed_at) from public.agent_source_change_events where confirmation_status='CONFIRMED'),
  (select max(created_at) from public.agent_dependency_events where event_type='DEPENDENCY_READY'),
  (select max(scanned_at) from public.qa_s28e_windows),
  (select max(updated_at) from public.agent_jobs),
  (select max(updated_at) from public.catalog_mmvs),
  (select max(updated_at) from public.catalog_mmv_model_years),
  (select max(updated_at) from public.catalog_mmv_fipe_mappings),
  (select max(updated_at) from public.products),
  (select max(updated_at) from public.agent_spec_source_validities),
  (select max(updated_at) from public.agent_review_cases),
  (select max(created_at) from public.agent_reviews),
  (select max(created_at) from public.agent_findings),
  (select max(completed_at) from public.agent_runs),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_mapping_candidates),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_model_year_candidates),
  date_trunc('hour',now()))::text)
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28l_replan_revision(p qa_execution_policy_revisions)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select md5(jsonb_build_array('28L.HOTFIX.1',p.version,
  (select max(changed_at) from public.qa_legacy_mmv_dirty_brands),
  (select max(confirmed_at) from public.agent_source_change_events where confirmation_status='CONFIRMED'),
  (select max(created_at) from public.agent_dependency_events where event_type='DEPENDENCY_READY'),
  (select max(scanned_at) from public.qa_s28e_windows),
  (select jsonb_build_array(count(*),max(completed_at)) from public.agent_jobs where status='COMPLETED'),
  (select max(updated_at) from public.catalog_mmvs),
  (select max(updated_at) from public.catalog_mmv_model_years),
  (select max(updated_at) from public.catalog_mmv_fipe_mappings),
  (select max(updated_at) from public.products),
  (select max(updated_at) from public.agent_spec_source_validities),
  (select max(updated_at) from public.agent_review_cases),
  (select max(created_at) from public.agent_reviews),
  (select max(created_at) from public.agent_findings),
  (select max(completed_at) from public.agent_runs),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_mapping_candidates),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_model_year_candidates),
  (select jsonb_build_array(count(*),max(updated_at)) from public.product_public_prices),
  (select jsonb_build_array(count(*),max(observed_at)) from public.agent_price_observations),
  (select jsonb_build_array(count(*),max(id)) from public.agent_fipe_valuation_history),
  date_trunc('hour',now()))::text)
$function$
;
