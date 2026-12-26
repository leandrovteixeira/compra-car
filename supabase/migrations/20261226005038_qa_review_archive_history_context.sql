CREATE OR REPLACE VIEW public.qa_review_archive_history WITH(security_invoker=true) AS
 SELECT e.batch_id,
    e.entity_kind,
    e.entity_id,
    e.classification,
    e.original_decision,
    e.fingerprint,
    COALESCE(e.run_id, linked.run_id, sv.source_run_id) AS run_id,
    e.job_id,
    b.archived_at,
    b.reason,
    b.status AS batch_status,
    COALESCE(f.title,
        CASE
            WHEN c.id IS NOT NULL THEN c.case_kind
            ELSE 'Correspondencia FIPE: '::text || fc.fipe_code
        END) AS title,
    COALESCE(r.agent_type,
        CASE
            WHEN fc.id IS NOT NULL THEN 'FIPE_DISCOVERY'::text
            ELSE 'SPEC_INTELLIGENCE'::text
        END) AS agent,
    COALESCE(f.subject ->> 'brand'::text, r.brand, m.brand, ''::text) AS brand,
    COALESCE(f.subject ->> 'model'::text, m.model, ''::text) AS model,
    COALESCE(f.subject ->> 'officialVersionLabel'::text, f.subject ->> 'version'::text, m.official_version_label, ''::text) AS version,
    COALESCE(f.id, linked.id) AS finding_id,
    COALESCE(fc.source_url, doc.source_url) AS source_url,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('decision', v.decision, 'note', v.note, 'at', v.created_at) ORDER BY v.created_at, v.id) AS jsonb_agg
           FROM agent_reviews v
          WHERE v.finding_id = COALESCE(f.id, linked.id)), '[]'::jsonb) AS reviews,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('decision', v.action, 'note', v.note, 'at', v.created_at) ORDER BY v.created_at, v.id) AS jsonb_agg
           FROM agent_decision_events v
          WHERE v.case_id = c.id), '[]'::jsonb) AS case_decisions,
    COALESCE(f.subject->>'modelYear',linked.subject->>'modelYear') AS model_year,
    COALESCE((SELECT jsonb_agg(jsonb_build_object('decision',i.decision,'identityKey',i.identity_key,'at',i.created_at) ORDER BY i.created_at,i.id) FROM public.agent_mmv_identity_reviews i WHERE i.finding_id=COALESCE(f.id,linked.id)),'[]'::jsonb) AS identity_decisions
   FROM qa_review_archive_entries e
     JOIN qa_review_archive_batches b ON b.id = e.batch_id
     LEFT JOIN agent_findings f ON f.id = e.finding_id
     LEFT JOIN agent_runs r ON r.id = f.run_id
     LEFT JOIN agent_review_cases c ON c.id = e.case_id
     LEFT JOIN agent_findings linked ON linked.id::text = c.source_ref
     LEFT JOIN agent_fipe_mapping_candidates fc ON fc.id = e.fipe_candidate_id
     LEFT JOIN catalog_mmvs m ON m.id = fc.mmv_id
     LEFT JOIN public.agent_spec_source_validities sv ON sv.source_review_case_id=c.id
     LEFT JOIN public.agent_spec_documents doc ON doc.id=sv.source_document_id
  WHERE e.operational_state = 'ARCHIVED'::text;
