-- Sprint 27 QA schema compatibility preflight: SELECT only.
-- Verified on Compra Car Staging 2026-12-04. Does not invoke review RPCs.
WITH required(table_name,column_name) AS (VALUES
 ('agent_review_cases','scope_key'),('agent_review_cases','source_snapshot_fingerprint'),
 ('agent_review_cases','revision'),('agent_findings','proposal'),
 ('agent_findings','payload'),('agent_findings','fingerprint'),
 ('agent_decision_events','idempotency_key'),('agent_decision_events','effect_receipt'),
 ('products','mmv_id'),('products','model_year'),('product_specs','input_unit'),
 ('catalog_mmv_fipe_mappings','model_year_hint'),('spec_field_aliases','source_context_key')
), missing AS (
 SELECT string_agg(r.table_name||'.'||r.column_name,', ' ORDER BY r.table_name,r.column_name) AS names
 FROM required r LEFT JOIN information_schema.columns c
   ON c.table_schema='public' AND c.table_name=r.table_name AND c.column_name=r.column_name
 WHERE c.column_name IS NULL
)
SELECT 'required_columns' AS gate, coalesce(names,'')='' AS pass,coalesce(names,'NONE') AS details FROM missing
UNION ALL
SELECT 'product_specs_uniqueness',
 EXISTS(SELECT 1 FROM pg_constraint WHERE connamespace='public'::regnamespace
   AND conname='product_specs_product_id_equipment_id_key'),
 'Must have UNIQUE(product_id,equipment_id)'
UNION ALL
SELECT 'public_data_rls',
 NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relname IN
   ('agent_review_cases','agent_findings','agent_decision_events','product_specs','spec_field_aliases')
   AND c.relkind='r' AND NOT c.relrowsecurity),
 'RLS enabled on review write tables'
UNION ALL
SELECT 'anon_authenticated_write_denied',
 NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relname IN
   ('agent_review_cases','agent_findings','agent_decision_events','product_specs','spec_field_aliases')
   AND c.relkind='r' AND (
     has_table_privilege('anon',c.oid,'INSERT') OR
     has_table_privilege('authenticated',c.oid,'INSERT') OR
     has_table_privilege('authenticated',c.oid,'UPDATE'))),
 'No direct review writes from anon/authenticated'
UNION ALL
SELECT 'new_rpc_not_installed',
 to_regprocedure('public.s27_commit_spec_review(uuid,bigint,text,uuid,text,text,text,text,text)') IS NULL,
 'Must remain absent until approved QA migration'
UNION ALL
SELECT 'operator_rpc_exists',
 to_regprocedure('public.s27_operator_spec_decision(uuid,text,bigint,text,numeric,boolean,text,uuid)') IS NOT NULL,
 'Existing document-inbox review path must be reconciled'
ORDER BY gate;
