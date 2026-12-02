-- Sprint 27F: QA-only immutable-source carryover policy.
-- Applies to an exact canonical MMV, never a generic model or sibling trim.
-- Authorization to inherit source applicability is NOT authorization to
-- persist a product value: source rows and canonical aliases require separate checks.

CREATE TABLE IF NOT EXISTS public.agent_spec_source_validities (
 id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 mmv_id uuid NOT NULL REFERENCES public.catalog_mmvs(id),
 market text NOT NULL CHECK(market='BR'),
 brand text NOT NULL CHECK(length(btrim(brand)) BETWEEN 1 AND 100),
 model text NOT NULL CHECK(length(btrim(model)) BETWEEN 1 AND 150),
 version_label text NOT NULL CHECK(length(btrim(version_label)) BETWEEN 2 AND 200),
 generation_key text NOT NULL CHECK(length(btrim(generation_key)) BETWEEN 3 AND 200),
 source_document_id uuid NOT NULL REFERENCES public.agent_spec_documents(id),
 source_run_id uuid NOT NULL REFERENCES public.agent_runs(id),
 source_review_case_id uuid NOT NULL REFERENCES public.agent_review_cases(id),
 valid_from_my smallint NOT NULL CHECK(valid_from_my BETWEEN 1990 AND 2100),
 checked_through_my smallint NOT NULL CHECK(checked_through_my BETWEEN 1990 AND 2100),
 valid_until_my smallint CHECK(valid_until_my BETWEEN 1990 AND 2100),
 section_scope text NOT NULL CHECK(section_scope IN ('EQUIPMENT_5_COL','TECHNICAL_6_COL','OEM_HTML_SPECIFIC','OEM_BULLETIN')),
 status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','VERIFIED','REVOKED')),
 source_scope_sha256 text NOT NULL CHECK(source_scope_sha256 ~ '^[a-f0-9]{64}$'),
 applicability_evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT s27f_validity_my_order CHECK(
   checked_through_my>=valid_from_my AND
   (valid_until_my IS NULL OR valid_until_my>=valid_from_my)
 ),
 UNIQUE(mmv_id,source_document_id,section_scope,valid_from_my)
);
CREATE INDEX IF NOT EXISTS idx_s27f_validity_target ON public.agent_spec_source_validities(mmv_id,status,valid_from_my,checked_through_my);
ALTER TABLE public.agent_spec_source_validities ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.agent_spec_source_validities FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON public.agent_spec_source_validities TO service_role;

CREATE TABLE IF NOT EXISTS public.agent_spec_validity_changes (
 id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
 mmv_id uuid NOT NULL REFERENCES public.catalog_mmvs(id),
 effective_my smallint NOT NULL CHECK(effective_my BETWEEN 1990 AND 2100),
 change_kind text NOT NULL CHECK(change_kind IN ('NEW_GENERATION','FACELIFT','VERSION_RECONFIGURATION','SPEC_OVERRIDE')),
 spec_id bigint REFERENCES public.specs(id),
 status text NOT NULL CHECK(status IN ('PENDING','CONFIRMED','REJECTED')),
 evidence_run_id uuid NOT NULL REFERENCES public.agent_runs(id),
 review_case_id uuid REFERENCES public.agent_review_cases(id),
 reason text NOT NULL CHECK(length(btrim(reason))>=3),
 created_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT s27f_event_scope CHECK (
  (change_kind='SPEC_OVERRIDE' AND spec_id IS NOT NULL) OR
  (change_kind<>'SPEC_OVERRIDE' AND spec_id IS NULL)
 ),
 CONSTRAINT s27f_confirmed_provenance CHECK(status<>'CONFIRMED' OR review_case_id IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_s27f_changes ON public.agent_spec_validity_changes(mmv_id,effective_my,change_kind,spec_id,status);
ALTER TABLE public.agent_spec_validity_changes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.agent_spec_validity_changes FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON public.agent_spec_validity_changes TO service_role;

-- A service-role-only read model. Source attestation can be verified only
-- when the source decision case is actually approved and the source run
-- completed. Generation monitoring must cover the target MY.
CREATE OR REPLACE FUNCTION public.s27f_resolve_spec_source_validity(
 p_product_id integer,p_spec_id bigint,p_source_document_id uuid
) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE
 v_product public.products;
 v_policy public.agent_spec_source_validities;
 v_source public.agent_spec_documents;
 v_run public.agent_runs;
 v_case public.agent_review_cases;
 v_status text;
BEGIN
 IF p_product_id IS NULL OR p_spec_id IS NULL OR p_source_document_id IS NULL
 THEN RAISE EXCEPTION 'S27F_ARGUMENTS_REQUIRED';END IF;
 SELECT * INTO v_product FROM public.products WHERE id=p_product_id;
 IF NOT FOUND OR v_product.mmv_id IS NULL OR v_product.model_year IS NULL
 THEN RETURN pg_catalog.jsonb_build_object('status','TARGET_IDENTITY_NOT_VERIFIED'); END IF;
 IF NOT EXISTS (SELECT 1 FROM public.specs WHERE id=p_spec_id AND is_active=true)
 THEN RETURN pg_catalog.jsonb_build_object('status','CANONICAL_SPEC_MISSING'); END IF;
 SELECT * INTO v_source FROM public.agent_spec_documents WHERE id=p_source_document_id;
 IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_DOCUMENT_MISSING'); END IF;
 SELECT * INTO v_policy FROM public.agent_spec_source_validities
  WHERE mmv_id=v_product.mmv_id AND source_document_id=p_source_document_id
    AND status='VERIFIED' AND market='BR'
    AND lower(brand)=lower(v_product.brand)
    AND lower(model)=lower(v_product.model)
    AND lower(version_label)=lower(v_product.version)
    AND valid_from_my<=v_product.model_year
    AND (valid_until_my IS NULL OR v_product.model_year<=valid_until_my)
  ORDER BY valid_from_my DESC LIMIT 1;
 IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object(
   'status','SOURCE_ATTESTATION_REQUIRED','mayApplyProductValue',false
 );END IF;
 SELECT * INTO v_run FROM public.agent_runs WHERE id=v_policy.source_run_id;
 SELECT * INTO v_case FROM public.agent_review_cases WHERE id=v_policy.source_review_case_id;
 IF v_run.status IS DISTINCT FROM 'COMPLETED' OR
    v_case.status IS DISTINCT FROM 'APPROVED' OR
    v_case.case_kind IS DISTINCT FROM 'SPEC_SOURCE_VALIDITY' OR
    v_case.source_ref IS DISTINCT FROM v_source.id::text OR
    v_source.content_sha256 IS DISTINCT FROM v_policy.source_scope_sha256 OR
    v_policy.checked_through_my<v_product.model_year OR
    v_policy.generation_key IS NULL OR
    length(btrim(v_policy.generation_key))<3
 THEN RETURN pg_catalog.jsonb_build_object(
   'status','SOURCE_ATTESTATION_OR_MONITORING_REQUIRED','mayApplyProductValue',false
 );END IF;
 IF EXISTS (SELECT 1 FROM public.agent_spec_validity_changes e
   WHERE e.mmv_id=v_policy.mmv_id AND
    e.effective_my>v_policy.valid_from_my AND e.effective_my<=v_product.model_year
    AND e.status='PENDING'
    AND (e.change_kind<>'SPEC_OVERRIDE' OR e.spec_id=p_spec_id))
 THEN RETURN pg_catalog.jsonb_build_object(
   'status','UNVERIFIED_CHANGE_PENDING','mayApplyProductValue',false); END IF;
 IF EXISTS (SELECT 1 FROM public.agent_spec_validity_changes e
   JOIN public.agent_runs r ON r.id=e.evidence_run_id
   JOIN public.agent_review_cases c ON c.id=e.review_case_id
   WHERE e.mmv_id=v_policy.mmv_id AND
     e.effective_my>v_policy.valid_from_my AND e.effective_my<=v_product.model_year
     AND e.status='CONFIRMED' AND r.status='COMPLETED'
     AND c.status='APPROVED'
     AND (e.change_kind<>'SPEC_OVERRIDE' OR e.spec_id=p_spec_id))
 THEN RETURN pg_catalog.jsonb_build_object(
   'status','SUPERSEDED_BY_CONFIRMED_CHANGE','mayApplyProductValue',false); END IF;
 -- A malformed confirmed event cannot be silently ignored.
 IF EXISTS (SELECT 1 FROM public.agent_spec_validity_changes e
   WHERE e.mmv_id=v_policy.mmv_id AND
     e.effective_my>v_policy.valid_from_my AND e.effective_my<=v_product.model_year
     AND e.status='CONFIRMED'
     AND (e.change_kind<>'SPEC_OVERRIDE' OR e.spec_id=p_spec_id))
 THEN RETURN pg_catalog.jsonb_build_object(
   'status','UNVERIFIED_CHANGE_EVENT','mayApplyProductValue',false); END IF;
 -- A new real generation/facelift/reconfiguration finding is a change
 -- signal even before an operator completes the classification review.
 -- Rejected findings do not block. QA fixtures are never evidence.
 IF EXISTS (
  SELECT 1 FROM public.agent_findings gf
  JOIN public.agent_runs gr ON gr.id=gf.run_id
  LEFT JOIN LATERAL (
   SELECT r.decision FROM public.agent_reviews r
   WHERE r.finding_id=gf.id ORDER BY r.created_at DESC,r.id DESC LIMIT 1
  ) grv ON true
  WHERE gf.finding_type='AMBIGUOUS_MMV'
    AND gf.payload->>'reasonCode'='GENERATION_CHANGE_REVIEW'
    AND gf.payload->>'qaFixture' IS DISTINCT FROM 'true'
    AND gf.subject->>'currentMmvId'=v_product.mmv_id::text
    AND (gf.subject->>'currentModelYear') ~ '^[0-9]{4}
  THEN 'DIRECT_SOURCE_VALID' ELSE 'CARRYOVER_ELIGIBLE' END;
 RETURN pg_catalog.jsonb_build_object(
   'status',v_status,'sourceValidityId',v_policy.id,
   'generationKey',v_policy.generation_key,
   'inheritedFromMy',CASE WHEN v_status='CARRYOVER_ELIGIBLE'
     THEN v_policy.valid_from_my ELSE null END,
   'modelYear',v_product.model_year,
   'sectionScope',v_policy.section_scope,
   'mayReuseCanonicalAlias',true,'mayApplyProductValue',false,
   'sourceDocumentId',v_source.id
 );
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27f_resolve_spec_source_validity(integer,bigint,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27f_resolve_spec_source_validity(integer,bigint,uuid)
 TO service_role;

    AND (gf.subject->>'currentModelYear')::integer>v_policy.valid_from_my
    AND (gf.subject->>'currentModelYear')::integer<=v_product.model_year
    AND gf.proposal->>'action'='REVIEW_GENERATION_CHANGE'
    AND gf.proposal->>'changeType' IN
      ('NEW_GENERATION','FACELIFT','MAJOR_CHANGE','MINOR_CHANGE')
    AND gr.agent_type='MMV_DISCOVERY' AND gr.status='COMPLETED'
    AND (grv.decision IS NULL OR grv.decision IN ('ACCEPT','DEFER'))
 ) THEN RETURN pg_catalog.jsonb_build_object(
  'status','GENERATION_FINDING_REVALIDATION_REQUIRED',
  'mayApplyProductValue',false);
 END IF;
 v_status:=CASE WHEN v_product.model_year=v_policy.valid_from_my
  THEN 'DIRECT_SOURCE_VALID' ELSE 'CARRYOVER_ELIGIBLE' END;
 RETURN pg_catalog.jsonb_build_object(
   'status',v_status,'sourceValidityId',v_policy.id,
   'generationKey',v_policy.generation_key,
   'inheritedFromMy',CASE WHEN v_status='CARRYOVER_ELIGIBLE'
     THEN v_policy.valid_from_my ELSE null END,
   'modelYear',v_product.model_year,
   'sectionScope',v_policy.section_scope,
   'mayReuseCanonicalAlias',true,'mayApplyProductValue',false,
   'sourceDocumentId',v_source.id
 );
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27f_resolve_spec_source_validity(integer,bigint,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27f_resolve_spec_source_validity(integer,bigint,uuid)
 TO service_role;
