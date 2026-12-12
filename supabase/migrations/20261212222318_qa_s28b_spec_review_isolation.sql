CREATE OR REPLACE FUNCTION public.qa_s28b_stage_proposal(p_agent text, p_brand text, p_target jsonb, p_handoff uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  mmv uuid; product bigint; my int; canonical jsonb; evidence jsonb; receipt jsonb;
  reason text; eligible boolean:=false; scope_brand text:=upper(btrim(p_brand)); target jsonb:=coalesce(p_target,'null'::jsonb);
  stage_reviews jsonb; stage_blocked boolean;
begin
  if p_agent in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') then
    mmv:=(p_target->>'mmvId')::uuid;
    canonical:=public.qa_s28b_fipe_proposal(mmv);
    if canonical is null or upper(btrim(canonical->>'brand')) is distinct from scope_brand
      or canonical#>>'{target,model}' is distinct from p_target->>'model'
      or canonical#>>'{target,version}' is distinct from p_target->>'version'
      or nullif(btrim(p_target->>'version'),'') is null then return null; end if;
    if p_agent='FIPE_DISCOVERY' then return canonical; end if;
  end if;

  if p_agent in ('WATCHER','BRAND_CONNECTOR') then
    if jsonb_typeof(target) is distinct from 'null' then return null; end if;
    -- An approved Watcher case must carry its scoped brand receipt.
    select jsonb_build_array(c.id,c.revision,c.source_snapshot_fingerprint,d.id) into receipt
    from public.agent_review_cases c
    join public.agent_decision_events d on d.case_id=c.id and d.prior_case_revision=c.revision-1
    where c.id=p_handoff and c.source_kind='WATCHER' and c.status='APPROVED'
      and d.resulting_status='APPROVED' and d.snapshot_fingerprint=c.source_snapshot_fingerprint
      and d.effect_receipt->>'market'='BR' and upper(btrim(d.effect_receipt->>'brand'))=scope_brand;
    evidence:=receipt;
    eligible:=receipt is not null;
    reason:=case when not eligible then 'WATCHER_REVIEW_RECEIPT_REQUIRED'
      when p_agent='WATCHER' then 'EXISTING_WATCHER_HANDOFF' else 'BRAND_PAID_AUTHORIZATION_REQUIRED' end;
  elsif p_agent='MMV_DISCOVERY' then
    if nullif(btrim(p_target->>'model'),'') is null or nullif(btrim(p_target->>'version'),'') is null
      or p_target->>'mmvId' is not null or p_target->>'productId' is not null or p_target->>'modelYear' is not null
    then return null; end if;
    select jsonb_build_array(f.id,f.fingerprint,r.id,r.decision) into receipt
    from public.agent_findings f join public.agent_runs ar on ar.id=f.run_id
    left join lateral (
      select id,decision from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1
    ) r on true
    where f.id=p_handoff and ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED'
      and ar.market='BR' and upper(btrim(ar.brand))=scope_brand
      and not exists(select 1 from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM'
        and c.source_ref=f.id::text and c.status<>'APPROVED');
    evidence:=jsonb_build_array(receipt,(select jsonb_agg(m.id order by m.id) from public.catalog_mmvs m
      where m.market='BR' and m.status='ACTIVE' and upper(btrim(m.brand))=scope_brand
        and upper(btrim(m.model))=upper(btrim(p_target->>'model'))
        and upper(btrim(m.official_version_label))=upper(btrim(p_target->>'version'))));
    eligible:=receipt->>3='ACCEPT' and evidence->>1 is null;
    reason:=case when evidence->>1 is not null then 'CANONICAL_MMV_EXISTS'
      when eligible then 'MMV_PAID_AUTHORIZATION_REQUIRED' else 'BRAND_REVIEW_RECEIPT_REQUIRED' end;
  elsif p_agent='PRODUCT_YEAR' then
    if p_target is distinct from canonical->'target' then return null; end if;
    -- A completed, scoped FIPE job must actually have attempted a query.
    select jsonb_build_array(j.id,j.completed_at,ar.id,ar.summary) into receipt
    from public.agent_jobs j join public.agent_runs ar on ar.id=j.run_id
    where j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.status='COMPLETED'
      and j.input->>'mmvId'=mmv::text and j.completed_at>now()-interval '30 days'
      and ar.status='COMPLETED' and ar.provider='parallelum-v2'
      and case when jsonb_typeof(ar.summary->'requests')='number'
        then (ar.summary->>'requests')::numeric>0 else false end
    order by j.completed_at desc,j.id desc limit 1;
    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));
    eligible:=receipt is not null and canonical->>'eligibility'='ELIGIBLE' and canonical->>'reviewBlocked'='false';
    reason:=case when canonical->>'eligibility'='HAS_CANONICAL_MY' then 'CANONICAL_MY_EXISTS'
      when canonical->>'reviewBlocked'='true' or canonical->>'eligibility' in ('FIPE_MY_PENDING','FIPE_MAPPING_PENDING')
        then 'DEPENDENCY_OR_REVIEW_BLOCKED'
      when canonical->>'eligibility'='FIPE_MY_AVAILABLE' then 'FIPE_MY_AVAILABLE'
      when eligible then 'MY_FALLBACK_AUTHORIZATION_REQUIRED' else 'FIPE_FIRST_NOT_RESOLVED' end;
  elsif p_agent in ('PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') then
    product:=(p_target->>'productId')::bigint;
    my:=(p_target->>'modelYear')::int;
    select jsonb_build_array(pr.id,pr.updated_at,y.id,y.updated_at) into receipt
    from public.products pr join public.catalog_mmv_model_years y on y.mmv_id=pr.mmv_id and y.model_year=pr.model_year
    where pr.id=product and pr.mmv_id=mmv and pr.model_year=my and pr.is_active
    order by y.id limit 1;
    if receipt is null then return null; end if;
    -- MY reviews block only their own year. Identity reviews remain MMV-wide.
    canonical:=jsonb_set(canonical,'{reviewBlocked}',to_jsonb(coalesce((
      select bool_or(case when c.id is not null then c.status<>'APPROVED'
        else coalesce(rv.decision,'WAITING')<>'ACCEPT' end)
      from public.agent_findings uf join public.agent_runs ur on ur.id=uf.run_id
      left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=uf.id::text
      left join lateral (select decision from public.agent_reviews where finding_id=uf.id
        order by created_at desc,id desc limit 1) rv on true
      where uf.requires_review and ur.agent_type not in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
        and (uf.subject->>'mmvId'=mmv::text or uf.subject_key=mmv::text)
        and (ur.agent_type not in ('PRODUCT_YEAR','MODEL_YEAR')
          or uf.subject->>'modelYear'=my::text)
    ),false)));
    select jsonb_agg(jsonb_build_array(f.id,f.fingerprint,c.id,c.revision,c.status,r.id,r.decision)
      order by f.id,c.id),coalesce(bool_or(case when c.id is not null then c.status<>'APPROVED'
        else coalesce(r.decision,'WAITING')<>'ACCEPT' end),false)
    into stage_reviews,stage_blocked
    from public.agent_findings f join public.agent_runs ar on ar.id=f.run_id
    left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text
    left join lateral (
      select id,decision from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1
    ) r on true
    where f.requires_review and ar.agent_type=p_agent and (
      f.subject->>'productId'=product::text or (f.subject->>'mmvId'=mmv::text
        and (f.subject->>'modelYear' is null or f.subject->>'modelYear'=my::text))
    );
    if p_agent='PRICE_INTELLIGENCE' then
      evidence:=(select jsonb_agg(to_jsonb(v) order by v.id)
        from public.vw_current_product_public_prices v where v.product_id=product);
      eligible:=not stage_blocked and canonical->>'reviewBlocked'='false' and evidence is null;
      reason:=case when evidence is not null then 'CURRENT_PUBLIC_PRICE_EXISTS'
        when eligible then 'PRICE_COMPACT_PERMIT_REQUIRED' else 'DEPENDENCY_OR_REVIEW_BLOCKED' end;
    else
      evidence:=(select jsonb_agg(to_jsonb(v) order by v.id)
        from public.agent_spec_source_validities v
        join public.agent_review_cases c on c.id=v.source_review_case_id and c.status='APPROVED'
        where v.mmv_id=mmv and v.market='BR' and v.status='VERIFIED'
          and my between v.valid_from_my and least(v.checked_through_my,coalesce(v.valid_until_my,v.checked_through_my)));
      eligible:=not stage_blocked and canonical->>'reviewBlocked'='false' and evidence is not null;
      reason:=case when stage_blocked or canonical->>'reviewBlocked'='true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when eligible then 'SPEC_PAID_AUTHORIZATION_REQUIRED' else 'SPEC_SOURCE_NOT_APPLICABLE' end;
    end if;
    -- Price and Spec do not share downstream evidence; a change in one does not invalidate the other.
    evidence:=jsonb_build_array(receipt,canonical->'reviewBlocked',stage_reviews,evidence);
  else
    return null;
  end if;
  return jsonb_build_object('target',target,'brand',scope_brand,'eligibility',coalesce(eligible,false),
    'reason',reason,'evidenceVersion',md5(jsonb_build_array(p_agent,scope_brand,target,p_handoff,evidence)::text));
end $function$;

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
 IF actor_role IS NULL OR actor_role NOT IN ('admin','master') THEN RAISE EXCEPTION 'S27F_NOT_AUTHORIZED';END IF;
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
