-- S27F: verified source carryover -> canonical per-product value, atomically.
-- No unchecked MY inference. No fallback from missing HTML to absent.
CREATE TABLE IF NOT EXISTS public.agent_spec_carryover_applications (
 id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 product_id integer NOT NULL REFERENCES public.products(id),
 model_year smallint NOT NULL,
 spec_id bigint NOT NULL REFERENCES public.specs(id),
 source_validity_id uuid NOT NULL REFERENCES public.agent_spec_source_validities(id),
 source_fusion_run_id uuid NOT NULL REFERENCES public.agent_runs(id),
 source_ordinal integer NOT NULL,
 source_document_id uuid NOT NULL REFERENCES public.agent_spec_documents(id),
 source_alias_decision_id uuid NOT NULL REFERENCES public.agent_decision_events(id),
 observation_id uuid NOT NULL REFERENCES public.agent_spec_observations(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(product_id,model_year,spec_id,source_fusion_run_id,source_ordinal)
);
ALTER TABLE public.agent_spec_carryover_applications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.agent_spec_carryover_applications FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT ON public.agent_spec_carryover_applications TO service_role;

CREATE OR REPLACE FUNCTION public.s27f_apply_carried_pdf_spec(
 p_product_id integer,p_fusion_run_id uuid,p_ordinal integer
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE
 p public.products; r public.agent_runs; doc public.agent_spec_documents;
 src jsonb; pdf jsonb; v_label text; v_kind text;
 v_spec public.specs; v_alias public.spec_field_aliases;
 v_alias_count integer; v_target_count integer;
 v_policy jsonb; v_value numeric; v_present boolean; v_unit text;
 v_obs uuid; v_existing public.product_specs;
 v_method text:='MANUFACTURER_CARRYOVER';
 v_id uuid;
BEGIN
 IF p_product_id IS NULL OR p_fusion_run_id IS NULL OR
    p_ordinal IS NULL OR p_ordinal<1 OR p_ordinal>250
 THEN RAISE EXCEPTION 'S27F_CARRYOVER_ARGUMENTS_INVALID';END IF;
 SELECT * INTO p FROM public.products WHERE id=p_product_id;
 SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
 IF p.id IS NULL OR p.mmv_id IS NULL OR
  p.model_year IS NULL OR r.status IS DISTINCT FROM 'COMPLETED' OR
  r.run_mode IS DISTINCT FROM 'SOURCE_FUSION_REVIEW_ONLY' OR
  r.summary->>'sourceQualityGate' IS DISTINCT FROM 'S27D_FORD_V1' OR
  r.input->>'targetProductId' IS DISTINCT FROM p.id::text OR
  r.market IS DISTINCT FROM 'BR' OR
  lower(r.brand) IS DISTINCT FROM lower(p.brand) OR
  jsonb_typeof(r.summary->'proposals') IS DISTINCT FROM 'array' OR
  jsonb_array_length(r.summary->'proposals') < p_ordinal
 THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_OR_IDENTITY_UNVERIFIED');END IF;
 src:=r.summary->'proposals'->(p_ordinal-1);
 IF src->>'quality' NOT IN ('PDF_ONLY_UNVERIFIED','CORROBORATED') OR
  src->>'decision' IS DISTINCT FROM 'REVIEW_REQUIRED' OR
  src->>'availability' NOT IN ('STANDARD','NOT_AVAILABLE') OR
  jsonb_typeof(src->'evidence') IS DISTINCT FROM 'array'
 THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_ROW_NOT_ELIGIBLE');END IF;
 pdf:=src->'evidence'->0;
 IF pdf->>'scope' IS DISTINCT FROM 'XLS_MATRIX_CELL' OR
    pdf->>'sourceSha256' IS DISTINCT FROM r.input->>'pdfSha256' OR
    pdf->>'sourcePage' IS DISTINCT FROM '2' OR
    pdf->>'concept' IS DISTINCT FROM src->>'concept' OR
    pdf->>'availability' IS DISTINCT FROM src->>'availability' OR
    lower(coalesce(pdf->>'evidenceExcerpt','')) NOT LIKE '%coluna impressa 3/5%' OR
    lower(coalesce(pdf->>'evidenceExcerpt','')) LIKE '%secao: dimensions%'
 THEN RETURN pg_catalog.jsonb_build_object('status','MATRIX_ROW_OR_COLUMN_UNVERIFIED'); END IF;
 SELECT * INTO doc FROM public.agent_spec_documents
  WHERE content_sha256=r.input->>'pdfSha256'
    AND source_url=pdf->>'sourceUrl'
  ORDER BY created_at ASC LIMIT 1;
 IF doc.id IS NULL THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_DOCUMENT_MISSING');END IF;
 v_label:=src->>'concept';
 IF v_label IS NULL OR length(btrim(v_label))<2
 THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_LABEL_MISSING'); END IF;
 v_kind:=CASE WHEN src->>'value' IS NULL THEN 'binary'
   WHEN src->>'value' ~ '^-?[0-9]+([.,][0-9]+)?$' THEN 'numeric'
   ELSE 'scale' END;
 IF v_kind='scale'
 THEN RETURN pg_catalog.jsonb_build_object('status','SCALE_REQUIRES_OPTION_MAPPING'); END IF;
 SELECT count(DISTINCT a.target_spec_id),count(*) INTO v_target_count,v_alias_count
 FROM public.spec_field_aliases a
 JOIN public.agent_decision_events e ON e.id=a.decision_event_id
 JOIN public.agent_review_cases c ON c.id=e.case_id
 JOIN public.specs s ON s.id=a.target_spec_id
 WHERE a.locale='pt-BR' AND a.source_context_key=upper(p.brand)
   AND a.value_type=v_kind AND a.status='CONFIRMED'
   AND a.alias_key=pg_catalog.regexp_replace(lower(btrim(v_label)),'[[:space:]]+',' ','g')
   AND e.resulting_status='APPROVED' AND c.status='APPROVED'
   AND s.is_active=true AND s.type=v_kind AND s.spec_set=a.category_key;
 IF v_target_count<>1 OR v_alias_count<>1
 THEN RETURN pg_catalog.jsonb_build_object('status','CANONICAL_ALIAS_REVIEW_REQUIRED');END IF;
 SELECT a.* INTO v_alias FROM public.spec_field_aliases a
 JOIN public.agent_decision_events e ON e.id=a.decision_event_id
 JOIN public.agent_review_cases c ON c.id=e.case_id
 WHERE a.locale='pt-BR' AND a.source_context_key=upper(p.brand)
   AND a.value_type=v_kind AND a.status='CONFIRMED'
   AND a.alias_key=pg_catalog.regexp_replace(lower(btrim(v_label)),'[[:space:]]+',' ','g')
   AND e.resulting_status='APPROVED' AND c.status='APPROVED'
 LIMIT 1;
 SELECT * INTO v_spec FROM public.specs WHERE id=v_alias.target_spec_id AND is_active=true FOR SHARE;
 IF v_spec.id IS NULL OR v_spec.type<>v_kind OR v_spec.spec_set<>v_alias.category_key
 THEN RETURN pg_catalog.jsonb_build_object('status','CANONICAL_SPEC_MISMATCH');END IF;
 v_policy:=public.s27f_resolve_spec_source_validity(p_product_id,v_spec.id,doc.id);
 IF v_policy->>'status' NOT IN ('DIRECT_SOURCE_VALID','CARRYOVER_ELIGIBLE') OR
    v_policy->>'sectionScope' IS DISTINCT FROM 'EQUIPMENT_5_COL'
 THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_CARRYOVER_BLOCKED',
  'sourceDecision',v_policy);END IF;
 IF v_kind='numeric' THEN
  -- Canonical storage units differ legitimately from display units.
  -- Check the configured presentation factor, not simple string equality.
  IF NOT (
    (lower(coalesce(v_spec.unit,''))=
       lower(coalesce(nullif(v_spec.display_unit_pt,''),v_spec.unit,''))
       AND abs(v_spec.display_multiplier-1::numeric)<0.00000001) OR
    (lower(coalesce(v_spec.unit,''))='nm' AND
       lower(coalesce(v_spec.display_unit_pt,''))='kgfm' AND
       abs(v_spec.display_multiplier-0.101971621297793::numeric)<0.00000001) OR
    (lower(coalesce(v_spec.unit,'')) IN ('inch','in') AND
       lower(coalesce(v_spec.display_unit_pt,'')) IN ('pol','polegada','polegadas') AND
       abs(v_spec.display_multiplier-1::numeric)<0.00000001)
  ) THEN RETURN pg_catalog.jsonb_build_object('status','CANONICAL_DISPLAY_CONVERSION_INVALID'); END IF;
  IF src->>'availability'<>'STANDARD' OR
     coalesce(src->>'value','') !~ '^-?[0-9]+([.,][0-9]+)?$' OR
     lower(coalesce(src->>'unit',''))<>lower(coalesce(v_spec.unit,''))
  THEN RETURN pg_catalog.jsonb_build_object('status','NUMERIC_SOURCE_UNIT_MISMATCH'); END IF;
  v_value:=replace(src->>'value',',','.')::numeric;
  v_present:=null;
 ELSE
  IF src->>'value' IS NOT NULL
  THEN RETURN pg_catalog.jsonb_build_object('status','BINARY_VALUE_INCONSISTENT');END IF;
  v_value:=null;v_present:=src->>'availability'='STANDARD';
 END IF;
 -- Reject a conflicting existing product value, even if it was manually entered.
 SELECT * INTO v_existing FROM public.product_specs
   WHERE product_id=p.id AND equipment_id=v_spec.id FOR UPDATE;
 IF FOUND THEN
  IF v_existing.value IS DISTINCT FROM v_value OR
    v_existing.is_present IS DISTINCT FROM v_present OR
    lower(coalesce(v_existing.input_unit,''))<>lower(coalesce(src->>'unit',''))
  THEN RETURN pg_catalog.jsonb_build_object('status','EXISTING_VALUE_CONFLICT');END IF;
 END IF;
 IF EXISTS (SELECT 1 FROM public.agent_spec_selected_values x
   WHERE x.product_id=p.id AND x.model_year=p.model_year AND
     x.spec_id=v_spec.id AND x.is_confirmed=true)
 THEN RETURN pg_catalog.jsonb_build_object('status','ALREADY_CONFIRMED','specId',v_spec.id);END IF;
 INSERT INTO public.agent_spec_observations(
  product_id,model_year,spec_id,source_document_id,source_locator,
  raw_label,raw_value,availability,numeric_value,measurement_operator,
  measurement_method,input_unit,observed_at,inherited_from_model_year,confirmation_status)
 VALUES(p.id,p.model_year,v_spec.id,doc.id,
  'S27F_CARRYOVER_'||p_ordinal::text,v_label,
  coalesce(src->>'value',src->>'availability'),
  CASE WHEN v_kind='binary' THEN src->>'availability' ELSE null END,
  v_value,'=',v_method,nullif(src->>'unit',''),now(),
  (v_policy->>'inheritedFromMy')::smallint,'CONFIRMED')
 ON CONFLICT(product_id,model_year,spec_id,source_document_id,source_locator)
 DO UPDATE SET raw_value=excluded.raw_value
 RETURNING id INTO v_obs;
 INSERT INTO public.agent_spec_selected_values(
  product_id,model_year,spec_id,measurement_method,observation_id,is_confirmed)
 VALUES(p.id,p.model_year,v_spec.id,v_method,v_obs,true)
 ON CONFLICT(product_id,model_year,spec_id,measurement_method) DO NOTHING;
 INSERT INTO public.product_specs(product_id,equipment_id,value,is_present,input_unit)
 VALUES(p.id,v_spec.id,v_value,v_present,nullif(src->>'unit',''))
 ON CONFLICT(product_id,equipment_id) DO NOTHING;
 INSERT INTO public.agent_spec_carryover_applications(
  product_id,model_year,spec_id,source_validity_id,source_fusion_run_id,
  source_ordinal,source_document_id,source_alias_decision_id,observation_id)
 VALUES(p.id,p.model_year,v_spec.id,(v_policy->>'sourceValidityId')::uuid,
  r.id,p_ordinal,doc.id,v_alias.decision_event_id,v_obs)
 ON CONFLICT(product_id,model_year,spec_id,source_fusion_run_id,source_ordinal)
 DO NOTHING RETURNING id INTO v_id;
 RETURN pg_catalog.jsonb_build_object('status','CARRYOVER_APPLIED',
   'productId',p.id,'modelYear',p.model_year,'specId',v_spec.id,
   'value',v_value,'isPresent',v_present,
   'inheritedFromMy',v_policy->'inheritedFromMy',
   'sourceValidityId',v_policy->'sourceValidityId',
   'applicationId',v_id);
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27f_apply_carried_pdf_spec(integer,uuid,integer)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27f_apply_carried_pdf_spec(integer,uuid,integer)
 TO service_role;
