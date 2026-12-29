-- Resolve the existing commercial run receipt without requiring job.run_id.
do $guard$ begin
 if pg_get_viewdef('public.qa_review_investigations'::regclass) is distinct from $before$ WITH eligible_findings AS MATERIALIZED (
         SELECT f.id,
            f.run_id,
            f.finding_type,
            f.fingerprint,
            f.subject_key,
            f.title,
            f.summary,
            f.confidence,
            f.requires_review,
            f.subject,
            f.proposal,
            f.payload,
            f.created_at,
            f.updated_at,
            r.agent_type,
            r.brand AS run_brand
           FROM (agent_findings f
             JOIN agent_runs r ON ((r.id = f.run_id)))
          WHERE (f.requires_review AND qa_review_active('FINDING'::text, f.id))
        ), gated_findings AS MATERIALIZED (
         SELECT f.id,
            f.run_id,
            f.finding_type,
            f.fingerprint,
            f.subject_key,
            f.title,
            f.summary,
            f.confidence,
            f.requires_review,
            f.subject,
            f.proposal,
            f.payload,
            f.created_at,
            f.updated_at,
            f.agent_type,
            f.run_brand,
            COALESCE(s.contract, qa_review_actionability('FINDING'::text, f.id)) AS gate
           FROM (eligible_findings f
             LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FINDING'::text) AND (s.entity_id = f.id))))
        ), eligible_fipe AS MATERIALIZED (
         SELECT fc.id,
            fc.mmv_id,
            fc.fipe_code,
            fc.fipe_model_label,
            fc.provider,
            fc.source_url,
            fc.match_confidence,
            fc.evidence,
            fc.decision,
            fc.reviewed_by,
            fc.reviewed_at,
            fc.created_at,
            m.brand,
            m.model,
            m.official_version_label
           FROM (agent_fipe_mapping_candidates fc
             JOIN catalog_mmvs m ON ((m.id = fc.mmv_id)))
          WHERE qa_review_active('FIPE'::text, fc.id)
        ), gated_fipe AS MATERIALIZED (
         SELECT fc.id,
            fc.mmv_id,
            fc.fipe_code,
            fc.fipe_model_label,
            fc.provider,
            fc.source_url,
            fc.match_confidence,
            fc.evidence,
            fc.decision,
            fc.reviewed_by,
            fc.reviewed_at,
            fc.created_at,
            fc.brand,
            fc.model,
            fc.official_version_label,
            COALESCE(s.contract, qa_review_actionability('FIPE'::text, fc.id)) AS gate
           FROM (eligible_fipe fc
             LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FIPE'::text) AND (s.entity_id = fc.id))))
        ), eligible_cases AS MATERIALIZED (
         SELECT c.id,
            c.created_at,
            v.brand,
            v.model,
            v.version_label,
            v.source_run_id
           FROM (agent_review_cases c
             JOIN agent_spec_source_validities v ON ((v.source_review_case_id = c.id)))
          WHERE ((c.case_kind = 'SPEC_SOURCE_VALIDITY'::text) AND qa_review_active('CASE'::text, c.id))
        ), gated_cases AS MATERIALIZED (
         SELECT c.id,
            c.created_at,
            c.brand,
            c.model,
            c.version_label,
            c.source_run_id,
            COALESCE(s.contract, qa_review_actionability('CASE'::text, c.id)) AS gate
           FROM (eligible_cases c
             LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'CASE'::text) AND (s.entity_id = c.id))))
        )
 SELECT f.id AS entity_id,
    'FINDING'::text AS entity_kind,
    f.agent_type AS agent,
    COALESCE((f.subject ->> 'brand'::text), f.run_brand) AS brand,
    (f.subject ->> 'model'::text) AS model,
    COALESCE((f.subject ->> 'officialVersionLabel'::text), (f.subject ->> 'version'::text), ''::text) AS version,
    f.title,
    COALESCE(j.run_id, f.run_id) AS run_id,
    f.created_at AS observed_at,
    (f.gate ->> 'reason'::text) AS reason,
    (f.gate ->> 'recovery'::text) AS recovery,
    s.revision,
    s.checked_at
   FROM ((gated_findings f
     LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FINDING'::text) AND (s.entity_id = f.id))))
     LEFT JOIN agent_jobs j ON ((j.id = s.recovery_job_id)))
  WHERE (((f.gate ->> 'status'::text) = 'INVESTIGATING'::text) AND ((f.gate ->> 'reason'::text) <> 'FIPE_CANDIDATE_OWNS_REVIEW'::text))
UNION ALL
 SELECT fc.id AS entity_id,
    'FIPE'::text AS entity_kind,
    'FIPE_DISCOVERY'::text AS agent,
    fc.brand,
    fc.model,
    fc.official_version_label AS version,
    'Correspondência FIPE'::text AS title,
    NULL::uuid AS run_id,
    fc.created_at AS observed_at,
    (fc.gate ->> 'reason'::text) AS reason,
    (fc.gate ->> 'recovery'::text) AS recovery,
    s.revision,
    s.checked_at
   FROM (gated_fipe fc
     LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FIPE'::text) AND (s.entity_id = fc.id))))
  WHERE ((fc.gate ->> 'status'::text) = 'INVESTIGATING'::text)
UNION ALL
 SELECT c.id AS entity_id,
    'CASE'::text AS entity_kind,
    'SPEC_INTELLIGENCE'::text AS agent,
    c.brand,
    c.model,
    c.version_label AS version,
    'Aplicabilidade de documento'::text AS title,
    c.source_run_id AS run_id,
    c.created_at AS observed_at,
    (c.gate ->> 'reason'::text) AS reason,
    (c.gate ->> 'recovery'::text) AS recovery,
    s.revision,
    s.checked_at
   FROM (gated_cases c
     LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'CASE'::text) AND (s.entity_id = c.id))))
  WHERE ((c.gate ->> 'status'::text) = 'INVESTIGATING'::text);$before$
 then raise exception 'ACTIONABLE_RECEIPT_VIEW_PARALLEL_CHANGE';end if;
end $guard$;
create or replace view public.qa_review_investigations with(security_invoker=true) as  WITH eligible_findings AS MATERIALIZED (
         SELECT f.id,
            f.run_id,
            f.finding_type,
            f.fingerprint,
            f.subject_key,
            f.title,
            f.summary,
            f.confidence,
            f.requires_review,
            f.subject,
            f.proposal,
            f.payload,
            f.created_at,
            f.updated_at,
            r.agent_type,
            r.brand AS run_brand
           FROM (agent_findings f
             JOIN agent_runs r ON ((r.id = f.run_id)))
          WHERE (f.requires_review AND qa_review_active('FINDING'::text, f.id))
        ), gated_findings AS MATERIALIZED (
         SELECT f.id,
            f.run_id,
            f.finding_type,
            f.fingerprint,
            f.subject_key,
            f.title,
            f.summary,
            f.confidence,
            f.requires_review,
            f.subject,
            f.proposal,
            f.payload,
            f.created_at,
            f.updated_at,
            f.agent_type,
            f.run_brand,
            COALESCE(s.contract, qa_review_actionability('FINDING'::text, f.id)) AS gate
           FROM (eligible_findings f
             LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FINDING'::text) AND (s.entity_id = f.id))))
        ), eligible_fipe AS MATERIALIZED (
         SELECT fc.id,
            fc.mmv_id,
            fc.fipe_code,
            fc.fipe_model_label,
            fc.provider,
            fc.source_url,
            fc.match_confidence,
            fc.evidence,
            fc.decision,
            fc.reviewed_by,
            fc.reviewed_at,
            fc.created_at,
            m.brand,
            m.model,
            m.official_version_label
           FROM (agent_fipe_mapping_candidates fc
             JOIN catalog_mmvs m ON ((m.id = fc.mmv_id)))
          WHERE qa_review_active('FIPE'::text, fc.id)
        ), gated_fipe AS MATERIALIZED (
         SELECT fc.id,
            fc.mmv_id,
            fc.fipe_code,
            fc.fipe_model_label,
            fc.provider,
            fc.source_url,
            fc.match_confidence,
            fc.evidence,
            fc.decision,
            fc.reviewed_by,
            fc.reviewed_at,
            fc.created_at,
            fc.brand,
            fc.model,
            fc.official_version_label,
            COALESCE(s.contract, qa_review_actionability('FIPE'::text, fc.id)) AS gate
           FROM (eligible_fipe fc
             LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FIPE'::text) AND (s.entity_id = fc.id))))
        ), eligible_cases AS MATERIALIZED (
         SELECT c.id,
            c.created_at,
            v.brand,
            v.model,
            v.version_label,
            v.source_run_id
           FROM (agent_review_cases c
             JOIN agent_spec_source_validities v ON ((v.source_review_case_id = c.id)))
          WHERE ((c.case_kind = 'SPEC_SOURCE_VALIDITY'::text) AND qa_review_active('CASE'::text, c.id))
        ), gated_cases AS MATERIALIZED (
         SELECT c.id,
            c.created_at,
            c.brand,
            c.model,
            c.version_label,
            c.source_run_id,
            COALESCE(s.contract, qa_review_actionability('CASE'::text, c.id)) AS gate
           FROM (eligible_cases c
             LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'CASE'::text) AND (s.entity_id = c.id))))
        )
 SELECT f.id AS entity_id,
    'FINDING'::text AS entity_kind,
    f.agent_type AS agent,
    COALESCE((f.subject ->> 'brand'::text), f.run_brand) AS brand,
    (f.subject ->> 'model'::text) AS model,
    COALESCE((f.subject ->> 'officialVersionLabel'::text), (f.subject ->> 'version'::text), ''::text) AS version,
    f.title,
    COALESCE(j.run_id, case when j.input->>'commercialRunId' ~ '^[a-f0-9-]{36}$' then (j.input->>'commercialRunId')::uuid end, f.run_id) AS run_id,
    f.created_at AS observed_at,
    (f.gate ->> 'reason'::text) AS reason,
    (f.gate ->> 'recovery'::text) AS recovery,
    s.revision,
    s.checked_at
   FROM ((gated_findings f
     LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FINDING'::text) AND (s.entity_id = f.id))))
     LEFT JOIN agent_jobs j ON ((j.id = s.recovery_job_id)))
  WHERE (((f.gate ->> 'status'::text) = 'INVESTIGATING'::text) AND ((f.gate ->> 'reason'::text) <> 'FIPE_CANDIDATE_OWNS_REVIEW'::text))
UNION ALL
 SELECT fc.id AS entity_id,
    'FIPE'::text AS entity_kind,
    'FIPE_DISCOVERY'::text AS agent,
    fc.brand,
    fc.model,
    fc.official_version_label AS version,
    'Correspondência FIPE'::text AS title,
    NULL::uuid AS run_id,
    fc.created_at AS observed_at,
    (fc.gate ->> 'reason'::text) AS reason,
    (fc.gate ->> 'recovery'::text) AS recovery,
    s.revision,
    s.checked_at
   FROM (gated_fipe fc
     LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'FIPE'::text) AND (s.entity_id = fc.id))))
  WHERE ((fc.gate ->> 'status'::text) = 'INVESTIGATING'::text)
UNION ALL
 SELECT c.id AS entity_id,
    'CASE'::text AS entity_kind,
    'SPEC_INTELLIGENCE'::text AS agent,
    c.brand,
    c.model,
    c.version_label AS version,
    'Aplicabilidade de documento'::text AS title,
    c.source_run_id AS run_id,
    c.created_at AS observed_at,
    (c.gate ->> 'reason'::text) AS reason,
    (c.gate ->> 'recovery'::text) AS recovery,
    s.revision,
    s.checked_at
   FROM (gated_cases c
     LEFT JOIN qa_review_readiness s ON (((s.entity_kind = 'CASE'::text) AND (s.entity_id = c.id))))
  WHERE ((c.gate ->> 'status'::text) = 'INVESTIGATING'::text);
