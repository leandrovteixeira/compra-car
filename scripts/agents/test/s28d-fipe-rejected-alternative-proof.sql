DO $$ DECLARE p public.products; s jsonb;
BEGIN
 SELECT * INTO STRICT p FROM public.products WHERE id=1236 AND brand='Ford' AND model_year=2027;
 s:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','Ford',jsonb_build_object('productId',p.id::text,'mmvId',p.mmv_id,'model',p.model,'version',p.version,'modelYear',p.model_year),null);
 IF s->>'eligibility'<>'true' THEN RAISE EXCEPTION 'RANGER_VALID_CANONICAL_PRICE_REMAINS_BLOCKED: %',s;END IF;
 IF EXISTS(SELECT FROM public.agent_review_cases WHERE scope_key='s28d:fipe-reconciled:878cc747-4323-42f9-80de-d35d4b0b8a3b' AND status<>'REJECTED') THEN RAISE EXCEPTION 'REJECTED_ALTERNATIVE_CHANGED';END IF;
END $$;
