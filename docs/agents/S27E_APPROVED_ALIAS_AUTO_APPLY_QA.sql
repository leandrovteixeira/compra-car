-- S27E: approved vocabulary aliases may be reused across verified versions.
-- QA only. No user approval spoofing. Persist per-version source observations and
-- immutable alias decision provenance, never clone a previous product's value.
CREATE TABLE IF NOT EXISTS public.agent_spec_alias_auto_applications (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 product_id integer NOT NULL REFERENCES public.products(id),
 model_year smallint NOT NULL,
 spec_id bigint NOT NULL REFERENCES public.specs(id),
 finding_id uuid NOT NULL REFERENCES public.agent_findings(id),
 fusion_run_id uuid NOT NULL REFERENCES public.agent_runs(id),
 alias_decision_event_id uuid NOT NULL REFERENCES public.agent_decision_events(id),
 observation_id uuid NOT NULL REFERENCES public.agent_spec_observations(id),
 source_pdf_sha256 text NOT NULL,
 source_html_sha256 text NOT NULL,
 applied_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(product_id,model_year,spec_id,finding_id)
);
ALTER TABLE public.agent_spec_alias_auto_applications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.agent_spec_alias_auto_applications FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON TABLE public.agent_spec_alias_auto_applications TO service_role;

CREATE OR REPLACE FUNCTION public.s27e_auto_apply_approved_spec_alias(p_finding uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE
 f public.agent_findings;
 r public.agent_runs;
 fusion public.agent_runs;
 p public.products;
 spec public.specs;
 src jsonb;
 idx integer;
 target_id bigint;
 n_target integer;
 v_alias public.spec_field_aliases;
 v_alias_count integer;
 v_kind text;
 v_label text;
 v_value numeric;
 v_present boolean;
 v_unit text;
 v_availability text;
 v_doc uuid;
 v_obs uuid;
 v_original public.product_specs;
 v_existing_sel public.agent_spec_selected_values;
 v_result jsonb;
BEGIN
 IF p_finding IS NULL THEN RAISE EXCEPTION 'S27E_FINDING_REQUIRED'; END IF;
 SELECT * INTO f FROM public.agent_findings WHERE id=p_finding FOR UPDATE;
 IF NOT FOUND OR f.finding_type NOT IN ('SPEC_ALIAS_AUTO_APPLY','SPEC_VALUE_REVIEW') OR
    f.proposal->>'sourceQuality'<>'CORROBORATED' OR
    f.subject->>'brand'<>'Ford' OR
    f.payload->>'sourceQualityGate'<>'S27D_FORD_V1'
 THEN RAISE EXCEPTION 'S27E_FINDING_NOT_VERIFIED'; END IF;
 SELECT * INTO r FROM public.agent_runs WHERE id=f.run_id;
 IF NOT FOUND OR r.status<>'COMPLETED' OR r.agent_type<>'SPEC_INTELLIGENCE'
    OR r.market<>'BR' OR r.brand<>'Ford'
 THEN RAISE EXCEPTION 'S27E_RUN_NOT_VERIFIED'; END IF;
 SELECT * INTO fusion FROM public.agent_runs
    WHERE id=(f.payload->>'sourceFusionRunId')::uuid;
 IF NOT FOUND OR fusion.status<>'COMPLETED' OR
    fusion.run_mode<>'SOURCE_FUSION_REVIEW_ONLY' OR
    fusion.summary->>'sourceQualityGate'<>'S27D_FORD_V1' OR
    fusion.summary->>'htmlEvidenceMode'<>'LIVE_HTML' OR
    fusion.summary->>'reviewOnly'<>'true'
 THEN RAISE EXCEPTION 'S27E_FUSION_NOT_VERIFIED'; END IF;
 SELECT * INTO p FROM public.products
  WHERE id=(f.subject->>'productId')::integer FOR SHARE;
 IF NOT FOUND OR p.brand<>'Ford' OR p.model<>f.subject->>'model' OR
    p.version<>f.subject->>'officialVersionLabel' OR
    p.model_year<>(f.subject->>'modelYear')::integer OR p.mmv_id IS NULL OR
    fusion.input->>'targetProductId'<>p.id::text
 THEN RAISE EXCEPTION 'S27E_PRODUCT_IDENTITY_NOT_VERIFIED'; END IF;
 idx:=(f.payload->>'sourceOrdinal')::integer;
 IF idx IS NULL OR idx<1 OR idx>jsonb_array_length(fusion.summary->'proposals')
 THEN RAISE EXCEPTION 'S27E_SOURCE_ORDINAL_INVALID'; END IF;
 src:=fusion.summary->'proposals'->(idx-1);
 IF src->>'quality'<>'CORROBORATED' OR
    src->>'reason'<>'BOTH_OFFICIAL_SOURCES_CORROBORATE' OR
    src->>'decision'<>'REVIEW_REQUIRED' OR
    jsonb_array_length(src->'evidence')<2 OR
    src->>'concept' IS DISTINCT FROM f.proposal->>'sourceLabel' OR
    src->>'value' IS DISTINCT FROM f.proposal->>'rawValue' OR
    src->>'unit' IS DISTINCT FROM f.proposal->>'inputUnit' OR
    src->>'availability' IS DISTINCT FROM f.proposal->>'availability'
 THEN RAISE EXCEPTION 'S27E_SOURCE_VALUE_STALE'; END IF;
 IF f.finding_type='SPEC_VALUE_REVIEW' AND EXISTS(
    SELECT 1 FROM public.agent_review_cases c
    WHERE c.source_ref=f.id::text AND c.status NOT IN ('WAITING','POSTPONED')
 ) THEN RETURN jsonb_build_object('status','SKIP_REVIEW_ALREADY_RESOLVED'); END IF;
 v_label:=f.proposal->>'sourceLabel';
 v_kind:=f.proposal->>'kind';
 IF v_kind NOT IN ('binary','numeric') OR length(coalesce(v_label,''))<2 OR
    length(v_label)>250 THEN RAISE EXCEPTION 'S27E_ALIAS_LABEL_INVALID'; END IF;
 v_availability:=src->>'availability';
 IF v_availability NOT IN ('STANDARD','NOT_AVAILABLE')
 THEN RAISE EXCEPTION 'S27E_AVAILABILITY_AMBIGUOUS'; END IF;
 -- Alias must be an operator-approved scoped decision, never just a text match.
 SELECT count(DISTINCT a.target_spec_id),count(*) INTO n_target,v_alias_count
 FROM public.spec_field_aliases a
 JOIN public.agent_decision_events d ON d.id=a.decision_event_id
 JOIN public.agent_review_cases c ON c.id=d.case_id
 WHERE a.locale='pt-BR' AND a.source_context_key='FORD'
   AND a.value_type=v_kind AND a.status='CONFIRMED'
   AND a.alias_key=pg_catalog.regexp_replace(pg_catalog.lower(pg_catalog.btrim(v_label)),'[[:space:]]+',' ','g')
   AND d.action IN ('MERGE','APPROVE') AND d.resulting_status='APPROVED'
   AND c.status='APPROVED';
 IF n_target<>1 OR v_alias_count<>1
 THEN RETURN jsonb_build_object('status','REVIEW_REQUIRED','reason','ALIAS_MISSING_OR_CONFLICTING'); END IF;
 SELECT a.* INTO v_alias FROM public.spec_field_aliases a
 JOIN public.agent_decision_events d ON d.id=a.decision_event_id
 JOIN public.agent_review_cases c ON c.id=d.case_id
 WHERE a.locale='pt-BR' AND a.source_context_key='FORD'
   AND a.value_type=v_kind AND a.status='CONFIRMED'
   AND a.alias_key=pg_catalog.regexp_replace(pg_catalog.lower(pg_catalog.btrim(v_label)),'[[:space:]]+',' ','g')
   AND d.action IN ('MERGE','APPROVE') AND d.resulting_status='APPROVED'
   AND c.status='APPROVED'
 FOR SHARE OF a;
 SELECT * INTO spec FROM public.specs
  WHERE id=v_alias.target_spec_id AND is_active=true AND type=v_kind FOR SHARE;
 IF NOT FOUND OR spec.spec_set IS DISTINCT FROM v_alias.category_key
 THEN RETURN jsonb_build_object('status','REVIEW_REQUIRED','reason','SPEC_SCOPE_MISMATCH'); END IF;
 target_id:=spec.id;
 -- Storage and presentation are separate, both must be internally
 -- consistent. Examples: store 600 Nm, display 61.2 kgfm using the catalog
 -- factor; store 10 inch and display 10 pol. Never rewrite raw values.
 IF v_kind='numeric' AND NOT (
   (pg_catalog.lower(coalesce(spec.unit,''))=
      pg_catalog.lower(coalesce(nullif(spec.display_unit_pt,''),spec.unit,''))
     AND pg_catalog.abs(spec.display_multiplier - 1::numeric)<0.00000001) OR
   (pg_catalog.lower(coalesce(spec.unit,''))='nm' AND
      pg_catalog.lower(coalesce(spec.display_unit_pt,''))='kgfm' AND
      pg_catalog.abs(spec.display_multiplier - 0.101971621297793::numeric)<0.00000001) OR
   (pg_catalog.lower(coalesce(spec.unit,'')) IN ('inch','in') AND
      pg_catalog.lower(coalesce(spec.display_unit_pt,'')) IN ('pol','polegada','polegadas') AND
      pg_catalog.abs(spec.display_multiplier - 1::numeric)<0.00000001) OR
   (pg_catalog.lower(coalesce(spec.unit,''))='years' AND
      pg_catalog.lower(coalesce(spec.display_unit_pt,'')) IN ('ano','anos') AND
      pg_catalog.abs(spec.display_multiplier - 1::numeric)<0.00000001)
 ) THEN RETURN pg_catalog.jsonb_build_object('status','REVIEW_REQUIRED',
    'reason','CANONICAL_DISPLAY_CONVERSION_INVALID'); END IF;
 IF v_kind='numeric' AND (
   (pg_catalog.lower(coalesce(spec.display_pt,spec.detail_pt,spec.detail,'')) ~ 'kgf[.[:space:]-]*m|kgfm'
     AND pg_catalog.lower(coalesce(nullif(spec.display_unit_pt,''),spec.unit,''))<>'kgfm') OR
   (pg_catalog.lower(coalesce(spec.display_pt,spec.detail_pt,spec.detail,'')) ~ '(^|[^a-z])nm([^a-z]|$)'
     AND pg_catalog.lower(coalesce(nullif(spec.display_unit_pt,''),spec.unit,''))<>'nm')
 ) THEN RETURN pg_catalog.jsonb_build_object('status','REVIEW_REQUIRED',
    'reason','CANONICAL_DISPLAY_UNIT_CONFLICT'); END IF;
 v_unit:=nullif(pg_catalog.btrim(src->>'unit'),'');
 IF v_kind='numeric' THEN
   IF v_availability<>'STANDARD' OR
     coalesce(src->>'value','') !~ '^-?[0-9]+([.,][0-9]+)?$' OR
     pg_catalog.lower(coalesce(v_unit,''))<>pg_catalog.lower(coalesce(spec.unit,''))
   THEN RETURN jsonb_build_object('status','REVIEW_REQUIRED','reason','NUMERIC_VALUE_OR_UNIT_INVALID'); END IF;
   v_value:=pg_catalog.replace(src->>'value',',','.')::numeric;
   v_present:=null;
 ELSE
   IF src->>'value' IS NOT NULL
   THEN RETURN jsonb_build_object('status','REVIEW_REQUIRED','reason','BINARY_VALUE_INVALID'); END IF;
   v_present:=v_availability='STANDARD';
   v_value:=null;
 END IF;
 SELECT * INTO v_original FROM public.product_specs
  WHERE product_id=p.id AND equipment_id=target_id FOR UPDATE;
 IF FOUND THEN
   IF v_original.value IS DISTINCT FROM v_value OR
      v_original.is_present IS DISTINCT FROM v_present OR
      coalesce(pg_catalog.lower(v_original.input_unit),'')<>coalesce(pg_catalog.lower(v_unit),'')
   THEN RETURN jsonb_build_object('status','REVIEW_REQUIRED','reason','EXISTING_PRODUCT_VALUE_CONFLICT'); END IF;
 END IF;
 SELECT * INTO v_existing_sel FROM public.agent_spec_selected_values
  WHERE product_id=p.id AND model_year=p.model_year AND spec_id=target_id
   AND measurement_method='MANUFACTURER_APPROVED_ALIAS' FOR UPDATE;
 IF FOUND THEN RETURN jsonb_build_object('status','SKIP_ALREADY_APPLIED','specId',target_id); END IF;
 -- Prior manually confirmed selection is authoritative, even with a different method.
 IF EXISTS(SELECT 1 FROM public.agent_spec_selected_values s
   WHERE s.product_id=p.id AND s.model_year=p.model_year AND s.spec_id=target_id
     AND s.is_confirmed=true)
 THEN RETURN jsonb_build_object('status','SKIP_ALREADY_APPLIED','specId',target_id); END IF;
 INSERT INTO public.agent_spec_documents(source_family_key,source_document_key,
  content_sha256,source_authority,source_url,source_captured_at,import_agent_run_id)
 VALUES('FORD_RANGER_SPEC_ALIAS','FORD_ALIAS_'||(fusion.input->>'pdfRunId'),
  fusion.input->>'pdfSha256','MANUFACTURER',
  src->'evidence'->0->>'sourceUrl',now(),fusion.id)
 ON CONFLICT(source_document_key,content_sha256)
 DO UPDATE SET source_document_key=excluded.source_document_key
 RETURNING id INTO v_doc;
 INSERT INTO public.agent_spec_observations(product_id,model_year,spec_id,
  source_document_id,source_locator,raw_label,raw_value,availability,numeric_value,
  measurement_operator,measurement_method,input_unit,observed_at,confirmation_status)
 VALUES(p.id,p.model_year,target_id,v_doc,'ALIAS_VERIFIED_ROW_'||idx::text,
  v_label,coalesce(src->>'value',v_availability),
  CASE WHEN v_kind='numeric' THEN null ELSE v_availability END,
  v_value,'=','MANUFACTURER_APPROVED_ALIAS',v_unit,now(),'CONFIRMED')
 ON CONFLICT(product_id,model_year,spec_id,source_document_id,source_locator)
 DO UPDATE SET raw_value=excluded.raw_value
 RETURNING id INTO v_obs;
 INSERT INTO public.agent_spec_selected_values(product_id,model_year,spec_id,
  measurement_method,observation_id,is_confirmed)
 VALUES(p.id,p.model_year,target_id,'MANUFACTURER_APPROVED_ALIAS',v_obs,true)
 ON CONFLICT(product_id,model_year,spec_id,measurement_method)
 DO NOTHING;
 INSERT INTO public.product_specs(product_id,equipment_id,value,is_present,input_unit)
 VALUES(p.id,target_id,v_value,v_present,v_unit)
 ON CONFLICT(product_id,equipment_id) DO NOTHING;
 INSERT INTO public.agent_spec_alias_auto_applications(product_id,model_year,spec_id,
  finding_id,fusion_run_id,alias_decision_event_id,observation_id,
  source_pdf_sha256,source_html_sha256)
 VALUES(p.id,p.model_year,target_id,f.id,fusion.id,v_alias.decision_event_id,v_obs,
  src->'evidence'->0->>'sourceSha256',
  src->'evidence'->1->>'sourceSha256')
 ON CONFLICT(product_id,model_year,spec_id,finding_id) DO NOTHING;
 RETURN jsonb_build_object('status','AUTO_APPLIED','specId',target_id,
  'productId',p.id,'modelYear',p.model_year,'value',v_value,
  'isPresent',v_present,'aliasDecisionId',v_alias.decision_event_id);
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27e_auto_apply_approved_spec_alias(uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27e_auto_apply_approved_spec_alias(uuid) TO service_role;
