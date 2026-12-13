-- QA source classification belongs to the existing Spec Agent, not a human vote.
-- Exact-byte content manifests were verified from page 1 of the existing OEM PDFs.
-- Unknown bytes never inherit a manifest based on filename, path or confidence.
CREATE OR REPLACE FUNCTION public.qa_s28b_classify_spec_source(p_source uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $function$
DECLARE v public.agent_spec_source_validities;c public.agent_review_cases;
 d public.agent_spec_documents;r public.agent_runs;p public.products;m public.catalog_mmvs;
 connector public.brand_connectors;manifest jsonb;snapshot jsonb;classification text:='AMBIGUOUS';
 reason text:='CONTENT_NOT_VERIFIED';audit uuid;proof jsonb;prior jsonb;
BEGIN
 SELECT * INTO v FROM public.agent_spec_source_validities WHERE id=p_source FOR UPDATE;
 IF v.id IS NULL OR v.brand<>'Jeep' OR v.market<>'BR' OR v.section_scope<>'OEM_HTML_SPECIFIC'
 THEN RAISE EXCEPTION 'SPEC_SOURCE_CLASSIFICATION_SCOPE_INVALID';END IF;
 SELECT * INTO c FROM public.agent_review_cases WHERE id=v.source_review_case_id FOR UPDATE;
 SELECT * INTO d FROM public.agent_spec_documents WHERE id=v.source_document_id;
 SELECT * INTO r FROM public.agent_runs WHERE id=v.source_run_id;
 SELECT * INTO p FROM public.products WHERE id::text=r.input->>'targetProductId' FOR SHARE;
 SELECT * INTO m FROM public.catalog_mmvs WHERE id=p.mmv_id FOR SHARE;
 SELECT b.* INTO connector FROM public.brand_connectors b
   JOIN public.brand_connector_targets t ON t.id=b.target_id
   WHERE t.brand='Jeep' AND t.market='BR' AND t.enabled AND b.status='ACTIVE'
   ORDER BY b.version DESC LIMIT 1;
 -- Never replace a real operator decision or silently reclassify a terminal scope.
 IF EXISTS(SELECT FROM public.agent_spec_source_validity_decisions WHERE source_validity_id=v.id)
 THEN RETURN jsonb_build_object('status','REUSED_HUMAN_DECISION','sourceValidityId',v.id);END IF;
 prior:=v.applicability_evidence->'automaticClassification';
 IF prior IS NOT NULL AND prior->>'sourceHash'=d.content_sha256
   AND prior->>'classifierVersion'='S28B-SOURCE.2'
   AND prior->>'connectorFingerprint'=connector.fingerprint
   AND prior->>'canonicalIdentity'=m.identity_key AND prior->>'productVersion'=p.version
   AND prior->>'modelYear'=p.model_year::text
 THEN RETURN prior||jsonb_build_object('status','REUSED_CLASSIFICATION','sourceValidityId',v.id);END IF;
 IF v.status<>'PENDING' OR c.status NOT IN ('WAITING','POSTPONED')
 THEN RAISE EXCEPTION 'SPEC_SOURCE_CLASSIFICATION_STALE';END IF;
 snapshot:=r.summary->'snapshot';
 manifest:=CASE d.content_sha256
 WHEN 'cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c' THEN
  '{"version":"BLACKHAWK HURRICANE FLEX 2027","modelYear":2027,"mvs":"6751LZ1","propulsion":"ICE","powertrain":"HURRICANE FLEX","generationKey":"JEEP:COMPASS:6751LZ1:MY2027","page":1,"identityExcerpt":"JEEP COMPASS BLACKHAWK 2.0T FLEX HURRICANE","yearExcerpt":"DADOS TÉCNICOS MODELO 2027","technicalExcerpt":"HURRICANE 2.0 TURBO FLEX; 9 MARCHAS AUTOMÁTICO; 272 cv; 400 Nm; 4X4","method":"REUSED_RENDERED_PDF_CONTENT_BY_SHA256"}'::jsonb
 WHEN '9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970' THEN
  '{"version":"SERIE S MHEV 2027","modelYear":2027,"mvs":"675CJ01","propulsion":"MHEV","powertrain":"MHEV","generationKey":"JEEP:COMPASS:675CJ01:MY2027","page":1,"identityExcerpt":"JEEP COMPASS SÉRIE S MHEV","yearExcerpt":"DADOS TÉCNICOS MODELO 2027","technicalExcerpt":"TURBO FLEX MHEV; 6 MARCHAS AUTOMÁTICO; 176 cv; 270 Nm; 4X2","method":"REUSED_RENDERED_PDF_CONTENT_BY_SHA256"}'::jsonb
 ELSE null END;
 IF d.id IS NULL OR c.id IS NULL OR p.id IS NULL OR m.id IS NULL OR connector.id IS NULL
   OR p.id NOT IN (1240,1241) OR NOT p.is_active OR m.status<>'ACTIVE' OR m.market<>'BR'
   OR p.mmv_id<>v.mmv_id OR p.brand<>v.brand OR p.model<>v.model OR p.version<>v.version_label
   OR p.brand<>m.brand OR p.model<>m.model OR p.version<>m.official_version_label
   OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=m.id AND y.model_year=p.model_year)
   OR r.status IS DISTINCT FROM 'COMPLETED' OR r.run_mode IS DISTINCT FROM 'OFFICIAL_SPEC_SOURCE_BINDING'
   OR c.case_kind<>'SPEC_SOURCE_VALIDITY' OR c.source_ref<>d.id::text
   OR c.source_snapshot_fingerprint<>d.content_sha256 OR v.source_scope_sha256<>d.content_sha256
   OR r.input->>'pdfSha256' IS DISTINCT FROM d.content_sha256 OR r.input->>'pdfUrl' IS DISTINCT FROM d.source_url
   OR snapshot->>'pdfSha256' IS DISTINCT FROM d.content_sha256 OR snapshot->>'pdfUrl' IS DISTINCT FROM d.source_url
 THEN reason:='IDENTITY_OR_CAPTURE_NOT_VERIFIED';
 ELSIF d.source_authority<>'MANUFACTURER' OR d.source_url NOT LIKE 'https://www.jeep.com.br/content/dam/jeep/%'
   OR snapshot->>'htmlUrl' IS DISTINCT FROM 'https://www.jeep.com.br/compass.html'
   OR NOT ('jeep.com.br'=ANY(connector.allowed_domains))
   OR NOT EXISTS(SELECT FROM jsonb_array_elements(connector.source_entries) e
     WHERE e->>'url'=snapshot->>'htmlUrl' AND e->>'type'='MODEL_PAGE')
 THEN classification:='INCOMPATIBLE';reason:='OFFICIAL_ORIGIN_NOT_QUALIFIED';
 ELSIF manifest IS NULL THEN reason:='PDF_CONTENT_HASH_NOT_RECOGNIZED';
 ELSIF manifest->>'version' IS DISTINCT FROM p.version OR manifest->>'modelYear' IS DISTINCT FROM p.model_year::text
   OR manifest->>'propulsion' IS DISTINCT FROM m.propulsion OR manifest->>'powertrain' IS DISTINCT FROM m.powertrain_label
   OR manifest->>'generationKey' IS DISTINCT FROM v.generation_key
 THEN classification:='INCOMPATIBLE';reason:='DOCUMENT_CONTENT_DIFFERS_FROM_CANONICAL_SCOPE';
 ELSIF snapshot->>'mmvId' IS DISTINCT FROM p.mmv_id::text OR snapshot->>'version' IS DISTINCT FROM p.version
   OR snapshot->>'modelYear' IS DISTINCT FROM manifest->>'modelYear'
   OR snapshot->>'mvs' IS DISTINCT FROM manifest->>'mvs'
   OR snapshot#>>'{row,mvsCode}' IS DISTINCT FROM manifest->>'mvs'
   OR snapshot#>>'{row,year}' IS DISTINCT FROM manifest->>'modelYear'
   OR snapshot->>'pdfUrl' IS DISTINCT FROM ('https://www.jeep.com.br'||(snapshot#>>'{row,sheetDownloadFile}'))
   OR v.valid_from_my<>p.model_year OR v.checked_through_my<>p.model_year OR v.valid_until_my IS DISTINCT FROM p.model_year
 THEN reason:='OFFICIAL_VERSION_GENERATION_OR_MY_CONFLICT';
 ELSE classification:='APPLICABLE';reason:='OFFICIAL_PDF_CONTENT_CANONICAL_AND_VERSION_DATA_MATCH';END IF;
 audit:=md5(jsonb_build_array('S28B-SOURCE.2',v.id,d.content_sha256,c.revision,connector.fingerprint,m.identity_key,p.model_year)::text)::uuid;
 proof:=jsonb_build_object('classification',classification,'reasonCode',reason,'classifierVersion','S28B-SOURCE.2',
   'agent','SPEC_INTELLIGENCE','sourceHash',d.content_sha256,'sourceDocumentId',d.id,'sourceRunId',r.id,
   'sourceUrl',d.source_url,'connectorId',connector.id,'connectorFingerprint',connector.fingerprint,
   'canonicalIdentity',m.identity_key,'productVersion',p.version,'productId',p.id,'modelYear',p.model_year,
   'content',manifest,'auditRunId',audit,'decidedAt',clock_timestamp(),
   'generationEvidence','OEM MVS and powertrain exact match; no cross-year or cross-generation carryover');
 INSERT INTO public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
   started_at,completed_at,input,summary,config_snapshot)
 VALUES(audit,'SPEC_INTELLIGENCE','COMPLETED','BR','Jeep','deterministic','AUTOMATIC_SOURCE_APPLICABILITY','S28B-SOURCE.2',
   now(),now(),jsonb_build_object('sourceValidityId',v.id,'sourceDocumentId',d.id,'productId',p.id),
   proof||jsonb_build_object('aiCalls',0,'estimatedCostUsd',0,'humanDecision',false),
   '{"qaOnly":true,"maximumUsd":0,"maximumProviderCalls":0}') ON CONFLICT(id) DO NOTHING;
 -- Historical cases remain auditable; only ambiguous cases remain actionable in Reviews.
 IF classification<>'AMBIGUOUS' THEN
   UPDATE public.agent_review_cases SET status=CASE WHEN classification='APPLICABLE' THEN 'APPROVED' ELSE 'REJECTED' END,
     revision=revision+1,updated_at=now() WHERE id=c.id;
 END IF;
 UPDATE public.agent_spec_source_validities SET
   status=CASE classification WHEN 'APPLICABLE' THEN 'VERIFIED' WHEN 'INCOMPATIBLE' THEN 'REVOKED' ELSE 'PENDING' END,
   applicability_evidence=(applicability_evidence-'noAutomaticSourceApproval')||
     jsonb_build_object('automaticClassification',proof,'requiresHumanReview',classification='AMBIGUOUS'),updated_at=now()
 WHERE id=v.id;
 RETURN proof||jsonb_build_object('status','CLASSIFIED','sourceValidityId',v.id,'requiresSourceReview',classification='AMBIGUOUS');
END $function$;
REVOKE ALL ON FUNCTION public.qa_s28b_classify_spec_source(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.qa_s28b_classify_spec_source(uuid) TO service_role;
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
  RETURN public.qa_s28b_classify_spec_source(v_policy);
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

