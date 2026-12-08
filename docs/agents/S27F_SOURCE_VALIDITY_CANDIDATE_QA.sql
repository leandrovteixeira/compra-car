-- S27F QA: stage one source-validity decision for an OEM equipment matrix.
-- The candidate starts only at verified MY2027. A PDF path containing "2025"
-- never establishes MY2025 applicability. No canonical/product writes here.
CREATE OR REPLACE FUNCTION public.s27f_stage_ford_source_validity(
 p_product_id integer,p_fusion_run_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE p public.products;r public.agent_runs;d public.agent_spec_documents;
 v_case uuid;v_policy uuid;v_sha text;v_corrob integer;v_key text;
BEGIN
 IF p_product_id<>1236 THEN RAISE EXCEPTION 'S27F_SOURCE_SCOPE_QA_ONLY';END IF;
 SELECT * INTO p FROM public.products WHERE id=p_product_id;
 SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
 IF p.id IS NULL OR p.mmv_id IS NULL OR p.brand<>'Ford' OR p.model<>'Ranger' OR
   p.version<>'XLS 3.0 4x4 V6' OR p.model_year<>2027 OR
   r.status IS DISTINCT FROM 'COMPLETED' OR
   r.run_mode IS DISTINCT FROM 'SOURCE_FUSION_REVIEW_ONLY' OR
   r.summary->>'sourceQualityGate' IS DISTINCT FROM 'S27D_FORD_V1' OR
   r.summary->>'htmlEvidenceMode' IS DISTINCT FROM 'LIVE_HTML' OR
   r.input->>'targetProductId' IS DISTINCT FROM '1236' OR
   r.summary->>'proposalCount' IS DISTINCT FROM '107'
 THEN RAISE EXCEPTION 'S27F_SOURCE_IDENTITY_NOT_VERIFIED';END IF;
 v_corrob:=coalesce((r.summary->>'corroboratedCount')::integer,0);
 IF v_corrob<50 THEN RAISE EXCEPTION 'S27F_SOURCE_CORROBORATION_INSUFFICIENT'; END IF;
 v_sha:=r.input->>'pdfSha256';
 SELECT * INTO d FROM public.agent_spec_documents
 WHERE content_sha256=v_sha AND source_url=
 'https://www.ford.com.br/content/dam/Ford/website-assets/latam/br/nameplate/2025/nova-geracao-ranger/pdf/fbr-ranger-ficha-tecnica.pdf'
 ORDER BY created_at DESC LIMIT 1;
 IF d.id IS NULL THEN RAISE EXCEPTION 'S27F_SOURCE_PDF_NOT_VERIFIED';END IF;
 v_key:='s27f:source-validity:'||p.mmv_id::text||':EQUIPMENT_5_COL:2027';
 INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
  source_snapshot_fingerprint,source_observed_at,status)
 VALUES(v_key,'SPEC_SOURCE_VALIDITY','AGENT_PLATFORM',d.id::text,
  v_sha,r.completed_at,'WAITING')
 ON CONFLICT(scope_key) DO NOTHING;
 SELECT id INTO v_case FROM public.agent_review_cases WHERE scope_key=v_key;
 INSERT INTO public.agent_spec_source_validities(mmv_id,market,brand,model,
  version_label,generation_key,source_document_id,source_run_id,
  source_review_case_id,valid_from_my,checked_through_my,section_scope,status,
  source_scope_sha256,applicability_evidence)
 VALUES(p.mmv_id,'BR',p.brand,p.model,p.version,
  'FORD:RANGER:XLS_V6:SOURCE_BASELINE_2027',
  d.id,r.id,v_case,2027,2027,'EQUIPMENT_5_COL','PENDING',
  v_sha,pg_catalog.jsonb_build_object(
   'candidateBasis','MY2027_OFFICIAL_HTML_AND_OEM_5_COLUMN_MATRIX',
   'htmlSource',r.input->>'htmlUrl','mySpecificHtmlVerified',true,
   'corroboratedCount',v_corrob,'sourceClaims',107,
   'technicalSixColumnExcluded',true,
   'validFromMyInferredFromPdfPath',false,
   'versionScope',p.version,'noAutomaticSourceApproval',true))
 ON CONFLICT(mmv_id,source_document_id,section_scope,valid_from_my) DO NOTHING;
 SELECT id INTO v_policy FROM public.agent_spec_source_validities
 WHERE mmv_id=p.mmv_id AND source_document_id=d.id
 AND section_scope='EQUIPMENT_5_COL' AND valid_from_my=2027;
 RETURN pg_catalog.jsonb_build_object('status','STAGED','sourceValidityId',v_policy,
  'reviewCaseId',v_case,'sourceHash',v_sha,
  'proposedFromMy',2027,'checkedThroughMy',2027,'corroborated',v_corrob,
  'requiresSourceReview',true);
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27f_stage_ford_source_validity(integer,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27f_stage_ford_source_validity(integer,uuid)
 TO service_role;
