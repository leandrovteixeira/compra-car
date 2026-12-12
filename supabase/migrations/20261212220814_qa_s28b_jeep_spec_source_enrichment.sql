CREATE OR REPLACE FUNCTION public.s27f_stage_ford_source_validity(p_product_id integer, p_fusion_run_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE p public.products;r public.agent_runs;d public.agent_spec_documents;
 v_case uuid;v_policy uuid;v_sha text;v_corrob integer;v_key text;
BEGIN

 IF p_product_id IN (1240,1241) THEN
  SELECT * INTO p FROM public.products WHERE id=p_product_id AND is_active;
  SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
  IF p.mmv_id IS NULL OR p.brand<>'Jeep' OR p.model<>'Compass' OR p.model_year<>2027
    OR r.status IS DISTINCT FROM 'COMPLETED' OR r.run_mode IS DISTINCT FROM 'OFFICIAL_SPEC_SOURCE_BINDING'
    OR r.summary->>'sourceQualityGate' IS DISTINCT FROM 'S28B_JEEP_OFFICIAL_VERSION_V1'
    OR r.input->>'targetProductId' IS DISTINCT FROM p.id::text
    OR r.summary#>>'{snapshot,mmvId}' IS DISTINCT FROM p.mmv_id::text
    OR r.summary#>>'{snapshot,version}' IS DISTINCT FROM p.version
    OR r.summary#>>'{snapshot,modelYear}' IS DISTINCT FROM '2027'
    OR r.summary#>>'{snapshot,htmlUrl}' IS DISTINCT FROM 'https://www.jeep.com.br/compass.html'
    OR r.summary#>>'{snapshot,row,year}' IS DISTINCT FROM '2027'
    OR r.summary#>>'{snapshot,row,mvsCode}' IS DISTINCT FROM (CASE p.id WHEN 1240 THEN '6751LZ1' ELSE '675CJ01' END)
    OR r.input->>'pdfSha256' IS DISTINCT FROM (CASE p.id
      WHEN 1240 THEN 'cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c'
      ELSE '9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970' END)
    OR r.input->>'pdfUrl' IS DISTINCT FROM ('https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/'||
      CASE p.id WHEN 1240 THEN 'blackhawk-hurricane-flex-my27.pdf' ELSE 'serie-s-mhev-my27.pdf' END)
    OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=2027)
  THEN RAISE EXCEPTION 'S27F_SOURCE_IDENTITY_NOT_VERIFIED'; END IF;
  v_sha:=r.input->>'pdfSha256';
  INSERT INTO public.agent_spec_documents(source_family_key,source_document_key,content_sha256,source_authority,
    source_url,original_filename,source_captured_at,import_agent_run_id)
  SELECT 'JEEP:COMPASS:MY2027:'||p.mmv_id::text,'JEEP:'||p.id::text||':'||v_sha,v_sha,'MANUFACTURER',
    r.input->>'pdfUrl',split_part(r.input->>'pdfUrl','ficha-tecnica/',2),r.completed_at,r.id
  WHERE NOT EXISTS(SELECT FROM public.agent_spec_documents WHERE content_sha256=v_sha AND source_url=r.input->>'pdfUrl');
  SELECT * INTO d FROM public.agent_spec_documents WHERE content_sha256=v_sha AND source_url=r.input->>'pdfUrl'
    ORDER BY created_at LIMIT 1;
  v_key:='s28b:spec-source:'||p.mmv_id::text||':2027:'||v_sha;
  INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,
    source_observed_at,status)
  VALUES(v_key,'SPEC_SOURCE_VALIDITY','AGENT_PLATFORM',d.id::text,v_sha,r.completed_at,'WAITING')
  ON CONFLICT(scope_key) DO NOTHING;
  SELECT id INTO v_case FROM public.agent_review_cases WHERE scope_key=v_key;
  INSERT INTO public.agent_spec_source_validities(mmv_id,market,brand,model,version_label,generation_key,
    source_document_id,source_run_id,source_review_case_id,valid_from_my,checked_through_my,valid_until_my,
    section_scope,status,source_scope_sha256,applicability_evidence)
  VALUES(p.mmv_id,'BR',p.brand,p.model,p.version,'JEEP:COMPASS:'||(r.summary#>>'{snapshot,mvs}')||':MY2027',
    d.id,r.id,v_case,2027,2027,2027,'OEM_HTML_SPECIFIC','PENDING',v_sha,
    jsonb_build_object('candidateBasis','OFFICIAL_PER_VERSION_PDF_AND_MY2027_VERSION_DATA',
      'htmlSource','https://www.jeep.com.br/compass.html','technicalSha256',r.summary#>>'{snapshot,technicalSha256}',
      'documentIdentity',r.summary->>'documentIdentity','documentYearEvidence','DADOS TÉCNICOS MODELO 2027',
      'versionScope',p.version,'productId',p.id,'partialExtractionOnly',true,'fullPdfOcr',false,'noAutomaticSourceApproval',true))
  ON CONFLICT(mmv_id,source_document_id,section_scope,valid_from_my) DO NOTHING;
  SELECT id INTO v_policy FROM public.agent_spec_source_validities WHERE mmv_id=p.mmv_id
    AND source_document_id=d.id AND section_scope='OEM_HTML_SPECIFIC' AND valid_from_my=2027;
  RETURN jsonb_build_object('status','STAGED','sourceValidityId',v_policy,'reviewCaseId',v_case,
    'sourceRunId',r.id,'sourceHash',v_sha,'requiresSourceReview',true);
 END IF;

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
$function$;
CREATE OR REPLACE FUNCTION public.s27f_decide_source_validity(p_source_validity uuid, p_fingerprint text, p_revision bigint, p_decision text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

 IF v_policy.brand='Jeep' AND v_policy.section_scope='OEM_HTML_SPECIFIC' THEN
  IF v_case.id IS NULL OR v_doc.id IS NULL OR v_run.id IS NULL
    OR v_case.case_kind<>'SPEC_SOURCE_VALIDITY' OR v_case.source_ref<>v_doc.id::text
    OR v_policy.source_scope_sha256<>v_doc.content_sha256
    OR v_case.source_snapshot_fingerprint<>v_doc.content_sha256 OR v_policy.status<>'PENDING'
    OR v_run.status<>'COMPLETED' OR v_run.run_mode<>'OFFICIAL_SPEC_SOURCE_BINDING'
    OR v_run.summary->>'sourceQualityGate'<>'S28B_JEEP_OFFICIAL_VERSION_V1'
    OR v_run.input->>'pdfSha256'<>v_doc.content_sha256
    OR v_run.input->>'pdfUrl'<>v_doc.source_url
    OR v_policy.valid_from_my<>2027 OR v_policy.checked_through_my<>2027 OR v_policy.valid_until_my<>2027
    OR NOT EXISTS(SELECT FROM public.products pr JOIN public.catalog_mmv_model_years y ON y.mmv_id=pr.mmv_id AND y.model_year=2027
      WHERE pr.id IN (1240,1241) AND pr.id::text=v_run.input->>'targetProductId' AND pr.is_active
        AND pr.mmv_id=v_policy.mmv_id AND pr.brand=v_policy.brand AND pr.model=v_policy.model AND pr.version=v_policy.version_label
        AND v_run.summary#>>'{snapshot,mmvId}'=pr.mmv_id::text AND v_run.summary#>>'{snapshot,version}'=pr.version)
  THEN RAISE EXCEPTION 'S27F_SOURCE_NOT_APPROVABLE'; END IF;
 ELSE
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
 END IF;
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
  'sourceScope',v_policy.section_scope,'autoDispatchOnApproval',p_decision='APPROVE');
END;
$function$;
