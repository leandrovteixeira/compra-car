-- QA only. One durable clock per scope, no work payloads.
set local lock_timeout='5s';
create table public.qa_s28e_windows(
 agent text not null, brand text not null, last_at timestamptz, next_at timestamptz,
 scanned_at timestamptz, primary key(agent,brand)
);
alter table public.qa_s28e_windows enable row level security;
revoke all on public.qa_s28e_windows from public,anon,authenticated,service_role;
grant select on public.qa_s28e_windows to service_role;

create function public.qa_s28e_next(t timestamptz,frequency int,h int)
returns timestamptz language sql stable strict set search_path='' as $$
 with local_time as (select t at time zone 'America/Sao_Paulo' as local_now,24/nullif(frequency,0) step)
 select (date_trunc('hour',local_now)+make_interval(hours=>step-mod(extract(hour from local_now)::int-h+24,step)))
   at time zone 'America/Sao_Paulo' from local_time where frequency between 1 and 4 and h between 0 and 23
$$;

create function public.qa_s28e_schedule(p_expected bigint,p_actor uuid,p_agent text,p_frequency int,p_hour int,p_auto boolean)
returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; cfg jsonb; v bigint;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
 if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
 if p_agent is null or public.qa_s28_controlled_agent(p_agent) is distinct from p_agent
   or p_frequency is null or p_frequency not between 0 and 4 or p_hour is null or p_hour not between 0 and 23 or p_auto is null
 then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
 cfg:=jsonb_build_object('frequency',p_frequency,'hour',p_hour,'autoRun',p_auto);
 if p.profiles#>array['agentSchedules',p_agent]=cfg then return p.version; end if;
 insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
 values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
 p.profiles||jsonb_build_object('agentSchedules',coalesce(p.profiles->'agentSchedules','{}')||jsonb_build_object(p_agent,cfg)),
 p_actor,'Flight Control / agenda / '||p_agent) returning version into v;
 return v;
end $$;

-- Refresh clocks on policy transitions. A paused scope never accumulates missed windows.
create function public.qa_s28e_sync() returns trigger language plpgsql set search_path='' as $$
declare prev public.qa_execution_policy_revisions; b text; a text; cfg jsonb;
begin
 select * into prev from public.qa_execution_policy_revisions where version<new.version order by version desc limit 1;
 update public.qa_s28e_windows set next_at=null,scanned_at=null where new.profiles#>array['agentSchedules',agent] is null and (next_at is not null or scanned_at is not null);
 for b in select jsonb_object_keys(new.profiles->'brandControls') union select brand from public.qa_s28e_windows loop
  for a,cfg in select key,value from jsonb_each(new.profiles->'agentSchedules') loop
   if public.qa_s28_brand_policy_reason(new,b,a,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
    update public.qa_s28e_windows set next_at=null,scanned_at=null where agent=a and brand=b;
   elsif prev.profiles#>array['agentSchedules',a] is distinct from cfg
     or public.qa_s28_brand_policy_reason(prev,b,a,false) is distinct from 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
    insert into public.qa_s28e_windows(agent,brand,next_at) values(a,b,public.qa_s28e_next(now(),(cfg->>'frequency')::int,(cfg->>'hour')::int))
    on conflict(agent,brand) do update set next_at=excluded.next_at,scanned_at=null;
   end if;
  end loop;
 end loop;
 return new;
end $$;
create trigger s28e_sync after insert on public.qa_execution_policy_revisions for each row execute function public.qa_s28e_sync();

create function public.qa_s28e_open(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select coalesce(p.profiles#>>array['agentSchedules',a,'autoRun']='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent=a and w.brand=upper(btrim(j.brand))
    and w.scanned_at is not null and now()<w.last_at+interval '1 hour')
 from (select case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end a) s
$$;

create function public.qa_s28e_tick(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare w record; cfg jsonb; n timestamptz; slot timestamptz;
begin
 for w in select * from public.qa_s28e_windows where next_at<=now() for update loop
  cfg:=p.profiles#>array['agentSchedules',w.agent];
  if cfg is null or public.qa_s28_brand_policy_reason(p,w.brand,w.agent,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  n:=public.qa_s28e_next(now(),(cfg->>'frequency')::int,(cfg->>'hour')::int);
  slot:=n-make_interval(hours=>24/nullif((cfg->>'frequency')::int,0));
  update public.qa_s28e_windows set next_at=n,
    last_at=case when slot>now()-interval '1 hour' then slot else last_at end,
    scanned_at=case when slot>now()-interval '1 hour' then now() else null end
    where agent=w.agent and brand=w.brand;
 end loop;
end $$;
revoke all on function public.qa_s28e_next(timestamptz,int,int) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28e_next(timestamptz,int,int) to service_role;
revoke all on function public.qa_s28e_schedule(bigint,uuid,text,int,int,boolean) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28e_schedule(bigint,uuid,text,int,int,boolean) to service_role;
revoke all on function public.qa_s28e_sync() from public,anon,authenticated,service_role;
revoke all on function public.qa_s28e_open(public.qa_execution_policy_revisions,public.agent_jobs) from public,anon,authenticated,service_role;
grant execute on function public.qa_s28e_open(public.qa_execution_policy_revisions,public.agent_jobs) to service_role;
revoke all on function public.qa_s28e_tick(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.s28_decide_price_finding(p_finding uuid, p_fingerprint text, p_expected_review uuid, p_decision text, p_starts_on date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   p_starts_on:=(f.created_at at time zone 'America/Sao_Paulo')::date;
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
 VALUES(f.id,p_decision,CASE WHEN p_decision='ACCEPT' THEN 'PreÃ§o canÃ´nico publicado nesta decisÃ£o: '||price.id::text ELSE 'DecisÃ£o humana pela fila de RevisÃµes.' END,actor)
 RETURNING id INTO reviewed;
 RETURN jsonb_build_object('status',CASE p_decision WHEN 'ACCEPT' THEN 'APPROVED' WHEN 'REJECT' THEN 'REJECTED' ELSE 'POSTPONED' END,
   'reviewId',reviewed,'priceId',price.id,'productId',p.id);
END $function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_fipe_proposal(p_mmv uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'target',jsonb_build_object('mmvId',m.id,'model',m.model,'version',m.official_version_label,
      'modelYear',null,'productId',null),
    'brand',m.brand,'eligibility',e.eligibility,
    'reviewBlocked',reviews.blocked,
    'evidenceVersion',md5(jsonb_build_array(to_jsonb(m),e.eligibility,reviews.evidence,
      (select jsonb_agg(to_jsonb(y) order by y.id) from public.catalog_mmv_model_years y where y.mmv_id=m.id),
      (select jsonb_agg(to_jsonb(f) order by f.fipe_code) from public.catalog_mmv_fipe_mappings f where f.mmv_id=m.id)
    )::text)
  )
  from public.catalog_mmvs m
  join public.agent_my_launch_eligibility e on e.mmv_id=m.id
  cross join lateral (
    select coalesce(bool_or(
        case when c.id is not null then c.status<>'APPROVED'
          else coalesce(r.decision,'WAITING')<>'ACCEPT' end),false) as blocked,
      jsonb_agg(jsonb_build_array(f.id,f.fingerprint,c.id,c.revision,c.status,r.id,r.decision)
        order by f.id,c.id) as evidence
    from public.agent_findings f
    join public.agent_runs source_run on source_run.id=f.run_id
    left join lateral (
      select ar.id,ar.decision from public.agent_reviews ar
      where ar.finding_id=f.id order by ar.created_at desc,ar.id desc limit 1
    ) r on true
    left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text
    where f.requires_review and not (r.id is null and f.finding_type='FIPE_MAPPING_CANDIDATE' and c.id is null and exists(
        select from public.agent_fipe_mapping_candidates accepted
        join public.catalog_mmv_fipe_mappings confirmed on confirmed.mmv_id=accepted.mmv_id
          and confirmed.fipe_code=accepted.fipe_code and confirmed.status='CONFIRMED'
        where accepted.id::text=f.subject->>'candidateId' and accepted.mmv_id=m.id and accepted.decision='ACCEPT')) and source_run.agent_type not in ('PRODUCT_YEAR','MODEL_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and (
      f.subject->>'mmvId'=m.id::text or f.subject_key=m.id::text
    )
  ) reviews
  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';
$function$;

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
      where uf.requires_review and (rv.decision is not null or not (uf.finding_type='FIPE_MAPPING_CANDIDATE' and c.id is null and exists(
        select from public.agent_fipe_mapping_candidates accepted
        join public.catalog_mmv_fipe_mappings confirmed on confirmed.mmv_id=accepted.mmv_id
          and confirmed.fipe_code=accepted.fipe_code and confirmed.status='CONFIRMED'
        where accepted.id::text=uf.subject->>'candidateId' and accepted.mmv_id=mmv and accepted.decision='ACCEPT'))) and ur.agent_type not in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
        and (uf.subject->>'mmvId'=mmv::text or uf.subject_key=mmv::text)
        and (uf.finding_type<>'FIPE_MODEL_YEAR_CANDIDATE' or uf.subject->>'modelYear'=my::text)
        -- A rejected obsolete FIPE alternative is resolved, not a rejection of canonical identity.
        and not (uf.finding_type='FIPE_MAPPING_CANDIDATE' and c.status='REJECTED'
          and c.scope_key='s28d:fipe-reconciled:'||uf.id::text
          and exists(select from public.agent_fipe_mapping_candidates mc
            where mc.id::text=uf.subject->>'candidateId' and mc.mmv_id=mmv and mc.decision='REJECT'
            and exists(select from public.catalog_mmv_fipe_mappings cm
              where cm.mmv_id=mmv and cm.status='CONFIRMED' and cm.fipe_code<>mc.fipe_code)))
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
    where f.requires_review and ar.agent_type=p_agent
    and NOT (p_agent='SPEC_INTELLIGENCE' and f.finding_type='UNMATCHED_SPEC')
    and (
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

CREATE OR REPLACE FUNCTION public.qa_s28b_replan_fingerprint(j agent_jobs)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select md5(jsonb_build_array(
    public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid),
    (select jsonb_agg(jsonb_build_array(y.id,y.decision) order by y.id) from public.agent_fipe_model_year_candidates y where y.mmv_id::text=j.input->>'mmvId'),
    p.mode,p.paused,p.profiles->'agentControls',p.profiles#>array['brandControls',upper(btrim(j.brand))],
    p.profiles->'brandPlanner',
    (select jsonb_agg(jsonb_build_array(f.id,f.fingerprint,rv.id,rv.decision) order by f.id)
      from public.agent_findings f left join lateral (
        select id,decision from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1
      ) rv on true where f.run_id=j.run_id),
    (select jsonb_agg(jsonb_build_array(pr.id,pr.model_year,
      public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',m.brand,jsonb_build_object('mmvId',m.id,'model',m.model,
        'version',m.official_version_label,'productId',pr.id::text,'modelYear',pr.model_year),null),
      public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',m.brand,jsonb_build_object('mmvId',m.id,'model',m.model,
        'version',m.official_version_label,'productId',pr.id::text,'modelYear',pr.model_year),null)) order by pr.id)
      from public.products pr join public.catalog_mmvs m on m.id=pr.mmv_id
      where m.id::text=j.input->>'mmvId' and pr.is_active)
  )::text)
  from public.qa_execution_policy_revisions p order by version desc limit 1;
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_reassess_completed_job(p_job uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs; m public.catalog_mmvs; p public.qa_execution_policy_revisions;
  next_stages jsonb:='[]'; pr record; receipt jsonb; stage text; decision text; actor uuid;
  proposal jsonb; dispatch jsonb; year_scope int; review_receipt jsonb; auto_f public.agent_findings;
begin
  select * into strict j from public.agent_jobs where id=p_job for update;
  if j.status<>'COMPLETED' or j.job_type not in ('PRODUCT_YEAR','FIPE_DISCOVERY','PRICE_INTELLIGENCE')
    or j.run_id is null then raise exception 'AGENT_COMPLETED_JOB_REQUIRED'; end if;
  select * into strict m from public.catalog_mmvs where id=(j.input->>'mmvId')::uuid;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;

  if j.job_type='PRODUCT_YEAR' and j.brand='Ford' and j.input->>'provider'='reused-evidence'
    and not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
    and public.qa_s28_brand_policy_reason(p,'Ford','PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
    and public.qa_s28_agent_enabled(p.profiles,'PRODUCT_YEAR') and not (j.input ? 'automaticCanonicalReceipt') then
    for auto_f in select * from public.agent_findings where run_id=j.run_id and finding_type='NEW_PRODUCT_YEAR'
      and requires_review and not exists(select from public.agent_reviews where finding_id=agent_findings.id) loop
      perform public.apply_catalog_mmv_model_year(auto_f.id,j.created_by,auto_f.proposal,auto_f.fingerprint);
    end loop;
  end if;
  if j.job_type='PRODUCT_YEAR' then
    select (f.subject->>'modelYear')::int,ar.decision,
      case when j.input#>>'{automaticCanonicalReceipt,method}'='OFFICIAL_LITERAL_MY_V1' then j.created_by else ar.reviewed_by end,
      jsonb_build_object('id',ar.id,'findingId',f.id,'decision',ar.decision)
      into year_scope,decision,actor,review_receipt
    from public.agent_findings f left join lateral (
      select ar0.id,ar0.decision,ar0.reviewed_by from public.agent_reviews ar0 where ar0.finding_id=f.id
      order by ar0.created_at desc,ar0.id desc limit 1
    ) ar on true where f.run_id=j.run_id and f.subject->>'mmvId'=m.id::text
    order by f.created_at desc,f.id desc limit 1;
  end if;
  if j.job_type='PRICE_INTELLIGENCE' then
    year_scope:=(j.input#>>'{frozenPrice,modelYear}')::int; actor:=j.created_by;
  end if;
  if decision in ('REJECT','DEFER') then
    next_stages:=jsonb_build_array(jsonb_build_object('mmvId',m.id,'modelYear',year_scope,
      'reason',case decision when 'REJECT' then 'UPSTREAM_REVIEW_REJECTED' else 'UPSTREAM_REVIEW_POSTPONED' end,
      'materialized',false));
  else
    for pr in select id,model_year from public.products where mmv_id=m.id and is_active
      and (j.job_type='FIPE_DISCOVERY' or model_year=year_scope) order by id loop
      foreach stage in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
        receipt:=public.qa_s28b_stage_proposal(stage,m.brand,jsonb_build_object(
          'mmvId',m.id,'model',m.model,'version',m.official_version_label,
          'productId',pr.id::text,'modelYear',pr.model_year),null);
        dispatch:=jsonb_build_object('outcome',case
          when not public.qa_s28_agent_enabled(p.profiles,stage) then 'AGENT_DISABLED'
          when p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') then 'OPERATIONAL_MODE_PAUSED'
          else 'ADMISSION_REQUIRED' end);
        if receipt->>'eligibility'='true' and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
          and public.qa_s28_agent_enabled(p.profiles,stage)
          and actor is not null and public.qa_s28_brand_policy_reason(p,m.brand,stage,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
          proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','brand',upper(m.brand),
            'state','READY','priority',p.profiles#>>array['brandPlanner','priorityByStage',stage],
            'reason','CANONICAL_MY_REVIEW_APPLIED','target',receipt->'target',
            'evidenceVersion',receipt->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,
            'idempotencyKey',encode(sha256(convert_to(jsonb_build_array(stage,receipt->'target',
              receipt->>'evidenceVersion')::text,'UTF8')),'hex')));
          dispatch:=public.qa_s28b_materialize_work(p.version,proposal,actor,false);
        end if;
        next_stages:=next_stages||jsonb_build_array(coalesce(receipt,'{}'::jsonb)||
          jsonb_build_object('agent',stage,'dispatch',dispatch));
      end loop;
    end loop;
    if next_stages='[]'::jsonb then next_stages:=jsonb_build_array(jsonb_build_object(
      'reason','CANONICAL_MY_REVIEW_REQUIRED','mmvId',m.id,'materialized',false)); end if;
  end if;
  if j.input#>'{s28Planner,downstream}' is distinct from next_stages then
    update public.agent_jobs set input=jsonb_set(input,'{s28Planner,downstream}',next_stages) where id=j.id;
  end if;
  if review_receipt->>'id' is not null and j.input#>'{s28Planner,reviewReceipt}' is distinct from review_receipt then
    update public.agent_jobs set input=jsonb_set(input,'{s28Planner,reviewReceipt}',review_receipt) where id=j.id;
  end if;
  return next_stages;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_guard_agent_job()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;
begin
  if new.status not in ('QUEUED','RUNNING') then return new; end if;
  if tg_op='UPDATE' then
    if new.status=old.status and new.job_type=old.job_type then return new; end if;
  end if;
  perform 1 from public.qa_budget_policy where singleton for update nowait;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  -- The permit FK is populated immediately after this first insertion by the claim loop.
  if tg_op='INSERT' and new.status='QUEUED'
    and public.qa_s28_price_batch_job_allowed(p,new,false)
    and not exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')
      or input->>'expectedRequestHash'=new.input->>'expectedRequestHash')
  then return new; end if;
  if new.status='RUNNING' and not (public.qa_s28e_open(p,new) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)) then raise exception 'SCHEDULE_WAIT';end if;
  if not public.qa_s28_job_start_allowed(p,new) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_flight_job_blocks(p_jobs uuid[])
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_object_agg(j.id::text,case
    when public.qa_s28_job_start_allowed(latest.p,j) then case when (public.qa_s28e_open(latest.p,j) or public.qa_s28_fipe_batch_open(latest.p) or coalesce((latest.p).profiles#>>'{priceBatch,status}'='OPEN',false)) then null else 'SCHEDULE_WAIT' end
    when (latest.p).paused then 'GLOBAL_PAUSED'
    when (latest.p).mode='DISABLED' then 'GLOBAL_DISABLED'
    when (latest.p).mode='SHADOW' then 'SHADOW_PLAN_ONLY'
    when not public.qa_s28_agent_enabled((latest.p).profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end) then 'AGENT_DISABLED'
    when (latest.p).profiles#>>array['brandControls',upper(btrim(j.brand)),'enabled'] is distinct from 'true' then 'BRAND_DISABLED'
    when (latest.p).profiles#>>array['brandControls',upper(btrim(j.brand)),'agents',case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end] is distinct from 'true' then 'BRAND_AGENT_DISABLED'
    when not exists(select from public.qa_budget_policy where singleton and enabled)
      and j.job_type not in ('FIPE_DISCOVERY','SOURCE_MONITOR') and not (((j.job_type='BRAND_CONNECTOR' and j.input->>'brandIdentitySourceRunId' in
          (select ar.id::text from public.agent_runs ar where ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market))
        or (j.job_type='MMV_DISCOVERY' and exists(select from public.agent_runs ar
          where ar.id::text=j.input->>'classifiedBrandRunId' and ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market
            and ar.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
            and ar.input->>'classificationFingerprint'=j.input#>>'{s28Planner,evidenceVersion}')))
        and j.brand='Ford' and j.market='BR' and j.input->>'provider'='classified-sources') and not (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand)))) and j.input->>'provider' is distinct from 'reused-evidence'
      and j.input->>'provider' is distinct from 'source-first' then 'AI_GATE_OFF'
    else 'DEPENDENCY_OR_ADMISSION_REQUIRED' end),'{}'::jsonb)
  from public.agent_jobs j cross join lateral (select p from public.qa_execution_policy_revisions p order by version desc limit 1) latest
  where j.id=any(p_jobs) and j.status='QUEUED';
$function$;

-- Use verified observations only. No inference fallback, no batch permit.
create function public.qa_s28e_ford_price(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare t jsonb; scope jsonb; wire text; k text; item record;
begin
 if public.qa_s28_brand_policy_reason(p,'Ford','PRICE_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 or exists(select from public.agent_jobs where status='RUNNING') then return; end if;
 for item in
  with latest as (
    select r.id,s from public.agent_runs r cross join lateral jsonb_array_elements(r.input->'classifiedSources') s
    join public.agent_source_snapshots snap on snap.id::text=s->>'snapshotId' and snap.source_url=s->>'url'
      and snap.content_sha256=s->>'sha256' and snap.http_status=200 and snap.brand='Ford'
    where r.agent_type='BRAND_CONNECTOR' and r.brand='Ford' and r.market='BR' and r.status='COMPLETED'
      and r.provider='classified-sources' and s->>'url'='https://www.ford.com.br/compre-o-seu/monte-o-seu-novo/?nameplate=Ranger_FBR'
    order by r.completed_at desc limit 1)
  select m.id,m.model,m.official_version_label as version,pr.id as product,pr.model_year,v,s->>'url' as url,latest.id as source_run
  from latest cross join lateral jsonb_array_elements(s->'variants') v
  join public.catalog_mmvs m on m.market='BR' and m.status='ACTIVE' and m.brand='Ford'
    and m.model=v->>'model' and m.official_version_label=v->>'version'
  join public.products pr on pr.mmv_id=m.id and pr.model_year::text=v->>'modelYear'
    and pr.is_active and pr.brand=m.brand and pr.model=m.model and pr.version=m.official_version_label
  where v->>'msrpAmount' ~ '^[1-9][0-9]{4,6}[.]00$' and v->>'contentHash' ~ '^[0-9a-f]{64}$'
    and not exists(select from public.agent_jobs j where j.job_type='PRICE_INTELLIGENCE'
      and j.input#>>'{frozenPrice,productId}'=pr.id::text and (j.status in ('QUEUED','RUNNING')
        or j.input#>>'{s28Planner,sourceHash}'=v->>'contentHash' or exists(
          select from public.agent_spend_reservations sr where sr.job_id=j.id and sr.status='UNKNOWN')))
  order by pr.id
 loop
  t:=jsonb_build_object('productId',item.product::text,'mmvId',item.id,'model',item.model,'version',item.version,'modelYear',item.model_year);
  scope:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','FORD',t,null);
  if scope->>'eligibility' is distinct from 'true' then continue;end if;
  wire:=jsonb_build_object('kind','PRICE_SOURCE_FIRST','market','BR','brand','Ford','maximumUsd',0,'maximumProviderCalls',0,
    'target',t,'observation',jsonb_build_object('currencyCode','BRL','msrpAmount',item.v->>'msrpAmount',
    'sourceUrl',item.url,'contentHash',item.v->>'contentHash'))::text;
  k:=md5(jsonb_build_array('PRICE_INTELLIGENCE',t,item.v->>'contentHash')::text);
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
    values('PRICE_INTELLIGENCE','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','source-first',
      'mmvId',item.id,'expectedRequestHash',encode(sha256(convert_to(wire,'UTF8')),'hex'),'persistFindings',true,
      'frozenPrice',t||jsonb_build_object('wire',wire,'policyRevision',p.version,'evidenceVersion',scope->>'evidenceVersion'),
      's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',k,'priority','P2','target',t,
        'sourceRunId',item.source_run,'sourceHash',item.v->>'contentHash','policyRevision',p.version,
        'evidenceVersion',scope->>'evidenceVersion','reason','PRICE_SOURCE_FIRST_ZERO_PROVIDER','attempts',1)));
 end loop;
end $$;
revoke all on function public.qa_s28e_ford_price(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare job_id uuid; p public.qa_execution_policy_revisions; review_job record;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb; connector record; monitor public.agent_jobs; handoff record;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') then
    perform public.qa_s28e_tick(p);
  end if;
  if (p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS')) and not public.qa_s28_fipe_batch_open(p)
    and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  -- A running job owns the single slot. Its completion wakes the next pass.
  if exists(select from public.agent_jobs where status='RUNNING') then return;end if;
  -- Consume incremental checkpoints in the existing Worker poll. No new queue.
  for review_job in
    select j.id,public.qa_s28b_replan_fingerprint(j) as checkpoint
    from public.agent_jobs j
    where j.job_type in ('PRODUCT_YEAR','FIPE_DISCOVERY') and j.status='COMPLETED'
      and j.run_id is not null and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input->>'mmvId' is not null
      and p.profiles#>>array['brandControls',upper(btrim(j.brand)),'enabled']='true'
      and j.input#>>'{s28Planner,replanCheckpoint}' is distinct from public.qa_s28b_replan_fingerprint(j)
    order by j.updated_at,j.id limit 10 for update of j skip locked
  loop
    begin
      perform public.qa_s28b_reassess_completed_job(review_job.id);
      update public.agent_jobs set input=jsonb_set(
        case when input#>'{s28Planner,reviewReplanError}' is not null then
          jsonb_set(input,'{s28Planner,replanHistory}',coalesce(input#>'{s28Planner,replanHistory}','[]'::jsonb)||
            jsonb_build_array((input#>'{s28Planner,reviewReplanError}')||jsonb_build_object('resolvedAt',now())))
            #- '{s28Planner,reviewReplanError}'
          else input end,
        '{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),updated_at=now()
        where id=review_job.id;
    exception when lock_not_available or deadlock_detected then continue;
    when others then
      update public.agent_jobs set input=jsonb_set(jsonb_set(input,'{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),
        '{s28Planner,reviewReplanError}',jsonb_build_object('code',SQLSTATE,'stage','EVENT_REPLAN','checkpoint',review_job.checkpoint,'at',now())),
        updated_at=now() where id=review_job.id;
    end;
  end loop;
  -- Changes to the connector or the scheduled Brand refresh authorize an official read.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs where status='RUNNING') then
    if public.qa_s28_brand_policy_reason(p,'Ford','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and not exists(select from public.agent_jobs j where j.input->>'fordConfigurator'='true'
        and (j.status in ('QUEUED','RUNNING') or j.created_at>=coalesce((select w.last_at from public.qa_s28e_windows w
          where w.agent='BRAND_CONNECTOR' and w.brand='FORD' and w.scanned_at is not null),'-infinity'::timestamptz))) then
      select ar.id into handoff from public.agent_runs ar
        where ar.agent_type='BRAND_CONNECTOR' and ar.brand='Ford' and ar.market='BR' and ar.status='COMPLETED'
          and ar.input->>'classificationRevision' is null and exists(select from public.agent_findings f where f.run_id=ar.id
            and f.finding_type in ('NEW_BRAND_CONNECTOR','CONNECTOR_DRIFT','CONNECTOR_HEALTHY'))
        order by ar.completed_at desc limit 1;
      if found then
        insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
        values('BRAND_CONNECTOR','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
          'brandIdentitySourceRunId',handoff.id,'fordConfigurator',true,'s28Planner',jsonb_build_object(
          'origin','S28B_BRAND_PLANNER','priority','P1','policyRevision',p.version,
          'reason','FORD_CONFIGURATOR','maximumProviderCalls',0,'maximumUsd',0)));
      end if;
    end if;
    perform public.qa_s28e_ford_price(p);
  end if;
  -- Official classified evidence uses the same queue, switches and Worker poll.
  -- No connector activation or per-URL human approval is required within an already approved official origin.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs a where a.status='RUNNING' or
      (a.status='QUEUED' and public.qa_s28_job_start_allowed(p,a) and (public.qa_s28e_open(p,a) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    select r.id,r.input->>'classificationFingerprint' as evidence,'MMV_DISCOVERY'::text as kind
      into handoff from public.agent_runs r
      where r.agent_type='BRAND_CONNECTOR' and r.status='COMPLETED' and r.brand='Ford' and r.market='BR'
        and r.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
        and public.qa_s28_brand_policy_reason(p,r.brand,'MMV_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY')
        and not exists(select from public.agent_jobs prior where prior.job_type='MMV_DISCOVERY'
          and prior.input->>'provider'='classified-sources'
          and prior.input#>>'{s28Planner,evidenceVersion}'=r.input->>'classificationFingerprint')
      order by r.completed_at desc,r.id limit 1;
    if found then
      insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
      values('MMV_DISCOVERY','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
        'classifiedBrandRunId',handoff.id,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
          'reason','OFFICIAL_CLASSIFIED_BRAND_HANDOFF','evidenceVersion',handoff.evidence,
          'policyRevision',p.version,'priority','P1','maximumProviderCalls',0,'maximumUsd',0)));
    elsif public.qa_s28_brand_policy_reason(p,'Ford','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR') then
      select r.id into handoff from public.agent_runs r
      where r.agent_type='BRAND_CONNECTOR' and r.status='COMPLETED' and r.brand='Ford' and r.market='BR'
        and case when r.summary->>'productPagesVerified' ~ '^[0-9]{1,6}$' then (r.summary->>'productPagesVerified')::integer>0 else false end
        and r.input->>'classificationRevision' is null
        and not exists(select from public.agent_jobs prior where prior.job_type='BRAND_CONNECTOR'
          and prior.input->>'brandIdentitySourceRunId'=r.id::text and prior.input->>'provider'='classified-sources')
      order by r.completed_at desc,r.id limit 1;
      if found then
        insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
        values('BRAND_CONNECTOR','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
          'brandIdentitySourceRunId',handoff.id,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
            'reason','CLASSIFY_EXISTING_OFFICIAL_SOURCES','policyRevision',p.version,'priority','P1',
            'maximumProviderCalls',0,'maximumUsd',0)));
      end if;
    end if;
  end if;
  -- Reuse the existing materializer for bounded FIPE -> deterministic MY work.
  -- Human waits are not jobs in RUNNING and never pause independent MMVs.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    for m in
      select cm.* from public.catalog_mmvs cm
      cross join lateral (select public.qa_s28b_fipe_proposal(cm.id) as receipt) fp
      cross join lateral (select public.qa_s28b_stage_proposal('PRODUCT_YEAR',cm.brand,fp.receipt->'target',null) as receipt) yp
      where cm.market='BR' and cm.status='ACTIVE'
        and (public.qa_s28_brand_policy_reason(p,cm.brand,'FIPE_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
          or public.qa_s28_brand_policy_reason(p,cm.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
        and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=cm.id)
        and ((fp.receipt->>'eligibility'='ELIGIBLE' and fp.receipt->>'reviewBlocked'='false' and not exists(select from public.agent_jobs recent where recent.job_type='FIPE_DISCOVERY' and recent.status='COMPLETED' and recent.input->>'mmvId'=cm.id::text and recent.completed_at>now()-interval '30 days') and not exists(select from public.agent_jobs prior
          where prior.job_type='FIPE_DISCOVERY' and prior.input->>'mmvId'=cm.id::text
            and prior.input#>>'{s28Planner,evidenceVersion}'=fp.receipt->>'evidenceVersion'))
          or (yp.receipt->>'eligibility'='true' and not exists(select from public.agent_jobs prior
            where prior.job_type='PRODUCT_YEAR' and prior.input->>'mmvId'=cm.id::text
              and prior.input#>>'{s28Planner,evidenceVersion}'=yp.receipt->>'evidenceVersion')))
      order by cm.updated_at,cm.id limit 10
    loop
      foreach plan_stage in array array['FIPE_DISCOVERY','PRODUCT_YEAR'] loop
        if public.qa_s28_brand_policy_reason(p,m.brand,plan_stage,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
          then continue; end if;
        scope:=public.qa_s28b_fipe_proposal(m.id);
        if plan_stage='PRODUCT_YEAR' then scope:=public.qa_s28b_stage_proposal(plan_stage,m.brand,scope->'target',null); end if;
        if scope is null or (plan_stage='FIPE_DISCOVERY' and scope->>'eligibility'<>'ELIGIBLE')
          or (plan_stage='PRODUCT_YEAR' and scope->>'eligibility'<>'true')
          or exists(select from public.agent_jobs prior where prior.job_type=plan_stage
            and prior.input->>'mmvId'=m.id::text and (prior.status in ('RUNNING','QUEUED')
              or prior.input#>>'{s28Planner,evidenceVersion}'=scope->>'evidenceVersion'))
          then continue; end if;
        proposal:=jsonb_build_array(jsonb_build_object('agent',plan_stage,'market','BR','brand',upper(btrim(m.brand)),
          'target',scope->'target','state','READY','reason','INCREMENTAL_CANONICAL_EVIDENCE',
          'priority',coalesce(p.profiles#>>array['brandPlanner','priorityByStage',plan_stage],'P2'),
          'evidenceVersion',scope->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,
          'idempotencyKey',encode(sha256(convert_to(jsonb_build_array(plan_stage,scope->'target',scope->>'evidenceVersion')::text,'UTF8')),'hex')));
        begin
          dispatch:=public.qa_s28b_materialize_work(p.version,proposal,p.actor_id,false);
        exception when lock_not_available then
          exit;
        end;
        if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then exit; end if;
      end loop;
      if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then exit; end if;
    end loop;
  end if;

  -- Incremental deterministic Brand work uses the existing SOURCE_MONITOR transport.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    select t.brand,c.id,c.fingerprint into connector
      from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
      where c.status='ACTIVE' and t.market='BR'
        and exists(select from public.qa_s28e_windows w where w.agent='BRAND_CONNECTOR'
          and w.brand=upper(btrim(t.brand)) and now()<w.last_at+interval '1 hour' and w.scanned_at is not null
          and not exists(select from public.agent_jobs done where done.job_type='SOURCE_MONITOR'
            and upper(done.brand)=w.brand and done.created_at>=w.last_at))
        and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR'
          and upper(btrim(j.brand))=upper(btrim(t.brand))
          and (j.status in ('RUNNING','QUEUED') or (j.created_at>now()-interval '6 hours'
            and j.input#>>'{s28Planner,evidenceVersion}'=c.fingerprint)))
      order by t.brand,c.id limit 1;
    if found then
      monitor:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
      update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
        'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER',
        'evidenceVersion',connector.fingerprint,'policyRevision',p.version,'attempts',1,'priority','P2',
        'connectorId',connector.id)) where id=monitor.id;
    end if;
  end if;

  if not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' and not exists(select from public.agent_jobs where status='QUEUED')
  then return; end if;
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.profiles#>>'{priceBatch,status}'='OPEN' then
    perform public.qa_s28_advance_price_batch(p);
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  end if;
  if public.qa_s28_fipe_batch_open(p) then
    if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status='RUNNING')
    then return; end if;
    perform public.qa_s28_advance_fipe_batch(p);
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if not public.qa_s28_fipe_batch_ready(p) then return; end if;
  end if;
  select j.id into job_id from public.agent_jobs j
  where j.status='QUEUED' and public.qa_s28_job_start_allowed(p,j) and (public.qa_s28e_open(p,j) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false))
  order by case j.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 when 'P2' then 2 else 3 end,j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $function$;
