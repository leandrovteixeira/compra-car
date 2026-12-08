-- S27F QA: verified source validity wakes a deterministic carryover worker.
-- No OpenAI call, no source guess and no cross-version value copying.
CREATE UNIQUE INDEX IF NOT EXISTS s27f_carryover_inflight_job
 ON public.agent_jobs ((input->>'specCarryoverFusionRunId'),(input->>'specCarryoverProductId'))
 WHERE job_type='SPEC_INTELLIGENCE'
   AND status IN ('QUEUED','RUNNING')
   AND input ? 'specCarryoverFusionRunId';

CREATE OR REPLACE FUNCTION public.s27f_run_verified_carryover(
 p_product_id integer,p_fusion_run_id uuid,p_dry_run boolean DEFAULT true
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE
 r public.agent_runs; p public.products;
 d public.agent_spec_documents;
 v_scope public.agent_spec_source_validities;
 v_count integer; v_ordinal integer;
 v_row jsonb; v_receipt jsonb;
 v_applied integer:=0;v_existing integer:=0;
 v_review integer:=0;v_source_unverified integer:=0;
 v_blocked integer:=0;v_eligible integer:=0;
BEGIN
 IF p_product_id IS NULL OR p_fusion_run_id IS NULL
 THEN RAISE EXCEPTION 'S27F_BATCH_PARAMETERS_REQUIRED';END IF;
 SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
 SELECT * INTO p FROM public.products WHERE id=p_product_id;
 IF r.id IS NULL OR p.id IS NULL OR p.mmv_id IS NULL OR
  r.status IS DISTINCT FROM 'COMPLETED' OR
  r.run_mode IS DISTINCT FROM 'SOURCE_FUSION_REVIEW_ONLY' OR
  r.input->>'targetProductId' IS DISTINCT FROM p.id::text OR
  r.summary->>'sourceQualityGate' IS DISTINCT FROM 'S27D_FORD_V1' OR
  jsonb_typeof(r.summary->'proposals') IS DISTINCT FROM 'array'
 THEN RETURN pg_catalog.jsonb_build_object('status','UNVERIFIED_INPUT');END IF;
 v_count:=jsonb_array_length(r.summary->'proposals');
 IF v_count<1 OR v_count>250
 THEN RETURN pg_catalog.jsonb_build_object('status','UNEXPECTED_SOURCE_SIZE');END IF;
 SELECT * INTO d FROM public.agent_spec_documents
 WHERE content_sha256=r.input->>'pdfSha256'
 ORDER BY created_at DESC LIMIT 1;
 IF d.id IS NULL THEN RETURN pg_catalog.jsonb_build_object('status','SOURCE_DOCUMENT_MISSING');END IF;
 SELECT * INTO v_scope FROM public.agent_spec_source_validities s
 JOIN public.agent_review_cases c ON c.id=s.source_review_case_id
 JOIN public.agent_runs source_run ON source_run.id=s.source_run_id
 WHERE s.mmv_id=p.mmv_id AND s.source_document_id=d.id AND
  s.market='BR' AND lower(s.brand)=lower(p.brand) AND
  lower(s.model)=lower(p.model) AND lower(s.version_label)=lower(p.version) AND
  s.status='VERIFIED' AND s.section_scope='EQUIPMENT_5_COL' AND
  s.valid_from_my<=p.model_year AND s.checked_through_my>=p.model_year AND
  (s.valid_until_my IS NULL OR s.valid_until_my>=p.model_year) AND
  s.source_scope_sha256=d.content_sha256 AND
  source_run.status='COMPLETED' AND
  c.status='APPROVED' AND c.case_kind='SPEC_SOURCE_VALIDITY' AND
  c.source_ref=d.id::text
 ORDER BY s.valid_from_my DESC LIMIT 1;
 IF v_scope.id IS NULL THEN RETURN pg_catalog.jsonb_build_object(
  'status','SOURCE_ATTESTATION_REQUIRED','rowsAvailable',v_count,
  'mutated',false);END IF;
 IF p_dry_run THEN RETURN pg_catalog.jsonb_build_object(
  'status','SOURCE_VERIFIED_DRY_RUN','rowsAvailable',v_count,
  'sourceValidityId',v_scope.id,'mutated',false);END IF;
 FOR v_ordinal IN 1..v_count LOOP
  v_row:=r.summary->'proposals'->(v_ordinal-1);
  IF v_row->>'quality' NOT IN ('PDF_ONLY_UNVERIFIED','CORROBORATED') OR
     v_row->>'decision' IS DISTINCT FROM 'REVIEW_REQUIRED'
  THEN v_blocked:=v_blocked+1;CONTINUE;END IF;
  v_eligible:=v_eligible+1;
  v_receipt:=public.s27f_apply_carried_pdf_spec(p_product_id,p_fusion_run_id,v_ordinal);
  CASE v_receipt->>'status'
   WHEN 'CARRYOVER_APPLIED' THEN v_applied:=v_applied+1;
   WHEN 'ALREADY_CONFIRMED' THEN v_existing:=v_existing+1;
   WHEN 'CANONICAL_ALIAS_REVIEW_REQUIRED' THEN v_review:=v_review+1;
   WHEN 'SOURCE_CARRYOVER_BLOCKED' THEN v_source_unverified:=v_source_unverified+1;
   ELSE v_blocked:=v_blocked+1;
  END CASE;
 END LOOP;
 RETURN pg_catalog.jsonb_build_object('status','PROCESSED',
  'sourceValidityId',v_scope.id,'rowsAvailable',v_count,
  'rowsEligible',v_eligible,'applied',v_applied,'alreadyConfirmed',v_existing,
  'canonicalReviewsNeeded',v_review,'sourceBlocked',v_source_unverified,
  'otherBlocked',v_blocked,'mutated',v_applied>0);
END;
$fn$;
REVOKE ALL ON FUNCTION public.s27f_run_verified_carryover(integer,uuid,boolean)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.s27f_run_verified_carryover(integer,uuid,boolean)
 TO service_role;

CREATE OR REPLACE FUNCTION public.s27f_enqueue_source_validity_approved()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_run public.agent_runs;v_case public.agent_review_cases;
 v_product public.products;
BEGIN
 IF NEW.status<>'VERIFIED' OR NEW.section_scope<>'EQUIPMENT_5_COL' OR
   NEW.market<>'BR' OR NEW.brand<>'Ford' OR
   (TG_OP='UPDATE' AND OLD.status='VERIFIED' AND
    OLD.checked_through_my=NEW.checked_through_my)
 THEN RETURN NEW;END IF;
 SELECT * INTO v_run FROM public.agent_runs WHERE id=NEW.source_run_id;
 SELECT * INTO v_case FROM public.agent_review_cases WHERE id=NEW.source_review_case_id;
 IF v_run.status IS DISTINCT FROM 'COMPLETED' OR
  v_run.run_mode IS DISTINCT FROM 'SOURCE_FUSION_REVIEW_ONLY' OR
  v_case.status IS DISTINCT FROM 'APPROVED' OR
  v_case.case_kind IS DISTINCT FROM 'SPEC_SOURCE_VALIDITY' OR
  v_case.source_ref IS DISTINCT FROM NEW.source_document_id::text
 THEN RETURN NEW;END IF;
 SELECT * INTO v_product FROM public.products
  WHERE id=(v_run.input->>'targetProductId')::integer AND mmv_id=NEW.mmv_id;
 IF v_product.id IS NULL OR v_product.model_year<NEW.valid_from_my OR
  v_product.model_year>NEW.checked_through_my
 THEN RETURN NEW;END IF;
 INSERT INTO public.agent_jobs(job_type,status,market,brand,input)
 VALUES('SPEC_INTELLIGENCE','QUEUED','BR','Ford',
  jsonb_build_object('specCarryoverFusionRunId',v_run.id,
   'specCarryoverProductId',v_product.id,
   'reason','VERIFIED_SOURCE_VALIDITY_CARRYOVER'))
 ON CONFLICT DO NOTHING;
 RETURN NEW;
END;
$fn$;
DROP TRIGGER IF EXISTS s27f_enqueue_source_validity_approved ON public.agent_spec_source_validities;
CREATE TRIGGER s27f_enqueue_source_validity_approved
 AFTER INSERT OR UPDATE OF status,checked_through_my
 ON public.agent_spec_source_validities
 FOR EACH ROW EXECUTE FUNCTION public.s27f_enqueue_source_validity_approved();
REVOKE ALL ON FUNCTION public.s27f_enqueue_source_validity_approved()
 FROM PUBLIC,anon,authenticated;
