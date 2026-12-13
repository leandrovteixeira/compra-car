-- QA only: compose the existing human review ledger and canonical price publisher.
CREATE OR REPLACE FUNCTION public.s28_decide_price_finding(
 p_finding uuid,p_fingerprint text,p_expected_review uuid,p_decision text,p_starts_on date DEFAULT null)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
DECLARE actor uuid:=auth.uid();f public.agent_findings;r public.agent_runs;p public.products;
 latest public.agent_reviews;price public.product_public_prices;current_price public.product_public_prices;
 reviewed uuid;source_url text;amount numeric;
BEGIN
 IF actor IS NULL THEN RAISE EXCEPTION 'S28_PRICE_AUTH_REQUIRED';END IF;
 PERFORM public.assert_active_pricing_admin(actor);
 IF p_decision IS NULL OR p_decision NOT IN ('ACCEPT','REJECT','DEFER') THEN RAISE EXCEPTION 'S28_PRICE_DECISION_INVALID';END IF;
 SELECT * INTO f FROM public.agent_findings WHERE id=p_finding FOR UPDATE;
 SELECT * INTO r FROM public.agent_runs WHERE id=f.run_id;
 IF f.id IS NULL OR f.fingerprint IS DISTINCT FROM p_fingerprint OR NOT f.requires_review
   OR f.finding_type NOT IN ('NEW_PRICE','PRICE_CHANGE') OR r.agent_type IS DISTINCT FROM 'PRICE_INTELLIGENCE'
   OR r.status IS DISTINCT FROM 'COMPLETED' OR r.market IS DISTINCT FROM 'BR'
 THEN RAISE EXCEPTION 'S28_PRICE_FINDING_STALE';END IF;
 SELECT * INTO latest FROM public.agent_reviews WHERE finding_id=f.id ORDER BY created_at DESC,id DESC LIMIT 1;
 IF latest.id IS DISTINCT FROM p_expected_review OR latest.decision IN ('ACCEPT','REJECT')
 THEN RAISE EXCEPTION 'S28_PRICE_REVIEW_STALE';END IF;
 IF coalesce(f.subject->>'productId','') !~ '^[1-9][0-9]*$' THEN RAISE EXCEPTION 'S28_PRICE_IDENTITY_UNVERIFIED';END IF;
 SELECT * INTO p FROM public.products WHERE id=(f.subject->>'productId')::bigint AND is_active FOR SHARE;
 IF p.id IS NULL OR p.mmv_id IS NULL OR p.mmv_id::text IS DISTINCT FROM coalesce(f.subject->>'mmvIdentity',f.subject->>'mmvId')
   OR (f.subject ? 'mmvId' AND f.subject->>'mmvId' IS DISTINCT FROM p.mmv_id::text)
   OR p.model_year::text IS DISTINCT FROM f.subject->>'modelYear' OR lower(p.brand) IS DISTINCT FROM lower(r.brand)
   OR nullif(btrim(p.version),'') IS NULL
   OR NOT EXISTS(SELECT FROM public.catalog_mmvs m WHERE m.id=p.mmv_id AND m.market='BR' AND m.status='ACTIVE' AND m.brand=p.brand AND m.model=p.model)
   OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=p.model_year)
 THEN RAISE EXCEPTION 'S28_PRICE_IDENTITY_UNVERIFIED';END IF;
 IF f.proposal->>'currencyCode' IS DISTINCT FROM 'BRL'
   OR coalesce(f.proposal->>'amount','') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$'
 THEN RAISE EXCEPTION 'S28_PRICE_AMOUNT_INVALID';END IF;
 amount:=(f.proposal->>'amount')::numeric;
 IF amount<=0 OR (f.payload ? 'observedAmount' AND (f.payload->>'observedAmount')::numeric IS DISTINCT FROM amount)
   OR (jsonb_typeof(f.payload->'ambiguityReasons')='array' AND jsonb_array_length(f.payload->'ambiguityReasons')>0)
 THEN RAISE EXCEPTION 'S28_PRICE_AMOUNT_INVALID';END IF;
 SELECT e.source_url INTO source_url FROM public.agent_evidence e WHERE e.finding_id=f.id
   AND e.source_url LIKE 'https://%' ORDER BY e.created_at DESC,e.id DESC LIMIT 1;
 IF source_url IS NULL THEN RAISE EXCEPTION 'S28_PRICE_SOURCE_MISSING';END IF;
 IF p_decision='ACCEPT' THEN
   IF p_starts_on IS NULL THEN RAISE EXCEPTION 'S28_PRICE_START_DATE_REQUIRED';END IF;
   PERFORM pg_catalog.pg_advisory_xact_lock(9472,p.id::integer);
   SELECT * INTO current_price FROM public.product_public_prices WHERE product_id=p.id AND status='published'
     ORDER BY starts_on DESC,id DESC LIMIT 1 FOR UPDATE;
   IF (f.finding_type='NEW_PRICE' AND current_price.id IS NOT NULL)
     OR (f.finding_type='PRICE_CHANGE' AND current_price.id::text IS DISTINCT FROM f.payload->>'priorPriceId')
   THEN RAISE EXCEPTION 'S28_PRICE_CANONICAL_CHANGED';END IF;
   INSERT INTO public.product_public_prices(product_id,amount,currency_code,starts_on,ends_on,status,source_type,
     source_reference,source_snapshot,price_type,created_by,updated_by)
   VALUES(p.id,amount,'BRL',p_starts_on,null,'draft','manual',source_url,
     jsonb_build_object('operatorReviewedFindingId',f.id,'findingFingerprint',f.fingerprint,'mmvId',p.mmv_id,'modelYear',p.model_year,'sourceUrl',source_url),
     'msrp',actor,actor) RETURNING * INTO price;
   SELECT * INTO price FROM public.publish_product_public_price(price.id,actor,price.lock_version,gen_random_uuid());
 END IF;
 INSERT INTO public.agent_reviews(finding_id,decision,note,reviewed_by)
 VALUES(f.id,p_decision,CASE WHEN p_decision='ACCEPT' THEN 'Preço canônico publicado nesta decisão: '||price.id::text ELSE 'Decisão humana pela fila de Revisões.' END,actor)
 RETURNING id INTO reviewed;
 RETURN jsonb_build_object('status',CASE p_decision WHEN 'ACCEPT' THEN 'APPROVED' WHEN 'REJECT' THEN 'REJECTED' ELSE 'POSTPONED' END,
   'reviewId',reviewed,'priceId',price.id,'productId',p.id);
END $function$;
REVOKE ALL ON FUNCTION public.s28_decide_price_finding(uuid,text,uuid,text,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.s28_decide_price_finding(uuid,text,uuid,text,date) TO authenticated;
