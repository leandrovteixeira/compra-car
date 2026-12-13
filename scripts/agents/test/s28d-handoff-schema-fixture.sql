-- Schema-only fixture captured from QA. No operational or personal records.
set check_function_bodies=false;
create table public.brand_identities(id uuid default gen_random_uuid(),market text,canonical_name text,status text);
create role anon;create role authenticated;create role service_role;
create table public."agent_decision_events"(
"id" uuid default gen_random_uuid(),
"case_id" uuid,
"prior_case_revision" bigint,
"snapshot_fingerprint" text,
"action" text,
"resulting_status" text,
"actor_id" uuid,
"idempotency_key" text,
"canonical_kind" text,
"canonical_target_ref" text,
"effect_receipt" jsonb,
"note" text,
"created_at" timestamp with time zone default now()
);
create table public."agent_findings"(
"id" uuid default gen_random_uuid(),
"run_id" uuid,
"finding_type" text,
"fingerprint" text,
"subject_key" text,
"title" text,
"summary" text,
"confidence" numeric,
"requires_review" boolean,
"subject" jsonb,
"proposal" jsonb,
"payload" jsonb,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."agent_fipe_mapping_candidates"(
"id" uuid default gen_random_uuid(),
"mmv_id" uuid,
"fipe_code" text,
"fipe_model_label" text,
"provider" text,
"source_url" text,
"match_confidence" numeric(5,4),
"evidence" jsonb,
"decision" text,
"reviewed_by" uuid,
"reviewed_at" timestamp with time zone,
"created_at" timestamp with time zone default now()
);
create table public."agent_fipe_model_year_candidates"(
"id" uuid default gen_random_uuid(),
"mmv_id" uuid,
"fipe_code" text,
"model_year" smallint,
"reference_year" smallint,
"reference_month" smallint,
"source_url" text,
"valuation_brl" numeric(15,2),
"decision" text,
"reviewed_by" uuid,
"reviewed_at" timestamp with time zone,
"created_at" timestamp with time zone default now()
);
create table public."agent_fipe_valuation_history"(
"id" bigint,
"fipe_code" text,
"model_year" integer,
"fuel_code" text,
"reference_year" smallint,
"reference_month" smallint,
"valuation_brl" numeric(15,2),
"manufacturer_label" text,
"fipe_model_label" text,
"source_provider" text,
"source_url" text,
"source_reference_code" text,
"fetched_at" timestamp with time zone,
"raw_payload" jsonb
);
create table public."agent_jobs"(
"id" uuid default gen_random_uuid(),
"job_type" text,
"status" text,
"market" text,
"brand" text,
"input" jsonb,
"run_id" uuid,
"created_by" uuid,
"claimed_at" timestamp with time zone,
"completed_at" timestamp with time zone,
"error" jsonb,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."agent_review_cases"(
"id" uuid default gen_random_uuid(),
"scope_key" text,
"case_kind" text,
"source_kind" text,
"source_ref" text,
"source_snapshot_fingerprint" text,
"source_observed_at" timestamp with time zone,
"status" text,
"revision" bigint,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."agent_reviews"(
"id" uuid default gen_random_uuid(),
"finding_id" uuid,
"decision" text,
"note" text,
"reviewed_by" uuid,
"created_at" timestamp with time zone default now()
);
create table public."agent_runs"(
"id" uuid default gen_random_uuid(),
"agent_type" text,
"status" text,
"market" text,
"brand" text,
"provider" text,
"run_mode" text,
"schema_version" text,
"started_at" timestamp with time zone,
"completed_at" timestamp with time zone,
"input" jsonb,
"summary" jsonb,
"config_snapshot" jsonb,
"error" jsonb,
"source_commit_sha" text,
"created_by" uuid,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."agent_spec_source_validities"(
"id" uuid default gen_random_uuid(),
"mmv_id" uuid,
"market" text,
"brand" text,
"model" text,
"version_label" text,
"generation_key" text,
"source_document_id" uuid,
"source_run_id" uuid,
"source_review_case_id" uuid,
"valid_from_my" smallint,
"checked_through_my" smallint,
"valid_until_my" smallint,
"section_scope" text,
"status" text,
"source_scope_sha256" text,
"applicability_evidence" jsonb,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."agent_spend_reservations"(
"id" uuid default gen_random_uuid(),
"budget_key" text,
"model" text,
"amount_usd" numeric(12,6),
"status" text,
"created_at" timestamp with time zone default now(),
"completed_at" timestamp with time zone,
"actual_cost_usd" numeric(12,6),
"reconciliation_source" text,
"reconciled_at" timestamp with time zone,
"job_id" uuid
);
create table public."brand_connector_targets"(
"id" uuid default gen_random_uuid(),
"brand" text,
"brand_key" text,
"market" text,
"enabled" boolean,
"origin" text,
"created_by" uuid,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone,
"brand_identity_id" uuid
);
create table public."catalog_mmv_fipe_mappings"(
"id" uuid default gen_random_uuid(),
"mmv_id" uuid,
"fipe_vehicle_model_id" bigint,
"fipe_code" text,
"fipe_model_label" text,
"model_year_hint" integer,
"reference_period" text,
"source_kind" text,
"source_url" text,
"confidence" numeric,
"status" text,
"source_finding_id" uuid,
"reviewed_by" uuid,
"confirmed_at" timestamp with time zone,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."catalog_mmv_model_years"(
"id" uuid default gen_random_uuid(),
"mmv_id" uuid,
"production_year" smallint,
"model_year" smallint,
"status" text,
"confidence" numeric,
"source_finding_id" uuid,
"last_confirmed_finding_id" uuid,
"created_by" uuid,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."catalog_mmvs"(
"id" uuid default gen_random_uuid(),
"market" text,
"identity_key" text,
"brand" text,
"model" text,
"official_version_label" text,
"body_style" text,
"powertrain_label" text,
"propulsion" text,
"engine_displacement" numeric(6,3),
"status" text,
"visibility" text,
"source_finding_id" uuid,
"last_confirmed_finding_id" uuid,
"created_by" uuid,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone
);
create table public."products"(
"id" integer,
"brand" character varying(100),
"model" character varying(150),
"version" character varying(150),
"renavam_reference" character varying(100),
"model_year" smallint,
"production_year" smallint,
"is_active" boolean,
"created_at" timestamp without time zone default now(),
"updated_at" timestamp without time zone,
"segment" text,
"is_public" boolean,
"mmv_id" uuid
);
create table public."profiles"(
"id" uuid default gen_random_uuid(),
"full_name" text,
"role" text,
"status" text,
"invited_by" uuid,
"disabled_by" uuid,
"invited_at" timestamp with time zone,
"accepted_at" timestamp with time zone,
"disabled_at" timestamp with time zone,
"created_at" timestamp with time zone default now(),
"updated_at" timestamp with time zone,
"password_recovery_requested_at" timestamp with time zone,
"phone" text,
"company" text,
"job_title" text
);
create table public."qa_budget_policy"(
"singleton" boolean,
"pilot_brand" text,
"enabled" boolean
);
create table public."qa_execution_policy_revisions"(
"version" bigserial,
"mode" text,
"paused" boolean,
"month_usd" numeric(12,6),
"day_usd" numeric(12,6),
"agent_day_usd" numeric(12,6),
"global_slots" integer,
"brand_slots" integer,
"profiles" jsonb,
"actor_id" uuid,
"reason" text,
"created_at" timestamp with time zone default now()
);
create table public."qa_openai_send_decisions"(
"id" bigint,
"agent" text,
"job_id" uuid,
"policy_version" bigint,
"scope" text,
"result" text,
"created_at" timestamp with time zone default now()
);
create table public."qa_supervised_price_permits"(
"job_id" uuid,
"policy_version" bigint,
"actor_id" uuid,
"created_at" timestamp with time zone default now()
);
create table public."vw_current_product_public_prices"(
"id" bigint,
"product_id" integer,
"amount" numeric(14,2),
"currency_code" character(3),
"starts_on" date,
"next_starts_on" date,
"ends_on" date,
"published_at" timestamp with time zone
);
grant usage on schema public to service_role;grant select on all tables in schema public to service_role;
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
$function$;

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
$function$;

