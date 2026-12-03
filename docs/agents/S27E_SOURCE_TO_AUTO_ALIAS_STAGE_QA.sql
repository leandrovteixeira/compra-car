-- S27E source-backed batch: create a review finding only when canonical
-- vocabulary cannot be safely reused. Exact approved aliases are enqueued
-- automatically via the AFTER INSERT trigger, never applied in this function.
CREATE OR REPLACE FUNCTION public.s27e_stage_spec_alias_or_review(p_preview_run uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE
 v_preview public.agent_runs;
 v_fusion public.agent_runs;
 v_c jsonb;
 v_p jsonb;
 v_ordinal integer;
 v_kind text;
 v_label text;
 v_raw text;
 v_unit text;
 v_key text;
 v_type text;
 v_alias_id bigint;
 v_alias_count integer;
 v_auto boolean;
 v_finding uuid;
 v_fingerprint text;
 v_review integer:=0;
 v_autojobs integer:=0;
 v_reused integer:=0;
BEGIN
 SELECT * INTO v_preview FROM public.agent_runs WHERE id=p_preview_run;
 IF NOT FOUND OR v_preview.run_mode<>'SOURCE_QUALITY_CATALOG_PREVIEW_ONLY'
    OR v_preview.status<>'COMPLETED' OR v_preview.market<>'BR' OR
    v_preview.brand<>'Ford' OR v_preview.input->>'productId'<>'1236' OR
    v_preview.summary->>'queuePublicationPending'<>'true' OR
    jsonb_array_length(v_preview.summary->'reviewCandidates')<>42
 THEN RAISE EXCEPTION 'S27E_STAGE_PREVIEW_NOT_VERIFIED'; END IF;
 SELECT * INTO v_fusion FROM public.agent_runs
  WHERE id=(v_preview.input->>'sourceFusionRunId')::uuid;
 IF NOT FOUND OR v_fusion.status<>'COMPLETED' OR
    v_fusion.run_mode<>'SOURCE_FUSION_REVIEW_ONLY' OR
    v_fusion.summary->>'sourceQualityGate'<>'S27D_FORD_V1' OR
    v_fusion.summary->>'htmlEvidenceMode'<>'LIVE_HTML' OR
    v_fusion.input->>'targetProductId'<>'1236'
 THEN RAISE EXCEPTION 'S27E_STAGE_SOURCE_NOT_VERIFIED'; END IF;
 FOR v_c IN SELECT value FROM pg_catalog.jsonb_array_elements(v_preview.summary->'reviewCandidates')
 LOOP
   v_ordinal:=(v_c->>'ordinal')::integer;
   IF v_ordinal IS NULL OR v_ordinal<1 OR
      v_ordinal>pg_catalog.jsonb_array_length(v_fusion.summary->'proposals')
   THEN RAISE EXCEPTION 'S27E_STAGE_ORDINAL_INVALID'; END IF;
   v_p:=v_fusion.summary->'proposals'->(v_ordinal-1);
   IF v_p->>'quality'<>'CORROBORATED' OR
      v_p->>'reason'<>'BOTH_OFFICIAL_SOURCES_CORROBORATE' OR
      v_p->>'decision'<>'REVIEW_REQUIRED' OR
      v_p->>'concept' IS DISTINCT FROM v_c->>'label'
   THEN RAISE EXCEPTION 'S27E_STAGE_SOURCE_INCONSISTENT'; END IF;
   -- Existing QA case or auto finding, for the same version/source/row,
   -- wins over newly classified candidates. Never duplicate the inbox.
   IF EXISTS(SELECT 1 FROM public.agent_findings f
    WHERE f.finding_type IN ('SPEC_ALIAS_AUTO_APPLY','SPEC_VALUE_REVIEW') AND
      f.payload->>'sourceFusionRunId'=v_fusion.id::text AND
      f.payload->>'sourceOrdinal'=v_ordinal::text)
   THEN v_reused:=v_reused+1;CONTINUE; END IF;
   v_label:=v_p->>'concept';
   v_kind:=v_c->>'kind';
   v_raw:=v_p->>'value';
   v_unit:=v_p->>'unit';
   IF v_kind NOT IN ('binary','numeric') THEN RAISE EXCEPTION 'S27E_STAGE_KIND_INVALID';END IF;
   v_key:=pg_catalog.regexp_replace(pg_catalog.lower(pg_catalog.btrim(v_label)),
    '[[:space:]]+',' ','g');
   v_auto:=false;
   -- Strict preflight; final atomic function independently rechecks.
   SELECT count(*) INTO v_alias_count FROM public.spec_field_aliases a
     JOIN public.specs s ON s.id=a.target_spec_id
     JOIN public.agent_decision_events e ON e.id=a.decision_event_id
     JOIN public.agent_review_cases c ON c.id=e.case_id
   WHERE a.locale='pt-BR' AND a.source_context_key='FORD'
     AND a.alias_key=v_key AND a.value_type=v_kind AND a.status='CONFIRMED'
     AND s.is_active=true AND s.type=v_kind AND s.spec_set=a.category_key
     AND e.resulting_status='APPROVED' AND c.status='APPROVED'
     AND (v_kind='binary' AND v_raw IS NULL OR
          v_kind='numeric' AND v_raw ~ '^-?[0-9]+([.,][0-9]+)?$' AND
          pg_catalog.lower(coalesce(v_unit,''))=pg_catalog.lower(coalesce(s.unit,'')))
     AND NOT (v_kind='numeric' AND
       (pg_catalog.lower(coalesce(s.display_pt,s.detail_pt,s.detail,'')) ~ 'kgf[.[:space:]-]*m|kgfm'
          AND pg_catalog.lower(coalesce(s.unit,''))<>'kgfm' OR
        pg_catalog.lower(coalesce(s.display_pt,s.detail_pt,s.detail,'')) ~ '(^|[^a-z])nm([^a-z]|$)'
          AND pg_catalog.lower(coalesce(s.unit,''))<>'nm'));
   IF v_alias_count=1 AND v_c->>'status'='MATCHED_ALIAS' AND
      v_p->>'availability' IN ('STANDARD','NOT_AVAILABLE')
   THEN v_auto:=true; END IF;
   v_type:=CASE WHEN v_auto THEN 'SPEC_ALIAS_AUTO_APPLY'
    ELSE 'SPEC_VALUE_REVIEW' END;
   v_fingerprint:=pg_catalog.md5(p_preview_run::text||':'||
     v_ordinal::text||':'||v_p::text);
   INSERT INTO public.agent_findings(id,run_id,finding_type,fingerprint,
    subject_key,title,summary,confidence,requires_review,subject,proposal,payload)
   VALUES(gen_random_uuid(),p_preview_run,v_type,v_fingerprint,
    pg_catalog.jsonb_build_array('BR',1236,2027,v_ordinal)::text,
    pg_catalog.left('Ford · Ranger · XLS 3.0 4x4 V6 · '||v_label,500),
    CASE WHEN v_auto THEN 'Alias aprovado: aplicação automática condicionada à verificação transacional'
    ELSE 'Canonicalizar spec e aplicar valor após revisão' END,
    null,NOT v_auto,
    pg_catalog.jsonb_build_object('brand','Ford','model','Ranger',
       'officialVersionLabel','XLS 3.0 4x4 V6','productId',1236,'modelYear',2027),
    pg_catalog.jsonb_build_object('action',v_type,'reviewOnly',true,
       'sourceLabel',v_label,'rawValue',v_raw,'availability',v_p->>'availability',
       'inputUnit',v_unit,'sourceQuality','CORROBORATED','kind',v_kind,
       'candidateCodes',v_c->'candidateCodes'),
    pg_catalog.jsonb_build_object('reasonCode',v_type,
       'sourceQualityGate','S27D_FORD_V1',
       'sourceFusionRunId',v_fusion.id,'sourceOrdinal',v_ordinal,
       'sourceUrl',v_p->'evidence'->0->>'sourceUrl',
       'sourceEvidence',v_p->'evidence','automaticCatalogWrites',false))
    RETURNING id INTO v_finding;
   IF v_auto THEN
    v_autojobs:=v_autojobs+1; -- trigger enqueues one supervised worker job
   ELSE
    INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,
      source_ref,source_snapshot_fingerprint,source_observed_at,status)
    VALUES('s27d:spec-value:'||v_finding::text,
      CASE WHEN v_c->>'status'='SPEC_NEW' THEN 'SPEC_NEW' ELSE 'SPEC_AMBIGUOUS' END,
      'AGENT_PLATFORM',v_finding::text,v_fingerprint,v_preview.completed_at,'WAITING')
    ON CONFLICT(scope_key) DO NOTHING;
    v_review:=v_review+1;
   END IF;
 END LOOP;
 RETURN pg_catalog.jsonb_build_object('status','STAGED',
   'reviewCases',v_review,'autoAliasJobs',v_autojobs,
   'existingCasesRetained',v_reused,'canonicalWrites',false);
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27e_stage_spec_alias_or_review(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27e_stage_spec_alias_or_review(uuid) TO service_role;
