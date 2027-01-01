-- Staging. One proof for both inbox projections and the authenticated decision.
create function public.qa_s28h_price_review_evidence(p_ids uuid[])
returns table(finding_id uuid, source_url text, evidence_at timestamptz, observed_amount numeric,
  period jsonb, verified boolean, valid_now boolean, bonus text)
language sql stable security invoker set search_path='' as $$
 with selected as (
  select f.id, f.subject, f.proposal, f.payload, e.source_url, e.created_at, e.excerpt, e.metadata m,
   e.evidence_fingerprint, origin.provider='official-panel' or e.metadata ? 'snapshot' or
     exists(select from public.agent_evidence prev where prev.finding_id=f.id and prev.metadata ? 'snapshot') as panel
  from public.agent_findings f join public.agent_runs origin on origin.id=f.run_id
  join lateral (select * from public.agent_evidence a where a.finding_id=f.id
     order by a.created_at desc,a.id desc limit 1) e on true
  where f.id=any(p_ids) and f.finding_type in ('NEW_PRICE','PRICE_CHANGE')
   and origin.status='COMPLETED' and origin.market='BR' and origin.agent_type='PRICE_INTELLIGENCE'
 ), proof as (
  select s.*, o.amount_brl,
   case when s.panel then
     o.amount_brl>0 and o.source_fingerprint=s.evidence_fingerprint and o.source_url=s.source_url
     and o.product_id::text=s.subject->>'productId' and o.model_year::text=s.subject->>'modelYear'
     and o.market='BR' and o.state='new_price'
     and s.m->>'productId'=o.product_id::text and s.m->>'modelYear'=o.model_year::text
     and s.m->>'mmvId'=coalesce(s.subject->>'mmvIdentity',s.subject->>'mmvId')
     and s.m->>'currencyCode'='BRL' and s.m->>'priceType'='msrp'
     and s.m->'amount'=to_jsonb(o.amount_brl)
     and s.m->>'startsOn' is not null and s.m->>'endsOn' is not null
     and coalesce(s.proposal->>'startsOn',s.m->>'startsOn')=s.m->>'startsOn'
     and coalesce(s.proposal->>'endsOn',s.m->>'endsOn')=s.m->>'endsOn'
     and case when s.proposal->>'amount' ~ '^[0-9]{1,12}([.][0-9]{1,2})?$'
       then (s.proposal->>'amount')::numeric=o.amount_brl else false end
     and r.provider='official-panel' and r.status='COMPLETED' and r.agent_type='PRICE_INTELLIGENCE'
     and r.market='BR' and r.summary->>'finding'=s.id::text and r.summary->>'source'=s.source_url
     and r.input->>'productId'=s.subject->>'productId' and r.input->>'mmvId'=s.m->>'mmvId'
     and r.summary @> jsonb_build_object('amount',o.amount_brl,'startsOn',s.m->>'startsOn',
       'endsOn',s.m->>'endsOn','snapshot',s.m->>'snapshot','locator',s.m->>'locator',
       'priceType','msrp','currencyCode','BRL')
    else s.proposal->>'endsOn' is null end ok
  from selected s left join public.agent_runs r on r.id::text=s.m->>'runId'
  left join public.agent_price_observations o on o.run_id=r.id and o.source_url=s.source_url
 )
 select id, source_url, created_at, case when panel then amount_brl end,
  case when panel and ok then m end,
  coalesce(ok and source_url ~ '^https://[^/@[:space:]]+(/|$)'
    and coalesce(proposal->>'priceType','msrp')='msrp',false),
  case when panel and ok then (now() at time zone 'America/Sao_Paulo')::date
    between (m->>'startsOn')::date and (m->>'endsOn')::date else not panel end,
  case when panel and ok then (regexp_match(excerpt,'Bônus de R\$ *([0-9.]+,[0-9]{2})','i'))[1] end
 from proof
$$;
revoke all on function public.qa_s28h_price_review_evidence(uuid[]) from public,anon,authenticated;
grant execute on function public.qa_s28h_price_review_evidence(uuid[]) to service_role;

CREATE OR REPLACE FUNCTION public.s28_decide_price_finding(p_finding uuid, p_fingerprint text, p_expected_review uuid, p_decision text, p_starts_on date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE proof record; panel_period jsonb; actor uuid:=auth.uid();f public.agent_findings;r public.agent_runs;p public.products;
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
 SELECT * INTO proof FROM public.qa_s28h_price_review_evidence(array[f.id]);
 IF NOT FOUND OR proof.verified IS NOT TRUE THEN RAISE EXCEPTION 'S28_PRICE_SOURCE_MISSING';END IF;
 source_url:=proof.source_url;
 panel_period:=proof.period;
 IF p_decision='ACCEPT' THEN
   IF proof.valid_now IS NOT TRUE THEN RAISE EXCEPTION 'S28_PRICE_PANEL_EXPIRED';END IF;
   p_starts_on:=coalesce((panel_period->>'startsOn')::date,(f.created_at at time zone 'America/Sao_Paulo')::date);
   IF p_starts_on IS NULL THEN RAISE EXCEPTION 'S28_PRICE_START_DATE_REQUIRED';END IF;
   PERFORM pg_catalog.pg_advisory_xact_lock(9472,p.id::integer);
   SELECT * INTO current_price FROM public.product_public_prices WHERE product_id=p.id AND status='published'
     ORDER BY starts_on DESC,id DESC LIMIT 1 FOR UPDATE;
   IF (f.finding_type='NEW_PRICE' AND current_price.id IS NOT NULL)
     OR (f.finding_type='PRICE_CHANGE' AND current_price.id::text IS DISTINCT FROM f.payload->>'priorPriceId')
   THEN RAISE EXCEPTION 'S28_PRICE_CANONICAL_CHANGED';END IF;
   INSERT INTO public.product_public_prices(product_id,amount,currency_code,starts_on,ends_on,status,source_type,
     source_reference,source_snapshot,price_type,created_by,updated_by)
   VALUES(p.id,amount,'BRL',p_starts_on,(panel_period->>'endsOn')::date,'draft','manual',source_url,
     jsonb_build_object('operatorReviewedFindingId',f.id,'findingFingerprint',f.fingerprint,'mmvId',p.mmv_id,'modelYear',p.model_year,'sourceUrl',source_url,'panel',panel_period),
     'msrp',actor,actor) RETURNING * INTO price;
   SELECT * INTO price FROM public.publish_product_public_price(price.id,actor,price.lock_version,gen_random_uuid());
 END IF;
 INSERT INTO public.agent_reviews(finding_id,decision,note,reviewed_by)
 VALUES(f.id,p_decision,CASE WHEN p_decision='ACCEPT' THEN 'Preço canônico publicado nesta decisão: '||price.id::text ELSE 'Decisão humana pela fila de Revisões.' END,actor)
 RETURNING id INTO reviewed;
 RETURN jsonb_build_object('status',CASE p_decision WHEN 'ACCEPT' THEN 'APPROVED' WHEN 'REJECT' THEN 'REJECTED' ELSE 'POSTPONED' END,
   'reviewId',reviewed,'priceId',price.id,'productId',p.id);
END $function$
;
notify pgrst, 'reload schema';
