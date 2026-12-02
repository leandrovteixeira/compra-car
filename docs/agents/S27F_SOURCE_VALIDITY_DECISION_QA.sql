-- S27F: authenticated ADMIN/MASTER can approve the whole source scope once.
-- Approval is a source-identity decision only; the worker independently
-- validates exact aliases, source rows, units and existing product values.
CREATE TABLE IF NOT EXISTS public.agent_spec_source_validity_decisions(
 id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 source_validity_id uuid NOT NULL REFERENCES public.agent_spec_source_validities(id),
 review_case_id uuid NOT NULL REFERENCES public.agent_review_cases(id),
 actor_id uuid NOT NULL REFERENCES auth.users(id),
 decision text NOT NULL CHECK(decision IN ('APPROVE','REJECT','POSTPONE')),
 old_revision bigint NOT NULL,
 source_sha256 text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(review_case_id,old_revision)
);
ALTER TABLE public.agent_spec_source_validity_decisions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.agent_spec_source_validity_decisions FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON public.agent_spec_source_validity_decisions TO service_role;

CREATE OR REPLACE FUNCTION public.s27f_decide_source_validity(
 p_source_validity uuid,p_fingerprint text,p_revision bigint,p_decision text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE actor_id uuid; actor_role text;
 v_policy public.agent_spec_source_validities;
 v_case public.agent_review_cases;
 v_doc public.agent_spec_documents;
 v_run public.agent_runs;
 v_next text;
BEGIN
 actor_id:=auth.uid();
 IF actor_id IS NULL THEN RAISE EXCEPTION 'S27F_AUTH_REQUIRED';END IF;
 SELECT lower(role::text) INTO actor_role FROM public.profiles WHERE id=actor_id AND status='active';
 IF actor_role NOT IN ('admin','master') THEN RAISE EXCEPTION 'S27F_NOT_AUTHORIZED';END IF;
 IF p_decision NOT IN ('APPROVE','REJECT','POSTPONE')
 THEN RAISE EXCEPTION 'S27F_DECISION_INVALID'; END IF;
 SELECT * INTO v_policy FROM public.agent_spec_source_validities
  WHERE id=p_source_validity FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'S27F_SOURCE_CASE_MISSING';END IF;
 SELECT * INTO v_case FROM public.agent_review_cases
  WHERE id=v_policy.source_review_case_id FOR UPDATE;
 SELECT * INTO v_doc FROM public.agent_spec_documents
  WHERE id=v_policy.source_document_id;
 SELECT * INTO v_run FROM public.agent_runs WHERE id=v_policy.source_run_id;
 IF v_case.id IS NULL OR v_doc.id IS NULL OR v_run.id IS NULL OR
   v_case.case_kind<>'SPEC_SOURCE_VALIDITY' OR
   v_case.source_ref<>v_doc.id::text OR
   v_policy.source_scope_sha256<>v_doc.content_sha256 OR
   v_case.source_snapshot_fingerprint<>v_doc.content_sha256 OR
   v_run.status<>'COMPLETED' OR
   v_run.run_mode<>'SOURCE_FUSION_REVIEW_ONLY' OR
   v_run.summary->>'sourceQualityGate'<>'S27D_FORD_V1' OR
   v_run.summary->>'htmlEvidenceMode'<>'LIVE_HTML' OR
   v_run.input->>'pdfSha256'<>v_doc.content_sha256 OR
   v_policy.section_scope<>'EQUIPMENT_5_COL' OR
   v_policy.valid_from_my<>2027 OR v_policy.checked_through_my<>2027 OR
   v_policy.mmv_id<>'c94d3f9e-79eb-41e8-8700-90743fa6ab77'::uuid OR
   v_policy.status<>'PENDING'
 THEN RAISE EXCEPTION 'S27F_SOURCE_NOT_APPROVABLE';END IF;
 IF v_case.status NOT IN ('WAITING','POSTPONED') OR
    v_case.revision<>p_revision OR p_fingerprint<>v_case.source_snapshot_fingerprint
 THEN RAISE EXCEPTION 'S27F_STALE_SOURCE_REVIEW';END IF;
 IF p_decision='APPROVE' AND
   (coalesce((v_run.summary->>'corroboratedCount')::integer,0)<50 OR
    v_run.summary->>'proposalCount'<>'107')
 THEN RAISE EXCEPTION 'S27F_SOURCE_CORROBORATION_REQUIRED';END IF;
 INSERT INTO public.agent_spec_source_validity_decisions(
  source_validity_id,review_case_id,actor_id,decision,old_revision,source_sha256)
 VALUES(v_policy.id,v_case.id,actor_id,p_decision,v_case.revision,v_doc.content_sha256);
 v_next:=CASE p_decision WHEN 'APPROVE' THEN 'APPROVED'
   WHEN 'REJECT' THEN 'REJECTED' ELSE 'POSTPONED' END;
 UPDATE public.agent_review_cases
 SET status=v_next,revision=revision+1,updated_at=now()
 WHERE id=v_case.id;
 IF p_decision='APPROVE' THEN
   UPDATE public.agent_spec_source_validities SET status='VERIFIED',updated_at=now()
    WHERE id=v_policy.id;
 ELSIF p_decision='REJECT' THEN
   UPDATE public.agent_spec_source_validities SET status='REVOKED',updated_at=now()
    WHERE id=v_policy.id;
 END IF;
 RETURN pg_catalog.jsonb_build_object(
  'status',v_next,'sourceValidityId',v_policy.id,'modelYear',2027,
  'sourceScope','EQUIPMENT_5_COL','autoDispatchOnApproval',p_decision='APPROVE');
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27f_decide_source_validity(uuid,text,bigint,text)
 FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.s27f_decide_source_validity(uuid,text,bigint,text)
 TO authenticated;
