-- QA only. Existing canonical transactions, source pipeline and dispatcher; no new financial control.

CREATE OR REPLACE FUNCTION public.apply_catalog_mmv_model_year(p_finding_id uuid, p_actor uuid, p_proposal jsonb, p_expected_fingerprint text)
 RETURNS SETOF catalog_mmv_model_years
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  f public.agent_findings;
  r public.agent_runs;
  decision text;
  mmv public.catalog_mmvs;
  applied public.catalog_mmv_model_years;
  v_mmv_id uuid;
  v_production_year smallint;
  v_model_year smallint;
  v_status text;
  v_confidence numeric;
  auto_mode boolean:=false; auto_job public.agent_jobs; auto_policy public.qa_execution_policy_revisions; auto_proof jsonb; auto_receipt jsonb;
begin
  if p_actor is null then raise exception 'PRODUCT_YEAR_APPLY_NOT_ALLOWED'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_finding_id::text, 21));

  select * into f from public.agent_findings where id = p_finding_id;
  if not found then raise exception 'PRODUCT_YEAR_FINDING_REQUIRED'; end if;
  select * into r from public.agent_runs where id = f.run_id;
  if not found then raise exception 'PRODUCT_YEAR_RUN_REQUIRED'; end if;
  select ar.decision into decision
  from public.agent_reviews ar
  where ar.finding_id = f.id
  order by ar.created_at desc, ar.id desc
  limit 1;

-- Added inside the existing canonical MY transaction; no review vote is inserted.
  auto_mode := false;
  if decision is null and r.brand='Ford' and r.market='BR' and r.provider='reused-evidence'
    and not exists(select from public.agent_reviews where finding_id=f.id) then
    select * into auto_job from public.agent_jobs where run_id=r.id and status='COMPLETED'
      and job_type='PRODUCT_YEAR' and input->>'provider'='reused-evidence'
      and input->>'mmvId'=f.proposal->>'mmvId' order by completed_at desc limit 1 for update;
    select * into auto_policy from public.qa_execution_policy_revisions order by version desc limit 1;
    if current_setting('role',true) is distinct from 'service_role' or auto_job.id is null
      or p_actor is distinct from auto_job.created_by
      or not exists(select from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master'))
      or auto_policy.paused or auto_policy.mode not in ('SUPERVISED','AUTONOMOUS')
      or public.qa_s28_brand_policy_reason(auto_policy,'Ford','PRODUCT_YEAR',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      or not public.qa_s28_agent_enabled(auto_policy.profiles,'PRODUCT_YEAR')
      or exists(select from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM'
        and c.source_ref=f.id::text and c.status in ('REJECTED','POSTPONED'))
      or f.fingerprint is distinct from p_expected_fingerprint or f.proposal is distinct from p_proposal
      or f.finding_type<>'NEW_PRODUCT_YEAR' or r.agent_type<>'PRODUCT_YEAR' or r.status<>'COMPLETED'
      or f.proposal->>'action'<>'STAGE_PRODUCT_YEAR' or f.proposal->>'productionYear' is not null
    then raise exception 'PRODUCT_YEAR_AUTOMATIC_SCOPE_DENIED';end if;
    if auto_job.input#>>'{automaticCanonicalReceipt,method}'='OFFICIAL_LITERAL_MY_V1' then
      return query select y.* from public.catalog_mmv_model_years y
        where y.id::text=auto_job.input#>>'{automaticCanonicalReceipt,modelYearId}'
          and y.mmv_id::text=f.proposal->>'mmvId' and y.model_year::text=f.proposal->>'modelYear';
      if not found then raise exception 'PRODUCT_YEAR_AUTOMATIC_RECEIPT_INVALID';end if;
      return;
    end if;
    -- Require an unchanged scoped input, not merely a confidence or an URL year.
    if auto_job.input#>>'{s28Planner,evidenceVersion}' is distinct from
      (public.qa_s28b_stage_proposal('PRODUCT_YEAR','Ford',public.qa_s28b_fipe_proposal((f.proposal->>'mmvId')::uuid)->'target',null)->>'evidenceVersion')
    then raise exception 'PRODUCT_YEAR_AUTOMATIC_EVIDENCE_CHANGED';end if;
    select jsonb_build_object('sourceBrandRunId',br.id,'mmvRunId',mr.id,'snapshotId',snap.id,
      'url',s->>'url','sha256',s->>'sha256','excerpt',v->>'evidence','model',v->>'model',
      'version',v->>'version','modelYear',(v->>'modelYear')::int) into auto_proof
    from public.catalog_mmvs cm join public.agent_runs mr on mr.agent_type='MMV_DISCOVERY'
      and mr.status='COMPLETED' and mr.brand='Ford' and mr.market='BR'
      and mr.provider='classified-sources' and mr.summary->>'canonicalApplied'='true'
    join public.agent_runs br on br.id::text=mr.input->>'sourceBrandRunId'
      and br.agent_type='BRAND_CONNECTOR' and br.status='COMPLETED'
      and br.brand='Ford' and br.market='BR' and br.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
    cross join lateral jsonb_array_elements(br.input->'classifiedSources') s
    cross join lateral jsonb_array_elements(s->'variants') v
    join public.agent_source_snapshots snap on snap.id::text=s->>'snapshotId'
    where cm.id::text=f.proposal->>'mmvId' and cm.status='ACTIVE' and cm.market='BR' and cm.brand='Ford'
      and cm.model=f.subject->>'model' and cm.official_version_label=f.subject->>'officialVersionLabel'
      and v->>'model'=cm.model and v->>'version'=cm.official_version_label
      and v->>'modelYear'=f.proposal->>'modelYear' and v->>'modelYear'=f.subject->>'modelYear'
      and v->'yearObservations'=jsonb_build_array((v->>'modelYear')::int)
      and s->>'sourceType'='MODEL_PAGE' and s->>'status' in ('VERIFIED','AMBIGUOUS')
      and snap.http_status=200 and snap.source_type='MODEL_PAGE' and snap.brand='Ford' and snap.market='BR'
      and snap.content_sha256=s->>'sha256' and snap.source_url=s->>'url'
      and s->>'url' like 'https://www.ford.com.br/%'
      and exists(select from jsonb_array_elements(mr.input->'classifiedCandidates') cc
        where cc#>>'{candidate,resolvedMmvId}'=cm.id::text
          and cc#>>'{candidate,modelYear}'=v->>'modelYear'
          and cc#>>'{candidate,model}'=cm.model and cc#>>'{candidate,officialVersionLabel}'=cm.official_version_label)
      and exists(select from public.agent_evidence e where e.finding_id=f.id and e.source_url=s->>'url'
        and e.source_type='MODEL_PAGE' and e.excerpt=v->>'evidence')
    order by mr.completed_at desc limit 1;
    if auto_proof is null then raise exception 'PRODUCT_YEAR_AUTOMATIC_LITERAL_PROOF_REQUIRED';end if;
    auto_mode:=true;
  end if;

  if r.status <> 'COMPLETED'
    or r.agent_type <> 'PRODUCT_YEAR'
    or f.finding_type <> 'NEW_PRODUCT_YEAR'
    or (decision is distinct from 'ACCEPT' and not auto_mode)
    or f.fingerprint is distinct from p_expected_fingerprint
    or f.proposal is distinct from p_proposal
    or f.proposal->>'action' is distinct from 'STAGE_PRODUCT_YEAR'
  then raise exception 'PRODUCT_YEAR_APPLY_NOT_ALLOWED'; end if;

  if exists (
    select 1
    from public.agent_findings newer
    join public.agent_runs newer_run on newer_run.id = newer.run_id
    where newer.id <> f.id
      and newer.subject_key is not distinct from f.subject_key
      and newer.created_at > f.created_at
      and newer_run.agent_type = 'PRODUCT_YEAR'
      and newer_run.status = 'COMPLETED'
  ) then raise exception 'PRODUCT_YEAR_STALE_PROPOSAL'; end if;

  v_mmv_id := (f.proposal->>'mmvId')::uuid;
  v_production_year := case
    when f.proposal ? 'productionYear' and f.proposal->'productionYear' <> 'null'::jsonb
      then (f.proposal->>'productionYear')::smallint
    else null
  end;
  v_model_year := (f.proposal->>'modelYear')::smallint;
  v_status := coalesce(nullif(btrim(f.proposal->>'status'), ''), 'ACTIVE');
  v_confidence := f.confidence;

  if v_model_year not between 2001 and 2100
    or (v_production_year is not null and v_production_year not between 2001 and 2100)
    or (v_production_year is not null and v_production_year <> v_model_year and v_production_year <> v_model_year - 1)
    or v_status not in ('ACTIVE','LIKELY_ACTIVE','DISCONTINUED','UNKNOWN')
  then raise exception 'PRODUCT_YEAR_INVALID_PROPOSAL'; end if;

  select * into mmv
  from public.catalog_mmvs
  where id = v_mmv_id and market = r.market and status = 'ACTIVE';
  if not found then raise exception 'PRODUCT_YEAR_MMV_REQUIRED'; end if;

  if v_production_year is not null then
    update public.catalog_mmv_model_years existing_year
    set production_year = v_production_year,
        confidence = greatest(existing_year.confidence, v_confidence),
        last_confirmed_finding_id = f.id,
        updated_at = now()
    where existing_year.mmv_id = mmv.id
      and existing_year.model_year = v_model_year
      and existing_year.production_year is null
      and not exists (
        select 1
        from public.catalog_mmv_model_years exact_year
        where exact_year.mmv_id = mmv.id
          and exact_year.model_year = v_model_year
          and exact_year.production_year = v_production_year
      )
    returning * into applied;
  end if;

  if applied.id is null then
    insert into public.catalog_mmv_model_years (
      mmv_id, production_year, model_year, status, confidence,
      source_finding_id, last_confirmed_finding_id, created_by
    )
    values (
      mmv.id, v_production_year, v_model_year, v_status, v_confidence,
      f.id, f.id, p_actor
    )
    on conflict (mmv_id, production_year, model_year) do update
      set status = excluded.status,
          confidence = greatest(public.catalog_mmv_model_years.confidence, excluded.confidence),
          last_confirmed_finding_id = excluded.last_confirmed_finding_id,
          updated_at = now()
    returning * into applied;
  end if;

  if v_production_year is not null then
    update public.products p
    set mmv_id = mmv.id,
        production_year = v_production_year,
        updated_at = now()
    where p.brand = mmv.brand
      and p.model = mmv.model
      and p.version = coalesce(mmv.official_version_label, '')
      and p.model_year = v_model_year
      and (
        (p.mmv_id is null and p.production_year = v_production_year)
        or (p.mmv_id = mmv.id and p.production_year is null)
      );
  else
    update public.products p
    set mmv_id = mmv.id,
        updated_at = now()
    where p.mmv_id is null
      and p.brand = mmv.brand
      and p.model = mmv.model
      and p.version = coalesce(mmv.official_version_label, '')
      and p.model_year = v_model_year
      and p.production_year is null;
  end if;

  insert into public.products (
    brand, model, version, model_year, production_year, is_active, is_public, mmv_id
  )
  select mmv.brand, mmv.model, coalesce(mmv.official_version_label, ''),
         v_model_year, v_production_year, true, false, mmv.id
  where not exists (
    select 1
    from public.products p
    where p.mmv_id = mmv.id
      and p.model_year = v_model_year
      and p.production_year is not distinct from v_production_year
  );

  if auto_mode then
    auto_receipt:=auto_proof||jsonb_build_object('method','OFFICIAL_LITERAL_MY_V1','findingId',f.id,
      'findingFingerprint',f.fingerprint,'jobId',auto_job.id,'modelYearId',applied.id,
      'productId',(select id from public.products where mmv_id=mmv.id and model_year=v_model_year and production_year is null order by id limit 1),
      'humanDecision',false,'initiatedBy',p_actor,'appliedAt',clock_timestamp());
    update public.agent_jobs set input=input||jsonb_build_object('automaticCanonicalReceipt',auto_receipt) where id=auto_job.id;
    update public.agent_runs set summary=summary||jsonb_build_object('automaticCanonicalReceipt',auto_receipt,'canonicalApplied',true) where id=r.id;
    insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
      values('s28d:my-canonical:'||f.id,'MODEL_YEAR_NEW','AGENT_PLATFORM',f.id::text,f.fingerprint,r.completed_at,'APPROVED')
      on conflict(scope_key) do nothing;
  else
  perform public.qa_s28b_reassess_completed_job(j.id)
  from public.agent_jobs j where j.run_id=f.run_id and j.status='COMPLETED'
    and j.input->>'mmvId'=mmv.id::text;
  end if;
  return next applied;
  return;
end;
$function$
;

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
  if j.brand='Ford' and not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') then
    perform public.qa_s28d_reconcile_fipe_existing('Ford');
  end if;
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
          and actor is not null then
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
end $function$
;

-- Reuse existing FIPE decisions and canonical MYs. Never invent a reviewer.
CREATE OR REPLACE FUNCTION public.qa_s28d_reconcile_fipe_existing(p_brand text)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $function$
DECLARE f public.agent_findings; c public.agent_fipe_model_year_candidates; m public.agent_fipe_mapping_candidates;
 y public.catalog_mmv_model_years; outcome text; counts jsonb:='[]';
BEGIN
 IF current_setting('role',true)<>'service_role' OR p_brand<>'Ford' THEN RAISE EXCEPTION 'FIPE_AUTOMATIC_SCOPE_DENIED';END IF;
 FOR f IN SELECT af.* FROM public.agent_findings af JOIN public.agent_runs ar ON ar.id=af.run_id
   WHERE ar.brand='Ford' AND ar.market='BR' AND ar.agent_type='FIPE_DISCOVERY' AND ar.status='COMPLETED'
     AND af.requires_review AND af.finding_type IN ('FIPE_MAPPING_CANDIDATE','FIPE_MODEL_YEAR_CANDIDATE')
     AND NOT EXISTS(SELECT FROM public.agent_reviews rv WHERE rv.finding_id=af.id)
     AND NOT EXISTS(SELECT FROM public.agent_review_cases rc WHERE rc.scope_key='s28d:fipe-reconciled:'||af.id::text)
     FOR UPDATE OF af LOOP
   outcome:=null;
   IF f.finding_type='FIPE_MAPPING_CANDIDATE' THEN
     SELECT * INTO m FROM public.agent_fipe_mapping_candidates WHERE id::text=f.subject->>'candidateId';
     IF m.mmv_id::text=f.subject->>'mmvId' AND m.fipe_code=f.proposal->>'fipeCode' AND m.decision IN ('ACCEPT','REJECT') THEN
       outcome:='REUSED_EXISTING_FIPE_'||m.decision;
     END IF;
   ELSE
     SELECT * INTO c FROM public.agent_fipe_model_year_candidates WHERE id::text=f.subject->>'candidateId' FOR UPDATE;
     SELECT * INTO y FROM public.catalog_mmv_model_years WHERE mmv_id=c.mmv_id AND model_year=c.model_year ORDER BY id LIMIT 1;
     IF c.mmv_id::text=f.subject->>'mmvId' AND c.fipe_code=f.proposal->>'fipeCode'
       AND c.model_year::text=f.subject->>'modelYear' AND c.decision='PENDING' AND y.id IS NOT NULL
       AND EXISTS(SELECT FROM public.catalog_mmv_fipe_mappings mp WHERE mp.mmv_id=c.mmv_id AND mp.fipe_code=c.fipe_code AND mp.status='CONFIRMED') THEN
       UPDATE public.agent_fipe_model_year_candidates SET decision='ACCEPT',reviewed_by=null,reviewed_at=now() WHERE id=c.id;
       outcome:='CANONICAL_MY_ALREADY_PRESENT';
     END IF;
   END IF;
   IF outcome IS NOT NULL THEN
     INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
       VALUES('s28d:fipe-reconciled:'||f.id::text,CASE WHEN f.finding_type='FIPE_MODEL_YEAR_CANDIDATE' THEN 'MODEL_YEAR_NEW' ELSE 'MMV_AMBIGUOUS' END,
         'AGENT_PLATFORM',f.id::text,f.fingerprint,f.created_at,CASE WHEN outcome='REUSED_EXISTING_FIPE_REJECT' THEN 'REJECTED' ELSE 'APPROVED' END)
       ON CONFLICT(scope_key) DO NOTHING;
     UPDATE public.agent_runs SET summary=summary||jsonb_build_object('automaticReconciliations',
       coalesce(summary->'automaticReconciliations','[]'::jsonb)||jsonb_build_array(jsonb_build_object('findingId',f.id,
         'method','EXISTING_CANONICAL_FIPE_V1','outcome',outcome,'humanDecision',false,'at',now(),
         'canonicalYearId',CASE WHEN f.finding_type='FIPE_MODEL_YEAR_CANDIDATE' THEN y.id ELSE null END))) WHERE id=f.run_id;
     counts:=counts||jsonb_build_array(jsonb_build_object('findingId',f.id,'outcome',outcome));
   END IF;
 END LOOP;
 RETURN jsonb_build_object('resolved',counts,'humanReviewsCreated',0);
END $function$;
REVOKE ALL ON FUNCTION public.qa_s28d_reconcile_fipe_existing(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.qa_s28d_reconcile_fipe_existing(text) TO service_role;


CREATE OR REPLACE FUNCTION public.qa_s28d_ford_document_manifest(p_model text,p_version text,p_my int)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $manifest$
SELECT m FROM jsonb_array_elements($documents$[{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit Chassi","version":"350E MT","modelYear":2026,"htmlUrl":"https://www.ford.com.br/ford-pro/transit-chassi/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-chassi/2026/pdf/fbr-transit-chassi-ficha-tecnica.pdf","pdfSha256":"c3d641738f352db7a75fa4f26fe1fac95c107da4ef59113cccfd341a505aa2ea","pdfPage":4,"column":1,"identityEvidence":"Chassis Longo 3,5ton; L4H1; Manual 6 velocidades; Diesel 2.0 EcoBlue","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0005","canonicalLabel":"Motor à combustão","canonicalDetail":"Displacement","kind":"numeric","unit":"L","rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"2","page":4,"locator":"page4:column1:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: 2","ordinal":1},{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Potência [cv @ rpm]","rawValue":"165","page":4,"locator":"page4:column1:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 165","ordinal":2},{"targetCode":"PW_0014","canonicalLabel":"Regime potência máxima (RPM)","canonicalDetail":"Rotation max power","kind":"numeric","unit":"RPM","rawLabel":"Potência [cv @ rpm]","rawValue":"3500","page":4,"locator":"page4:column1:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 3500","ordinal":3},{"targetCode":"PW_0020","canonicalLabel":"Número de velocidades","canonicalDetail":"# of Speed","kind":"numeric","unit":"unit","rawLabel":"Manual de 6 velocidades com overdrive","rawValue":"6","page":4,"locator":"page4:column1:Manual de 6 velocidades com overdrive","sourceExcerpt":"Manual de 6 velocidades com overdrive: 6","ordinal":4},{"targetCode":"PW_0016","canonicalLabel":"Transmissão","canonicalDetail":"Manual (MT)","kind":"scale","unit":null,"rawLabel":"Transmissão manual","rawValue":"MT","page":4,"locator":"page4:column1:Transmissão manual","sourceExcerpt":"Transmissão manual: MT","ordinal":5},{"targetCode":"PW_FUEL_004","canonicalLabel":"Tipo de combustível","canonicalDetail":"Diesel","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"Diesel","page":4,"locator":"page4:column1:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: Diesel","ordinal":6},{"targetCode":"PW_1015","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Combustão (ICE)","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"ICE","page":4,"locator":"page4:column1:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: ICE","ordinal":7},{"targetCode":"PW_0040","canonicalLabel":"Tração","canonicalDetail":"RWD (traseira)","kind":"scale","unit":null,"rawLabel":"Tração Traseira","rawValue":"RWD","page":4,"locator":"page4:column1:Tração Traseira","sourceExcerpt":"Tração Traseira: RWD","ordinal":8},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento total sem extensão","rawValue":"6022","page":4,"locator":"page4:column1:Comprimento total sem extensão","sourceExcerpt":"Comprimento total sem extensão: 6022","ordinal":9},{"targetCode":"DM_0002","canonicalLabel":"Largura (mm)","canonicalDetail":"Width","kind":"numeric","unit":"mm","rawLabel":"Largura total sem espelhos","rawValue":"2111","page":4,"locator":"page4:column1:Largura total sem espelhos","sourceExcerpt":"Largura total sem espelhos: 2111","ordinal":10},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura máxima","rawValue":"2215","page":4,"locator":"page4:column1:Altura máxima","sourceExcerpt":"Altura máxima: 2215","ordinal":11},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Distância entre-eixos","rawValue":"3954","page":4,"locator":"page4:column1:Distância entre-eixos","sourceExcerpt":"Distância entre-eixos: 3954","ordinal":12},{"targetCode":"DM_0008","canonicalLabel":"Peso em ordem de marcha (kg)","canonicalDetail":"Curb weight","kind":"numeric","unit":"kg","rawLabel":"PVOM","rawValue":"2099","page":4,"locator":"page4:column1:PVOM","sourceExcerpt":"PVOM: 2099","ordinal":13},{"targetCode":"DM_0009","canonicalLabel":"Peso bruto total (kg)","canonicalDetail":"Gross vehicle weight","kind":"numeric","unit":"kg","rawLabel":"PBT homologado","rawValue":"3500","page":4,"locator":"page4:column1:PBT homologado","sourceExcerpt":"PBT homologado: 3500","ordinal":14},{"targetCode":"DM_0010","canonicalLabel":"Capacidade de carga (kg)","canonicalDetail":"Load capacity","kind":"numeric","unit":"kg","rawLabel":"Capacidade de carga","rawValue":"1401","page":4,"locator":"page4:column1:Capacidade de carga","sourceExcerpt":"Capacidade de carga: 1401","ordinal":15},{"targetCode":"OW_0006","canonicalLabel":"Tanque de combustível (L)","canonicalDetail":"Fuel tank","kind":"numeric","unit":"L","rawLabel":"Tanque de combustível","rawValue":"71","page":4,"locator":"page4:column1:Tanque de combustível","sourceExcerpt":"Tanque de combustível: 71","ordinal":16},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbags frontais (2): motorista e passageiro","rawValue":"true","page":3,"locator":"page3:column1:Airbags frontais (2): motorista e passageiro","sourceExcerpt":"Airbags frontais (2): motorista e passageiro: true","ordinal":17}],"hash":"662a748bb37a1a637a16eff9571cfe9a68552ed6cfc4bee12881bc5e6c8659d2"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit Chassi","version":"470E MT","modelYear":2026,"htmlUrl":"https://www.ford.com.br/ford-pro/transit-chassi/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-chassi/2026/pdf/fbr-transit-chassi-ficha-tecnica.pdf","pdfSha256":"c3d641738f352db7a75fa4f26fe1fac95c107da4ef59113cccfd341a505aa2ea","pdfPage":4,"column":2,"identityEvidence":"Chassis Longo 4,7ton; L4H1; Manual 6 velocidades; Diesel 2.0 EcoBlue","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0005","canonicalLabel":"Motor à combustão","canonicalDetail":"Displacement","kind":"numeric","unit":"L","rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"2","page":4,"locator":"page4:column2:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: 2","ordinal":1},{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Potência [cv @ rpm]","rawValue":"165","page":4,"locator":"page4:column2:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 165","ordinal":2},{"targetCode":"PW_0014","canonicalLabel":"Regime potência máxima (RPM)","canonicalDetail":"Rotation max power","kind":"numeric","unit":"RPM","rawLabel":"Potência [cv @ rpm]","rawValue":"3500","page":4,"locator":"page4:column2:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 3500","ordinal":3},{"targetCode":"PW_0020","canonicalLabel":"Número de velocidades","canonicalDetail":"# of Speed","kind":"numeric","unit":"unit","rawLabel":"Manual de 6 velocidades com overdrive","rawValue":"6","page":4,"locator":"page4:column2:Manual de 6 velocidades com overdrive","sourceExcerpt":"Manual de 6 velocidades com overdrive: 6","ordinal":4},{"targetCode":"PW_0016","canonicalLabel":"Transmissão","canonicalDetail":"Manual (MT)","kind":"scale","unit":null,"rawLabel":"Transmissão manual","rawValue":"MT","page":4,"locator":"page4:column2:Transmissão manual","sourceExcerpt":"Transmissão manual: MT","ordinal":5},{"targetCode":"PW_FUEL_004","canonicalLabel":"Tipo de combustível","canonicalDetail":"Diesel","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"Diesel","page":4,"locator":"page4:column2:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: Diesel","ordinal":6},{"targetCode":"PW_1015","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Combustão (ICE)","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"ICE","page":4,"locator":"page4:column2:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: ICE","ordinal":7},{"targetCode":"PW_0040","canonicalLabel":"Tração","canonicalDetail":"RWD (traseira)","kind":"scale","unit":null,"rawLabel":"Tração Traseira","rawValue":"RWD","page":4,"locator":"page4:column2:Tração Traseira","sourceExcerpt":"Tração Traseira: RWD","ordinal":8},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento total sem extensão","rawValue":"6022","page":4,"locator":"page4:column2:Comprimento total sem extensão","sourceExcerpt":"Comprimento total sem extensão: 6022","ordinal":9},{"targetCode":"DM_0002","canonicalLabel":"Largura (mm)","canonicalDetail":"Width","kind":"numeric","unit":"mm","rawLabel":"Largura total sem espelhos","rawValue":"2111","page":4,"locator":"page4:column2:Largura total sem espelhos","sourceExcerpt":"Largura total sem espelhos: 2111","ordinal":10},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura máxima","rawValue":"2215","page":4,"locator":"page4:column2:Altura máxima","sourceExcerpt":"Altura máxima: 2215","ordinal":11},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Distância entre-eixos","rawValue":"3954","page":4,"locator":"page4:column2:Distância entre-eixos","sourceExcerpt":"Distância entre-eixos: 3954","ordinal":12},{"targetCode":"DM_0008","canonicalLabel":"Peso em ordem de marcha (kg)","canonicalDetail":"Curb weight","kind":"numeric","unit":"kg","rawLabel":"PVOM","rawValue":"2099","page":4,"locator":"page4:column2:PVOM","sourceExcerpt":"PVOM: 2099","ordinal":13},{"targetCode":"DM_0009","canonicalLabel":"Peso bruto total (kg)","canonicalDetail":"Gross vehicle weight","kind":"numeric","unit":"kg","rawLabel":"PBT homologado","rawValue":"4700","page":4,"locator":"page4:column2:PBT homologado","sourceExcerpt":"PBT homologado: 4700","ordinal":14},{"targetCode":"DM_0010","canonicalLabel":"Capacidade de carga (kg)","canonicalDetail":"Load capacity","kind":"numeric","unit":"kg","rawLabel":"Capacidade de carga","rawValue":"2601","page":4,"locator":"page4:column2:Capacidade de carga","sourceExcerpt":"Capacidade de carga: 2601","ordinal":15},{"targetCode":"OW_0006","canonicalLabel":"Tanque de combustível (L)","canonicalDetail":"Fuel tank","kind":"numeric","unit":"L","rawLabel":"Tanque de combustível","rawValue":"71","page":4,"locator":"page4:column2:Tanque de combustível","sourceExcerpt":"Tanque de combustível: 71","ordinal":16},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbags frontais (2): motorista e passageiro","rawValue":"true","page":3,"locator":"page3:column2:Airbags frontais (2): motorista e passageiro","sourceExcerpt":"Airbags frontais (2): motorista e passageiro: true","ordinal":17}],"hash":"f7ed126ecc471d833f2946669e02ea0ae93a74873d1b67dbe70a62994430ace1"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit Minibus","version":"410L 14+1 MT","modelYear":2026,"htmlUrl":"https://www.ford.com.br/ford-pro/transit-minibus/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-minibus/2026/pdf/fbr-transit-minibus-ficha-tecnica.pdf","pdfSha256":"5e1d1803fe7d4427f444c0ab549dcaa2cd05499aa713453d05010d0073fd743e","pdfPage":4,"column":1,"identityEvidence":"Minibus 14+1 MT; printed column 1/8; Vidrada columns 3,4,7,8 excluded","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0005","canonicalLabel":"Motor à combustão","canonicalDetail":"Displacement","kind":"numeric","unit":"L","rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"2","page":4,"locator":"page4:column1:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: 2","ordinal":1},{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Potência [cv @ rpm]","rawValue":"165","page":4,"locator":"page4:column1:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 165","ordinal":2},{"targetCode":"PW_0014","canonicalLabel":"Regime potência máxima (RPM)","canonicalDetail":"Rotation max power","kind":"numeric","unit":"RPM","rawLabel":"Potência [cv @ rpm]","rawValue":"3500","page":4,"locator":"page4:column1:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 3500","ordinal":3},{"targetCode":"PW_0020","canonicalLabel":"Número de velocidades","canonicalDetail":"# of Speed","kind":"numeric","unit":"unit","rawLabel":"Transmissão 6 velocidades","rawValue":"6","page":4,"locator":"page4:column1:Transmissão 6 velocidades","sourceExcerpt":"Transmissão 6 velocidades: 6","ordinal":4},{"targetCode":"PW_0016","canonicalLabel":"Transmissão","canonicalDetail":"Manual (MT)","kind":"scale","unit":null,"rawLabel":"Transmissão","rawValue":"MT","page":4,"locator":"page4:column1:Transmissão","sourceExcerpt":"Transmissão: MT","ordinal":5},{"targetCode":"PW_FUEL_004","canonicalLabel":"Tipo de combustível","canonicalDetail":"Diesel","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"Diesel","page":4,"locator":"page4:column1:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: Diesel","ordinal":6},{"targetCode":"PW_1015","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Combustão (ICE)","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"ICE","page":4,"locator":"page4:column1:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: ICE","ordinal":7},{"targetCode":"PW_0040","canonicalLabel":"Tração","canonicalDetail":"RWD (traseira)","kind":"scale","unit":null,"rawLabel":"Tração Traseira","rawValue":"RWD","page":4,"locator":"page4:column1:Tração Traseira","sourceExcerpt":"Tração Traseira: RWD","ordinal":8},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento total (A)","rawValue":"5981","page":4,"locator":"page4:column1:Comprimento total (A)","sourceExcerpt":"Comprimento total (A): 5981","ordinal":9},{"targetCode":"DM_0002","canonicalLabel":"Largura (mm)","canonicalDetail":"Width","kind":"numeric","unit":"mm","rawLabel":"Largura total sem espelhos","rawValue":"2059","page":4,"locator":"page4:column1:Largura total sem espelhos","sourceExcerpt":"Largura total sem espelhos: 2059","ordinal":10},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura máxima (C)","rawValue":"2547","page":4,"locator":"page4:column1:Altura máxima (C)","sourceExcerpt":"Altura máxima (C): 2547","ordinal":11},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Distância entre-eixos (D)","rawValue":"3750","page":4,"locator":"page4:column1:Distância entre-eixos (D)","sourceExcerpt":"Distância entre-eixos (D): 3750","ordinal":12},{"targetCode":"DM_0008","canonicalLabel":"Peso em ordem de marcha (kg)","canonicalDetail":"Curb weight","kind":"numeric","unit":"kg","rawLabel":"PVOM","rawValue":"2779","page":4,"locator":"page4:column1:PVOM","sourceExcerpt":"PVOM: 2779","ordinal":13},{"targetCode":"DM_0009","canonicalLabel":"Peso bruto total (kg)","canonicalDetail":"Gross vehicle weight","kind":"numeric","unit":"kg","rawLabel":"PBT homologado","rawValue":"4100","page":4,"locator":"page4:column1:PBT homologado","sourceExcerpt":"PBT homologado: 4100","ordinal":14},{"targetCode":"OW_0006","canonicalLabel":"Tanque de combustível (L)","canonicalDetail":"Fuel tank","kind":"numeric","unit":"L","rawLabel":"Tanque de combustível","rawValue":"71","page":4,"locator":"page4:column1:Tanque de combustível","sourceExcerpt":"Tanque de combustível: 71","ordinal":15},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbags frontais (2): motorista e passageiro","rawValue":"true","page":3,"locator":"page3:column1:Airbags frontais (2): motorista e passageiro","sourceExcerpt":"Airbags frontais (2): motorista e passageiro: true","ordinal":16}],"hash":"0d5a91a7831a03b6d44257484398e94fed1854fc7705691c4b997d88ec17593a"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit Minibus","version":"460E 17+1 MT","modelYear":2026,"htmlUrl":"https://www.ford.com.br/ford-pro/transit-minibus/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-minibus/2026/pdf/fbr-transit-minibus-ficha-tecnica.pdf","pdfSha256":"5e1d1803fe7d4427f444c0ab549dcaa2cd05499aa713453d05010d0073fd743e","pdfPage":4,"column":2,"identityEvidence":"Minibus 17+1 MT; printed column 2/8; Vidrada columns 3,4,7,8 excluded","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0005","canonicalLabel":"Motor à combustão","canonicalDetail":"Displacement","kind":"numeric","unit":"L","rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"2","page":4,"locator":"page4:column2:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: 2","ordinal":1},{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Potência [cv @ rpm]","rawValue":"165","page":4,"locator":"page4:column2:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 165","ordinal":2},{"targetCode":"PW_0014","canonicalLabel":"Regime potência máxima (RPM)","canonicalDetail":"Rotation max power","kind":"numeric","unit":"RPM","rawLabel":"Potência [cv @ rpm]","rawValue":"3500","page":4,"locator":"page4:column2:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 3500","ordinal":3},{"targetCode":"PW_0020","canonicalLabel":"Número de velocidades","canonicalDetail":"# of Speed","kind":"numeric","unit":"unit","rawLabel":"Transmissão 6 velocidades","rawValue":"6","page":4,"locator":"page4:column2:Transmissão 6 velocidades","sourceExcerpt":"Transmissão 6 velocidades: 6","ordinal":4},{"targetCode":"PW_0016","canonicalLabel":"Transmissão","canonicalDetail":"Manual (MT)","kind":"scale","unit":null,"rawLabel":"Transmissão","rawValue":"MT","page":4,"locator":"page4:column2:Transmissão","sourceExcerpt":"Transmissão: MT","ordinal":5},{"targetCode":"PW_FUEL_004","canonicalLabel":"Tipo de combustível","canonicalDetail":"Diesel","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"Diesel","page":4,"locator":"page4:column2:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: Diesel","ordinal":6},{"targetCode":"PW_1015","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Combustão (ICE)","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"ICE","page":4,"locator":"page4:column2:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: ICE","ordinal":7},{"targetCode":"PW_0040","canonicalLabel":"Tração","canonicalDetail":"RWD (traseira)","kind":"scale","unit":null,"rawLabel":"Tração Traseira","rawValue":"RWD","page":4,"locator":"page4:column2:Tração Traseira","sourceExcerpt":"Tração Traseira: RWD","ordinal":8},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento total (A)","rawValue":"6704","page":4,"locator":"page4:column2:Comprimento total (A)","sourceExcerpt":"Comprimento total (A): 6704","ordinal":9},{"targetCode":"DM_0002","canonicalLabel":"Largura (mm)","canonicalDetail":"Width","kind":"numeric","unit":"mm","rawLabel":"Largura total sem espelhos","rawValue":"2126","page":4,"locator":"page4:column2:Largura total sem espelhos","sourceExcerpt":"Largura total sem espelhos: 2126","ordinal":10},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura máxima (C)","rawValue":"2781","page":4,"locator":"page4:column2:Altura máxima (C)","sourceExcerpt":"Altura máxima (C): 2781","ordinal":11},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Distância entre-eixos (D)","rawValue":"3750","page":4,"locator":"page4:column2:Distância entre-eixos (D)","sourceExcerpt":"Distância entre-eixos (D): 3750","ordinal":12},{"targetCode":"DM_0008","canonicalLabel":"Peso em ordem de marcha (kg)","canonicalDetail":"Curb weight","kind":"numeric","unit":"kg","rawLabel":"PVOM","rawValue":"3186","page":4,"locator":"page4:column2:PVOM","sourceExcerpt":"PVOM: 3186","ordinal":13},{"targetCode":"DM_0009","canonicalLabel":"Peso bruto total (kg)","canonicalDetail":"Gross vehicle weight","kind":"numeric","unit":"kg","rawLabel":"PBT homologado","rawValue":"4600","page":4,"locator":"page4:column2:PBT homologado","sourceExcerpt":"PBT homologado: 4600","ordinal":14},{"targetCode":"OW_0006","canonicalLabel":"Tanque de combustível (L)","canonicalDetail":"Fuel tank","kind":"numeric","unit":"L","rawLabel":"Tanque de combustível","rawValue":"71","page":4,"locator":"page4:column2:Tanque de combustível","sourceExcerpt":"Tanque de combustível: 71","ordinal":15},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbags frontais (2): motorista e passageiro","rawValue":"true","page":3,"locator":"page3:column2:Airbags frontais (2): motorista e passageiro","sourceExcerpt":"Airbags frontais (2): motorista e passageiro: true","ordinal":16}],"hash":"925ff0b1643cdf6fb1da7b904694ad09399a6eb8965853024e7fb317ef552fbf"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit Minibus","version":"410L 14+1 AT","modelYear":2026,"htmlUrl":"https://www.ford.com.br/ford-pro/transit-minibus/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-minibus/2026/pdf/fbr-transit-minibus-ficha-tecnica.pdf","pdfSha256":"5e1d1803fe7d4427f444c0ab549dcaa2cd05499aa713453d05010d0073fd743e","pdfPage":4,"column":5,"identityEvidence":"Minibus 14+1 AT; printed column 5/8; Vidrada columns 3,4,7,8 excluded","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0005","canonicalLabel":"Motor à combustão","canonicalDetail":"Displacement","kind":"numeric","unit":"L","rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"2","page":4,"locator":"page4:column5:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: 2","ordinal":1},{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Potência [cv @ rpm]","rawValue":"165","page":4,"locator":"page4:column5:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 165","ordinal":2},{"targetCode":"PW_0014","canonicalLabel":"Regime potência máxima (RPM)","canonicalDetail":"Rotation max power","kind":"numeric","unit":"RPM","rawLabel":"Potência [cv @ rpm]","rawValue":"3500","page":4,"locator":"page4:column5:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 3500","ordinal":3},{"targetCode":"PW_0020","canonicalLabel":"Número de velocidades","canonicalDetail":"# of Speed","kind":"numeric","unit":"unit","rawLabel":"Transmissão 10 velocidades","rawValue":"10","page":4,"locator":"page4:column5:Transmissão 10 velocidades","sourceExcerpt":"Transmissão 10 velocidades: 10","ordinal":4},{"targetCode":"PW_1045","canonicalLabel":"Transmissão","canonicalDetail":"Automática (AT)","kind":"scale","unit":null,"rawLabel":"Transmissão","rawValue":"AT","page":4,"locator":"page4:column5:Transmissão","sourceExcerpt":"Transmissão: AT","ordinal":5},{"targetCode":"PW_FUEL_004","canonicalLabel":"Tipo de combustível","canonicalDetail":"Diesel","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"Diesel","page":4,"locator":"page4:column5:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: Diesel","ordinal":6},{"targetCode":"PW_1015","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Combustão (ICE)","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"ICE","page":4,"locator":"page4:column5:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: ICE","ordinal":7},{"targetCode":"PW_0040","canonicalLabel":"Tração","canonicalDetail":"RWD (traseira)","kind":"scale","unit":null,"rawLabel":"Tração Traseira","rawValue":"RWD","page":4,"locator":"page4:column5:Tração Traseira","sourceExcerpt":"Tração Traseira: RWD","ordinal":8},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento total (A)","rawValue":"5981","page":4,"locator":"page4:column5:Comprimento total (A)","sourceExcerpt":"Comprimento total (A): 5981","ordinal":9},{"targetCode":"DM_0002","canonicalLabel":"Largura (mm)","canonicalDetail":"Width","kind":"numeric","unit":"mm","rawLabel":"Largura total sem espelhos","rawValue":"2059","page":4,"locator":"page4:column5:Largura total sem espelhos","sourceExcerpt":"Largura total sem espelhos: 2059","ordinal":10},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura máxima (C)","rawValue":"2547","page":4,"locator":"page4:column5:Altura máxima (C)","sourceExcerpt":"Altura máxima (C): 2547","ordinal":11},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Distância entre-eixos (D)","rawValue":"3750","page":4,"locator":"page4:column5:Distância entre-eixos (D)","sourceExcerpt":"Distância entre-eixos (D): 3750","ordinal":12},{"targetCode":"DM_0008","canonicalLabel":"Peso em ordem de marcha (kg)","canonicalDetail":"Curb weight","kind":"numeric","unit":"kg","rawLabel":"PVOM","rawValue":"2828","page":4,"locator":"page4:column5:PVOM","sourceExcerpt":"PVOM: 2828","ordinal":13},{"targetCode":"DM_0009","canonicalLabel":"Peso bruto total (kg)","canonicalDetail":"Gross vehicle weight","kind":"numeric","unit":"kg","rawLabel":"PBT homologado","rawValue":"4100","page":4,"locator":"page4:column5:PBT homologado","sourceExcerpt":"PBT homologado: 4100","ordinal":14},{"targetCode":"OW_0006","canonicalLabel":"Tanque de combustível (L)","canonicalDetail":"Fuel tank","kind":"numeric","unit":"L","rawLabel":"Tanque de combustível","rawValue":"71","page":4,"locator":"page4:column5:Tanque de combustível","sourceExcerpt":"Tanque de combustível: 71","ordinal":15},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbags frontais (2): motorista e passageiro","rawValue":"true","page":3,"locator":"page3:column5:Airbags frontais (2): motorista e passageiro","sourceExcerpt":"Airbags frontais (2): motorista e passageiro: true","ordinal":16}],"hash":"80eb6b456561ad957cbc9c182f5bce9530db6ac1cec2cdbecd637656113ee0c1"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit Minibus","version":"460E 17+1 AT","modelYear":2026,"htmlUrl":"https://www.ford.com.br/ford-pro/transit-minibus/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-minibus/2026/pdf/fbr-transit-minibus-ficha-tecnica.pdf","pdfSha256":"5e1d1803fe7d4427f444c0ab549dcaa2cd05499aa713453d05010d0073fd743e","pdfPage":4,"column":6,"identityEvidence":"Minibus 17+1 AT; printed column 6/8; Vidrada columns 3,4,7,8 excluded","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0005","canonicalLabel":"Motor à combustão","canonicalDetail":"Displacement","kind":"numeric","unit":"L","rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"2","page":4,"locator":"page4:column6:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: 2","ordinal":1},{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Potência [cv @ rpm]","rawValue":"165","page":4,"locator":"page4:column6:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 165","ordinal":2},{"targetCode":"PW_0014","canonicalLabel":"Regime potência máxima (RPM)","canonicalDetail":"Rotation max power","kind":"numeric","unit":"RPM","rawLabel":"Potência [cv @ rpm]","rawValue":"3500","page":4,"locator":"page4:column6:Potência [cv @ rpm]","sourceExcerpt":"Potência [cv @ rpm]: 3500","ordinal":3},{"targetCode":"PW_0020","canonicalLabel":"Número de velocidades","canonicalDetail":"# of Speed","kind":"numeric","unit":"unit","rawLabel":"Transmissão 10 velocidades","rawValue":"10","page":4,"locator":"page4:column6:Transmissão 10 velocidades","sourceExcerpt":"Transmissão 10 velocidades: 10","ordinal":4},{"targetCode":"PW_1045","canonicalLabel":"Transmissão","canonicalDetail":"Automática (AT)","kind":"scale","unit":null,"rawLabel":"Transmissão","rawValue":"AT","page":4,"locator":"page4:column6:Transmissão","sourceExcerpt":"Transmissão: AT","ordinal":5},{"targetCode":"PW_FUEL_004","canonicalLabel":"Tipo de combustível","canonicalDetail":"Diesel","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"Diesel","page":4,"locator":"page4:column6:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: Diesel","ordinal":6},{"targetCode":"PW_1015","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Combustão (ICE)","kind":"scale","unit":null,"rawLabel":"Motor Diesel 2.0 EcoBlue","rawValue":"ICE","page":4,"locator":"page4:column6:Motor Diesel 2.0 EcoBlue","sourceExcerpt":"Motor Diesel 2.0 EcoBlue: ICE","ordinal":7},{"targetCode":"PW_0040","canonicalLabel":"Tração","canonicalDetail":"RWD (traseira)","kind":"scale","unit":null,"rawLabel":"Tração Traseira","rawValue":"RWD","page":4,"locator":"page4:column6:Tração Traseira","sourceExcerpt":"Tração Traseira: RWD","ordinal":8},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento total (A)","rawValue":"6704","page":4,"locator":"page4:column6:Comprimento total (A)","sourceExcerpt":"Comprimento total (A): 6704","ordinal":9},{"targetCode":"DM_0002","canonicalLabel":"Largura (mm)","canonicalDetail":"Width","kind":"numeric","unit":"mm","rawLabel":"Largura total sem espelhos","rawValue":"2126","page":4,"locator":"page4:column6:Largura total sem espelhos","sourceExcerpt":"Largura total sem espelhos: 2126","ordinal":10},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura máxima (C)","rawValue":"2781","page":4,"locator":"page4:column6:Altura máxima (C)","sourceExcerpt":"Altura máxima (C): 2781","ordinal":11},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Distância entre-eixos (D)","rawValue":"3750","page":4,"locator":"page4:column6:Distância entre-eixos (D)","sourceExcerpt":"Distância entre-eixos (D): 3750","ordinal":12},{"targetCode":"DM_0008","canonicalLabel":"Peso em ordem de marcha (kg)","canonicalDetail":"Curb weight","kind":"numeric","unit":"kg","rawLabel":"PVOM","rawValue":"3244","page":4,"locator":"page4:column6:PVOM","sourceExcerpt":"PVOM: 3244","ordinal":13},{"targetCode":"DM_0009","canonicalLabel":"Peso bruto total (kg)","canonicalDetail":"Gross vehicle weight","kind":"numeric","unit":"kg","rawLabel":"PBT homologado","rawValue":"4600","page":4,"locator":"page4:column6:PBT homologado","sourceExcerpt":"PBT homologado: 4600","ordinal":14},{"targetCode":"OW_0006","canonicalLabel":"Tanque de combustível (L)","canonicalDetail":"Fuel tank","kind":"numeric","unit":"L","rawLabel":"Tanque de combustível","rawValue":"71","page":4,"locator":"page4:column6:Tanque de combustível","sourceExcerpt":"Tanque de combustível: 71","ordinal":15},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbags frontais (2): motorista e passageiro","rawValue":"true","page":3,"locator":"page3:column6:Airbags frontais (2): motorista e passageiro","sourceExcerpt":"Airbags frontais (2): motorista e passageiro: true","ordinal":16}],"hash":"e85eda239b19700ee7dd0f5b57ce35ef2349d94fa42d03d59fac13b4e74e2b83"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit City","version":"Furgão L1H1","modelYear":2027,"htmlUrl":"https://www.ford.com.br/ford-pro/nova-transit-city/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-city/2027/pdf/fbr-nova%20transit-city-ficha-tecnica.pdf","pdfSha256":"c4a462037d4cb8f56a49f404ff98c9dac8e5391183f60b561d322cfcfb9e27f0","pdfPage":1,"column":1,"identityEvidence":"TRANSIT CITY FURGÃO E CHASSI; Furgão L1H1; column 1/3; Motor Elétrico 110kW/150CV; cabin 2+1","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Motor Elétrico (kW/CV) 110/150","rawValue":"150","page":1,"locator":"page1:column1:Motor Elétrico (kW/CV) 110/150","sourceExcerpt":"Motor Elétrico (kW/CV) 110/150: 150","ordinal":1},{"targetCode":"PW_0004","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Elétrico (EV)","kind":"scale","unit":null,"rawLabel":"Motor Elétrico","rawValue":"EV","page":1,"locator":"page1:column1:Motor Elétrico","sourceExcerpt":"Motor Elétrico: EV","ordinal":2},{"targetCode":"PW_FUEL_006","canonicalLabel":"Tipo de combustível","canonicalDetail":"Elétrico","kind":"scale","unit":null,"rawLabel":"Motor Elétrico","rawValue":"Electric","page":1,"locator":"page1:column1:Motor Elétrico","sourceExcerpt":"Motor Elétrico: Electric","ordinal":3},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento (mm)","rawValue":"4985","page":1,"locator":"page1:column1:Comprimento (mm)","sourceExcerpt":"Comprimento (mm): 4985","ordinal":4},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura (mm)","rawValue":"1991","page":1,"locator":"page1:column1:Altura (mm)","sourceExcerpt":"Altura (mm): 1991","ordinal":5},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Entre Eixos (mm)","rawValue":"3060","page":1,"locator":"page1:column1:Entre Eixos (mm)","sourceExcerpt":"Entre Eixos (mm): 3060","ordinal":6},{"targetCode":"DM_0010","canonicalLabel":"Capacidade de carga (kg)","canonicalDetail":"Load capacity","kind":"numeric","unit":"kg","rawLabel":"Capacidade de Carga (kg)","rawValue":"1085","page":1,"locator":"page1:column1:Capacidade de Carga (kg)","sourceExcerpt":"Capacidade de Carga (kg): 1085","ordinal":7},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbag para Motorista e Passageiro","rawValue":"true","page":1,"locator":"page1:column1:Airbag para Motorista e Passageiro","sourceExcerpt":"Airbag para Motorista e Passageiro: true","ordinal":8},{"targetCode":"IN_0025","canonicalLabel":"Banco do motorista com aquecimento","canonicalDetail":"Heated (Driver)","kind":"binary","unit":null,"rawLabel":"Banco do Motorista com 6 posições e aquecimento","rawValue":"true","page":1,"locator":"page1:column1:Banco do Motorista com 6 posições e aquecimento","sourceExcerpt":"Banco do Motorista com 6 posições e aquecimento: true","ordinal":9},{"targetCode":"OW_0008","canonicalLabel":"Autonomia total (km)","canonicalDetail":"TTL autonomy","kind":"numeric","unit":"km","rawLabel":"Autonomia Inmetro* (km)","rawValue":"186","page":1,"locator":"page1:column1:Autonomia Inmetro* (km)","sourceExcerpt":"Autonomia Inmetro* (km): 186","ordinal":10}],"hash":"3af54a9fa8a7de5c881503d686f2e8376027ed326165b64011ae1c8a06c72904"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit City","version":"Furgão L2H2","modelYear":2027,"htmlUrl":"https://www.ford.com.br/ford-pro/nova-transit-city/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-city/2027/pdf/fbr-nova%20transit-city-ficha-tecnica.pdf","pdfSha256":"c4a462037d4cb8f56a49f404ff98c9dac8e5391183f60b561d322cfcfb9e27f0","pdfPage":1,"column":2,"identityEvidence":"TRANSIT CITY FURGÃO E CHASSI; Furgão L2H2; column 2/3; Motor Elétrico 110kW/150CV; cabin 2+1","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Motor Elétrico (kW/CV) 110/150","rawValue":"150","page":1,"locator":"page1:column2:Motor Elétrico (kW/CV) 110/150","sourceExcerpt":"Motor Elétrico (kW/CV) 110/150: 150","ordinal":1},{"targetCode":"PW_0004","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Elétrico (EV)","kind":"scale","unit":null,"rawLabel":"Motor Elétrico","rawValue":"EV","page":1,"locator":"page1:column2:Motor Elétrico","sourceExcerpt":"Motor Elétrico: EV","ordinal":2},{"targetCode":"PW_FUEL_006","canonicalLabel":"Tipo de combustível","canonicalDetail":"Elétrico","kind":"scale","unit":null,"rawLabel":"Motor Elétrico","rawValue":"Electric","page":1,"locator":"page1:column2:Motor Elétrico","sourceExcerpt":"Motor Elétrico: Electric","ordinal":3},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento (mm)","rawValue":"5285","page":1,"locator":"page1:column2:Comprimento (mm)","sourceExcerpt":"Comprimento (mm): 5285","ordinal":4},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura (mm)","rawValue":"2285","page":1,"locator":"page1:column2:Altura (mm)","sourceExcerpt":"Altura (mm): 2285","ordinal":5},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Entre Eixos (mm)","rawValue":"3360","page":1,"locator":"page1:column2:Entre Eixos (mm)","sourceExcerpt":"Entre Eixos (mm): 3360","ordinal":6},{"targetCode":"DM_0010","canonicalLabel":"Capacidade de carga (kg)","canonicalDetail":"Load capacity","kind":"numeric","unit":"kg","rawLabel":"Capacidade de Carga (kg)","rawValue":"1275","page":1,"locator":"page1:column2:Capacidade de Carga (kg)","sourceExcerpt":"Capacidade de Carga (kg): 1275","ordinal":7},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbag para Motorista e Passageiro","rawValue":"true","page":1,"locator":"page1:column2:Airbag para Motorista e Passageiro","sourceExcerpt":"Airbag para Motorista e Passageiro: true","ordinal":8},{"targetCode":"IN_0025","canonicalLabel":"Banco do motorista com aquecimento","canonicalDetail":"Heated (Driver)","kind":"binary","unit":null,"rawLabel":"Banco do Motorista com 6 posições e aquecimento","rawValue":"true","page":1,"locator":"page1:column2:Banco do Motorista com 6 posições e aquecimento","sourceExcerpt":"Banco do Motorista com 6 posições e aquecimento: true","ordinal":9},{"targetCode":"OW_0008","canonicalLabel":"Autonomia total (km)","canonicalDetail":"TTL autonomy","kind":"numeric","unit":"km","rawLabel":"Autonomia Inmetro* (km)","rawValue":"186","page":1,"locator":"page1:column2:Autonomia Inmetro* (km)","sourceExcerpt":"Autonomia Inmetro* (km): 186","ordinal":10}],"hash":"2cbcce643aa4f90b8136e33f9203df0509fc499557d44e1fe6efd6c2c69eb7e8"},{"revision":"FORD_VERIFIED_DOCUMENT_V1","brand":"Ford","model":"Transit City","version":"Chassi L2H1","modelYear":2027,"htmlUrl":"https://www.ford.com.br/ford-pro/nova-transit-city/","pdfUrl":"https://www.ford.com.br/content/dam/na/ford/pt_br/nameplate/transit-city/2027/pdf/fbr-nova%20transit-city-ficha-tecnica.pdf","pdfSha256":"c4a462037d4cb8f56a49f404ff98c9dac8e5391183f60b561d322cfcfb9e27f0","pdfPage":1,"column":3,"identityEvidence":"TRANSIT CITY FURGÃO E CHASSI; Chassi L2H1; column 3/3; Motor Elétrico 110kW/150CV; cabin 2+1","modelYearEvidence":"Dedicated official model page has explicit modelYear; PDF content confirms body/version, not filename MY","claims":[{"targetCode":"PW_0011","canonicalLabel":"Potência máxima (cv)","canonicalDetail":"Max power","kind":"numeric","unit":"cv","rawLabel":"Motor Elétrico (kW/CV) 110/150","rawValue":"150","page":1,"locator":"page1:column3:Motor Elétrico (kW/CV) 110/150","sourceExcerpt":"Motor Elétrico (kW/CV) 110/150: 150","ordinal":1},{"targetCode":"PW_0004","canonicalLabel":"Tecnologia de propulsão","canonicalDetail":"Elétrico (EV)","kind":"scale","unit":null,"rawLabel":"Motor Elétrico","rawValue":"EV","page":1,"locator":"page1:column3:Motor Elétrico","sourceExcerpt":"Motor Elétrico: EV","ordinal":2},{"targetCode":"PW_FUEL_006","canonicalLabel":"Tipo de combustível","canonicalDetail":"Elétrico","kind":"scale","unit":null,"rawLabel":"Motor Elétrico","rawValue":"Electric","page":1,"locator":"page1:column3:Motor Elétrico","sourceExcerpt":"Motor Elétrico: Electric","ordinal":3},{"targetCode":"DM_0001","canonicalLabel":"Comprimento (mm)","canonicalDetail":"Length","kind":"numeric","unit":"mm","rawLabel":"Comprimento (mm)","rawValue":"5200","page":1,"locator":"page1:column3:Comprimento (mm)","sourceExcerpt":"Comprimento (mm): 5200","ordinal":4},{"targetCode":"DM_0003","canonicalLabel":"Altura (mm)","canonicalDetail":"Height","kind":"numeric","unit":"mm","rawLabel":"Altura (mm)","rawValue":"2003","page":1,"locator":"page1:column3:Altura (mm)","sourceExcerpt":"Altura (mm): 2003","ordinal":5},{"targetCode":"DM_0004","canonicalLabel":"Distância entre eixos (mm)","canonicalDetail":"Wheelbase","kind":"numeric","unit":"mm","rawLabel":"Entre Eixos (mm)","rawValue":"3360","page":1,"locator":"page1:column3:Entre Eixos (mm)","sourceExcerpt":"Entre Eixos (mm): 3360","ordinal":6},{"targetCode":"DM_0010","canonicalLabel":"Capacidade de carga (kg)","canonicalDetail":"Load capacity","kind":"numeric","unit":"kg","rawLabel":"Capacidade de Carga (kg)","rawValue":"1600","page":1,"locator":"page1:column3:Capacidade de Carga (kg)","sourceExcerpt":"Capacidade de Carga (kg): 1600","ordinal":7},{"targetCode":"SF_0011","canonicalLabel":"Airbags frontais duplos","canonicalDetail":"Front airbags","kind":"binary","unit":null,"rawLabel":"Airbag para Motorista e Passageiro","rawValue":"true","page":1,"locator":"page1:column3:Airbag para Motorista e Passageiro","sourceExcerpt":"Airbag para Motorista e Passageiro: true","ordinal":8},{"targetCode":"IN_0025","canonicalLabel":"Banco do motorista com aquecimento","canonicalDetail":"Heated (Driver)","kind":"binary","unit":null,"rawLabel":"Banco do Motorista com 6 posições e aquecimento","rawValue":"true","page":1,"locator":"page1:column3:Banco do Motorista com 6 posições e aquecimento","sourceExcerpt":"Banco do Motorista com 6 posições e aquecimento: true","ordinal":9}],"hash":"b5734c694ba0579d243d9298e20e6d06c639a1995538815330385aad57952607"}]$documents$::jsonb) m
WHERE m->>'model'=p_model AND m->>'version'=p_version AND m->>'modelYear'=p_my::text;
$manifest$;
REVOKE ALL ON FUNCTION public.qa_s28d_ford_document_manifest(text,text,int) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.qa_s28d_ford_document_manifest(text,text,int) TO service_role;

CREATE OR REPLACE FUNCTION public.s27f_stage_ford_source_validity(p_product_id integer, p_fusion_run_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE p public.products;r public.agent_runs;d public.agent_spec_documents;
 v_case uuid;v_policy uuid;v_sha text;v_corrob integer;v_key text; mf jsonb;
BEGIN

 SELECT * INTO p FROM public.products WHERE id=p_product_id;
 SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
 IF p.brand='Ford' AND r.run_mode='OFFICIAL_SPEC_SOURCE_BINDING' THEN
   mf:=public.qa_s28d_ford_document_manifest(p.model,p.version,p.model_year);
   IF mf IS NULL OR NOT p.is_active OR p.mmv_id IS NULL OR r.status<>'COMPLETED' OR r.brand<>'Ford' OR r.market<>'BR'
     OR r.input->>'targetProductId'<>p.id::text OR r.summary->>'sourceQualityGate'<>'FORD_VERIFIED_DOCUMENT_V1'
     OR r.summary#>>'{snapshot,mmvId}'<>p.mmv_id::text OR r.summary#>>'{snapshot,version}'<>p.version
     OR r.summary#>>'{snapshot,modelYear}'<>p.model_year::text
     OR r.input->>'pdfUrl' IS DISTINCT FROM mf->>'pdfUrl' OR r.input->>'pdfSha256' IS DISTINCT FROM mf->>'pdfSha256'
     OR r.summary#>'{snapshot,manifest}' IS DISTINCT FROM mf
     OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=p.model_year)
   THEN RAISE EXCEPTION 'S27F_SOURCE_IDENTITY_NOT_VERIFIED';END IF;
   v_sha:=mf->>'pdfSha256';
   INSERT INTO public.agent_spec_documents(source_family_key,source_document_key,content_sha256,source_authority,
     source_url,original_filename,source_captured_at,import_agent_run_id)
   SELECT 'FORD:'||p.model,'FORD:'||v_sha,v_sha,'MANUFACTURER',mf->>'pdfUrl',null,r.completed_at,r.id
     WHERE NOT EXISTS(SELECT FROM public.agent_spec_documents WHERE content_sha256=v_sha AND source_url=mf->>'pdfUrl');
   SELECT * INTO d FROM public.agent_spec_documents WHERE content_sha256=v_sha AND source_url=mf->>'pdfUrl' ORDER BY created_at LIMIT 1;
   v_key:='s28d:spec-source:'||p.mmv_id::text||':'||p.model_year||':'||v_sha;
   INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
   VALUES(v_key,'SPEC_SOURCE_VALIDITY','AGENT_PLATFORM',d.id::text,v_sha,r.completed_at,'WAITING') ON CONFLICT(scope_key) DO NOTHING;
   SELECT id INTO v_case FROM public.agent_review_cases WHERE scope_key=v_key;
   INSERT INTO public.agent_spec_source_validities(mmv_id,market,brand,model,version_label,generation_key,
     source_document_id,source_run_id,source_review_case_id,valid_from_my,checked_through_my,valid_until_my,section_scope,status,source_scope_sha256,applicability_evidence)
   VALUES(p.mmv_id,'BR','Ford',p.model,p.version,'FORD:'||p.model||':'||p.version||':'||p.model_year,
     d.id,r.id,v_case,p.model_year,p.model_year,p.model_year,'OEM_HTML_SPECIFIC','PENDING',v_sha,
     jsonb_build_object('productId',p.id,'htmlSource',mf->>'htmlUrl','documentContent',mf->>'identityEvidence','manifestRevision',mf->>'revision'))
     ON CONFLICT(mmv_id,source_document_id,section_scope,valid_from_my) DO NOTHING;
   SELECT id INTO v_policy FROM public.agent_spec_source_validities WHERE mmv_id=p.mmv_id AND source_document_id=d.id
     AND section_scope='OEM_HTML_SPECIFIC' AND valid_from_my=p.model_year;
   RETURN public.qa_s28b_classify_spec_source(v_policy);
 END IF;

 IF p_product_id IN (1240,1241) THEN
  SELECT * INTO p FROM public.products WHERE id=p_product_id AND is_active;
  SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
  IF p.mmv_id IS NULL OR p.brand<>'Jeep' OR p.model<>'Compass' OR p.model_year<>2027
    OR r.status IS DISTINCT FROM 'COMPLETED' OR r.run_mode IS DISTINCT FROM 'OFFICIAL_SPEC_SOURCE_BINDING'
    OR r.summary->>'sourceQualityGate' IS DISTINCT FROM 'S28B_JEEP_OFFICIAL_VERSION_V1'
    OR r.input->>'targetProductId' IS DISTINCT FROM p.id::text
    OR r.summary#>>'{snapshot,mmvId}' IS DISTINCT FROM p.mmv_id::text
    OR r.summary#>>'{snapshot,version}' IS DISTINCT FROM p.version
    OR r.summary#>>'{snapshot,modelYear}' IS DISTINCT FROM '2027'
    OR r.summary#>>'{snapshot,htmlUrl}' IS DISTINCT FROM 'https://www.jeep.com.br/compass.html'
    OR r.summary#>>'{snapshot,row,year}' IS DISTINCT FROM '2027'
    OR r.summary#>>'{snapshot,row,mvsCode}' IS DISTINCT FROM (CASE p.id WHEN 1240 THEN '6751LZ1' ELSE '675CJ01' END)
    OR r.input->>'pdfSha256' IS DISTINCT FROM (CASE p.id
      WHEN 1240 THEN 'cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c'
      ELSE '9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970' END)
    OR r.input->>'pdfUrl' IS DISTINCT FROM ('https://www.jeep.com.br/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/'||
      CASE p.id WHEN 1240 THEN 'blackhawk-hurricane-flex-my27.pdf' ELSE 'serie-s-mhev-my27.pdf' END)
    OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=2027)
  THEN RAISE EXCEPTION 'S27F_SOURCE_IDENTITY_NOT_VERIFIED'; END IF;
  v_sha:=r.input->>'pdfSha256';
  INSERT INTO public.agent_spec_documents(source_family_key,source_document_key,content_sha256,source_authority,
    source_url,original_filename,source_captured_at,import_agent_run_id)
  SELECT 'JEEP:COMPASS:MY2027:'||p.mmv_id::text,'JEEP:'||p.id::text||':'||v_sha,v_sha,'MANUFACTURER',
    r.input->>'pdfUrl',split_part(r.input->>'pdfUrl','ficha-tecnica/',2),r.completed_at,r.id
  WHERE NOT EXISTS(SELECT FROM public.agent_spec_documents WHERE content_sha256=v_sha AND source_url=r.input->>'pdfUrl');
  SELECT * INTO d FROM public.agent_spec_documents WHERE content_sha256=v_sha AND source_url=r.input->>'pdfUrl'
    ORDER BY created_at LIMIT 1;
  v_key:='s28b:spec-source:'||p.mmv_id::text||':2027:'||v_sha;
  INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,
    source_observed_at,status)
  VALUES(v_key,'SPEC_SOURCE_VALIDITY','AGENT_PLATFORM',d.id::text,v_sha,r.completed_at,'WAITING')
  ON CONFLICT(scope_key) DO NOTHING;
  SELECT id INTO v_case FROM public.agent_review_cases WHERE scope_key=v_key;
  INSERT INTO public.agent_spec_source_validities(mmv_id,market,brand,model,version_label,generation_key,
    source_document_id,source_run_id,source_review_case_id,valid_from_my,checked_through_my,valid_until_my,
    section_scope,status,source_scope_sha256,applicability_evidence)
  VALUES(p.mmv_id,'BR',p.brand,p.model,p.version,'JEEP:COMPASS:'||(r.summary#>>'{snapshot,mvs}')||':MY2027',
    d.id,r.id,v_case,2027,2027,2027,'OEM_HTML_SPECIFIC','PENDING',v_sha,
    jsonb_build_object('candidateBasis','OFFICIAL_PER_VERSION_PDF_AND_MY2027_VERSION_DATA',
      'htmlSource','https://www.jeep.com.br/compass.html','technicalSha256',r.summary#>>'{snapshot,technicalSha256}',
      'documentIdentity',r.summary->>'documentIdentity','documentYearEvidence','DADOS TÉCNICOS MODELO 2027',
      'versionScope',p.version,'productId',p.id,'partialExtractionOnly',true,'fullPdfOcr',false,'noAutomaticSourceApproval',true))
  ON CONFLICT(mmv_id,source_document_id,section_scope,valid_from_my) DO NOTHING;
  SELECT id INTO v_policy FROM public.agent_spec_source_validities WHERE mmv_id=p.mmv_id
    AND source_document_id=d.id AND section_scope='OEM_HTML_SPECIFIC' AND valid_from_my=2027;
  RETURN public.qa_s28b_classify_spec_source(v_policy);
 END IF;

 IF p_product_id<>1236 THEN RAISE EXCEPTION 'S27F_SOURCE_SCOPE_QA_ONLY';END IF;
 SELECT * INTO p FROM public.products WHERE id=p_product_id;
 SELECT * INTO r FROM public.agent_runs WHERE id=p_fusion_run_id;
 IF p.id IS NULL OR p.mmv_id IS NULL OR p.brand<>'Ford' OR p.model<>'Ranger' OR
   p.version<>'XLS 3.0 4x4 V6' OR p.model_year<>2027 OR
   r.status IS DISTINCT FROM 'COMPLETED' OR
   r.run_mode IS DISTINCT FROM 'SOURCE_FUSION_REVIEW_ONLY' OR
   r.summary->>'sourceQualityGate' IS DISTINCT FROM 'S27D_FORD_V1' OR
   r.summary->>'htmlEvidenceMode' IS DISTINCT FROM 'LIVE_HTML' OR
   r.input->>'targetProductId' IS DISTINCT FROM '1236' OR
   r.summary->>'proposalCount' IS DISTINCT FROM '107'
 THEN RAISE EXCEPTION 'S27F_SOURCE_IDENTITY_NOT_VERIFIED';END IF;
 v_corrob:=coalesce((r.summary->>'corroboratedCount')::integer,0);
 IF v_corrob<50 THEN RAISE EXCEPTION 'S27F_SOURCE_CORROBORATION_INSUFFICIENT'; END IF;
 v_sha:=r.input->>'pdfSha256';
 SELECT * INTO d FROM public.agent_spec_documents
 WHERE content_sha256=v_sha AND source_url=
 'https://www.ford.com.br/content/dam/Ford/website-assets/latam/br/nameplate/2025/nova-geracao-ranger/pdf/fbr-ranger-ficha-tecnica.pdf'
 ORDER BY created_at DESC LIMIT 1;
 IF d.id IS NULL THEN RAISE EXCEPTION 'S27F_SOURCE_PDF_NOT_VERIFIED';END IF;
 v_key:='s27f:source-validity:'||p.mmv_id::text||':EQUIPMENT_5_COL:2027';
 INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
  source_snapshot_fingerprint,source_observed_at,status)
 VALUES(v_key,'SPEC_SOURCE_VALIDITY','AGENT_PLATFORM',d.id::text,
  v_sha,r.completed_at,'WAITING')
 ON CONFLICT(scope_key) DO NOTHING;
 SELECT id INTO v_case FROM public.agent_review_cases WHERE scope_key=v_key;
 INSERT INTO public.agent_spec_source_validities(mmv_id,market,brand,model,
  version_label,generation_key,source_document_id,source_run_id,
  source_review_case_id,valid_from_my,checked_through_my,section_scope,status,
  source_scope_sha256,applicability_evidence)
 VALUES(p.mmv_id,'BR',p.brand,p.model,p.version,
  'FORD:RANGER:XLS_V6:SOURCE_BASELINE_2027',
  d.id,r.id,v_case,2027,2027,'EQUIPMENT_5_COL','PENDING',
  v_sha,pg_catalog.jsonb_build_object(
   'candidateBasis','MY2027_OFFICIAL_HTML_AND_OEM_5_COLUMN_MATRIX',
   'htmlSource',r.input->>'htmlUrl','mySpecificHtmlVerified',true,
   'corroboratedCount',v_corrob,'sourceClaims',107,
   'technicalSixColumnExcluded',true,
   'validFromMyInferredFromPdfPath',false,
   'versionScope',p.version,'noAutomaticSourceApproval',true))
 ON CONFLICT(mmv_id,source_document_id,section_scope,valid_from_my) DO NOTHING;
 SELECT id INTO v_policy FROM public.agent_spec_source_validities
 WHERE mmv_id=p.mmv_id AND source_document_id=d.id
 AND section_scope='EQUIPMENT_5_COL' AND valid_from_my=2027;
 RETURN pg_catalog.jsonb_build_object('status','STAGED','sourceValidityId',v_policy,
  'reviewCaseId',v_case,'sourceHash',v_sha,
  'proposedFromMy',2027,'checkedThroughMy',2027,'corroborated',v_corrob,
  'requiresSourceReview',true);
END;
$function$
;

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
        and (uf.finding_type<>'FIPE_MODEL_YEAR_CANDIDATE' or uf.subject->>'modelYear'=my::text)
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
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28b_classify_spec_source(p_source uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE v public.agent_spec_source_validities;c public.agent_review_cases;
 d public.agent_spec_documents;r public.agent_runs;p public.products;m public.catalog_mmvs;
 connector public.brand_connectors;manifest jsonb;mf jsonb;snapshot jsonb;classification text:='AMBIGUOUS';
 reason text:='CONTENT_NOT_VERIFIED';audit uuid;proof jsonb;prior jsonb;
BEGIN
 SELECT * INTO v FROM public.agent_spec_source_validities WHERE id=p_source FOR UPDATE;
 IF v.brand='Ford' AND v.section_scope='OEM_HTML_SPECIFIC' THEN
   SELECT * INTO c FROM public.agent_review_cases WHERE id=v.source_review_case_id FOR UPDATE;
   SELECT * INTO d FROM public.agent_spec_documents WHERE id=v.source_document_id;
   SELECT * INTO r FROM public.agent_runs WHERE id=v.source_run_id;
   SELECT * INTO p FROM public.products WHERE id::text=r.input->>'targetProductId' FOR SHARE;
   SELECT * INTO m FROM public.catalog_mmvs WHERE id=p.mmv_id FOR SHARE;
   mf:=public.qa_s28d_ford_document_manifest(p.model,p.version,p.model_year);
   IF EXISTS(SELECT FROM public.agent_spec_source_validity_decisions WHERE source_validity_id=v.id)
     THEN RETURN jsonb_build_object('status','REUSED_HUMAN_DECISION','sourceValidityId',v.id);END IF;
   prior:=v.applicability_evidence->'automaticClassification';
   IF prior->>'classification'='APPLICABLE' AND prior->>'sourceHash'=d.content_sha256
     AND prior->>'canonicalIdentity'=m.identity_key AND prior->>'modelYear'=p.model_year::text
     THEN RETURN prior||jsonb_build_object('status','REUSED_CLASSIFICATION','sourceValidityId',v.id);END IF;
   IF mf IS NULL OR v.status<>'PENDING' OR c.status NOT IN ('WAITING','POSTPONED')
     OR p.id IS NULL OR p.mmv_id<>v.mmv_id OR p.brand<>'Ford' OR p.model<>v.model OR p.version<>v.version_label
     OR m.status<>'ACTIVE' OR m.market<>'BR' OR m.official_version_label<>p.version OR m.model<>p.model
     OR d.source_authority<>'MANUFACTURER' OR d.source_url IS DISTINCT FROM mf->>'pdfUrl'
     OR d.content_sha256 IS DISTINCT FROM mf->>'pdfSha256' OR v.source_scope_sha256<>d.content_sha256
     OR c.source_snapshot_fingerprint<>d.content_sha256 OR r.status<>'COMPLETED'
     OR r.run_mode<>'OFFICIAL_SPEC_SOURCE_BINDING' OR r.summary#>'{snapshot,manifest}' IS DISTINCT FROM mf
     OR v.valid_from_my<>p.model_year OR v.checked_through_my<>p.model_year OR v.valid_until_my<>p.model_year
     OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=p.model_year)
     OR NOT EXISTS(SELECT FROM public.agent_source_snapshots snap WHERE snap.id::text=r.summary#>>'{snapshot,htmlSnapshotId}'
       AND snap.source_url=mf->>'htmlUrl' AND snap.content_sha256=r.summary#>>'{snapshot,htmlSha256}'
       AND snap.brand='Ford' AND snap.market='BR' AND snap.http_status=200)
     OR NOT EXISTS(SELECT FROM public.brand_connectors b JOIN public.brand_connector_targets t ON t.id=b.target_id
       WHERE t.brand='Ford' AND t.market='BR' AND t.enabled AND b.status='ACTIVE' AND 'ford.com.br'=ANY(b.allowed_domains))
   THEN RAISE EXCEPTION 'FORD_SPEC_SOURCE_PROOF_REQUIRED';END IF;
   proof:=jsonb_build_object('classification','APPLICABLE','reasonCode','OFFICIAL_DOCUMENT_BODY_COLUMN_AND_EXPLICIT_WEB_MY_MATCH',
     'classifierVersion','FORD_VERIFIED_DOCUMENT_V1','agent','SPEC_INTELLIGENCE','humanDecision',false,
     'sourceHash',d.content_sha256,'sourceUrl',d.source_url,'sourceDocumentId',d.id,'sourceRunId',r.id,
     'canonicalIdentity',m.identity_key,'modelYear',p.model_year,'content',mf->>'identityEvidence','at',now());
   UPDATE public.agent_review_cases SET status='APPROVED',revision=revision+1,updated_at=now() WHERE id=c.id;
   UPDATE public.agent_spec_source_validities SET status='VERIFIED',applicability_evidence=applicability_evidence||
     jsonb_build_object('automaticClassification',proof,'requiresHumanReview',false),updated_at=now() WHERE id=v.id;
   RETURN proof||jsonb_build_object('status','CLASSIFIED','sourceValidityId',v.id,'requiresSourceReview',false);
 END IF;

 IF v.id IS NULL OR v.brand<>'Jeep' OR v.market<>'BR' OR v.section_scope<>'OEM_HTML_SPECIFIC'
 THEN RAISE EXCEPTION 'SPEC_SOURCE_CLASSIFICATION_SCOPE_INVALID';END IF;
 SELECT * INTO c FROM public.agent_review_cases WHERE id=v.source_review_case_id FOR UPDATE;
 SELECT * INTO d FROM public.agent_spec_documents WHERE id=v.source_document_id;
 SELECT * INTO r FROM public.agent_runs WHERE id=v.source_run_id;
 SELECT * INTO p FROM public.products WHERE id::text=r.input->>'targetProductId' FOR SHARE;
 SELECT * INTO m FROM public.catalog_mmvs WHERE id=p.mmv_id FOR SHARE;
 SELECT b.* INTO connector FROM public.brand_connectors b
   JOIN public.brand_connector_targets t ON t.id=b.target_id
   WHERE t.brand='Jeep' AND t.market='BR' AND t.enabled AND b.status='ACTIVE'
   ORDER BY b.version DESC LIMIT 1;
 -- Never replace a real operator decision or silently reclassify a terminal scope.
 IF EXISTS(SELECT FROM public.agent_spec_source_validity_decisions WHERE source_validity_id=v.id)
 THEN RETURN jsonb_build_object('status','REUSED_HUMAN_DECISION','sourceValidityId',v.id);END IF;
 prior:=v.applicability_evidence->'automaticClassification';
 IF prior IS NOT NULL AND prior->>'sourceHash'=d.content_sha256
   AND prior->>'classifierVersion'='S28B-SOURCE.2'
   AND prior->>'connectorFingerprint'=connector.fingerprint
   AND prior->>'canonicalIdentity'=m.identity_key AND prior->>'productVersion'=p.version
   AND prior->>'modelYear'=p.model_year::text
 THEN RETURN prior||jsonb_build_object('status','REUSED_CLASSIFICATION','sourceValidityId',v.id);END IF;
 IF v.status<>'PENDING' OR c.status NOT IN ('WAITING','POSTPONED')
 THEN RAISE EXCEPTION 'SPEC_SOURCE_CLASSIFICATION_STALE';END IF;
 snapshot:=r.summary->'snapshot';
 manifest:=CASE d.content_sha256
 WHEN 'cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c' THEN
  '{"version":"BLACKHAWK HURRICANE FLEX 2027","modelYear":2027,"mvs":"6751LZ1","propulsion":"ICE","powertrain":"HURRICANE FLEX","generationKey":"JEEP:COMPASS:6751LZ1:MY2027","page":1,"identityExcerpt":"JEEP COMPASS BLACKHAWK 2.0T FLEX HURRICANE","yearExcerpt":"DADOS TÉCNICOS MODELO 2027","technicalExcerpt":"HURRICANE 2.0 TURBO FLEX; 9 MARCHAS AUTOMÁTICO; 272 cv; 400 Nm; 4X4","method":"REUSED_RENDERED_PDF_CONTENT_BY_SHA256"}'::jsonb
 WHEN '9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970' THEN
  '{"version":"SERIE S MHEV 2027","modelYear":2027,"mvs":"675CJ01","propulsion":"MHEV","powertrain":"MHEV","generationKey":"JEEP:COMPASS:675CJ01:MY2027","page":1,"identityExcerpt":"JEEP COMPASS SÉRIE S MHEV","yearExcerpt":"DADOS TÉCNICOS MODELO 2027","technicalExcerpt":"TURBO FLEX MHEV; 6 MARCHAS AUTOMÁTICO; 176 cv; 270 Nm; 4X2","method":"REUSED_RENDERED_PDF_CONTENT_BY_SHA256"}'::jsonb
 ELSE null END;
 IF d.id IS NULL OR c.id IS NULL OR p.id IS NULL OR m.id IS NULL OR connector.id IS NULL
   OR p.id NOT IN (1240,1241) OR NOT p.is_active OR m.status<>'ACTIVE' OR m.market<>'BR'
   OR p.mmv_id<>v.mmv_id OR p.brand<>v.brand OR p.model<>v.model OR p.version<>v.version_label
   OR p.brand<>m.brand OR p.model<>m.model OR p.version<>m.official_version_label
   OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=m.id AND y.model_year=p.model_year)
   OR r.status IS DISTINCT FROM 'COMPLETED' OR r.run_mode IS DISTINCT FROM 'OFFICIAL_SPEC_SOURCE_BINDING'
   OR c.case_kind<>'SPEC_SOURCE_VALIDITY' OR c.source_ref<>d.id::text
   OR c.source_snapshot_fingerprint<>d.content_sha256 OR v.source_scope_sha256<>d.content_sha256
   OR r.input->>'pdfSha256' IS DISTINCT FROM d.content_sha256 OR r.input->>'pdfUrl' IS DISTINCT FROM d.source_url
   OR snapshot->>'pdfSha256' IS DISTINCT FROM d.content_sha256 OR snapshot->>'pdfUrl' IS DISTINCT FROM d.source_url
 THEN reason:='IDENTITY_OR_CAPTURE_NOT_VERIFIED';
 ELSIF d.source_authority<>'MANUFACTURER' OR d.source_url NOT LIKE 'https://www.jeep.com.br/content/dam/jeep/%'
   OR snapshot->>'htmlUrl' IS DISTINCT FROM 'https://www.jeep.com.br/compass.html'
   OR NOT ('jeep.com.br'=ANY(connector.allowed_domains))
   OR NOT EXISTS(SELECT FROM jsonb_array_elements(connector.source_entries) e
     WHERE e->>'url'=snapshot->>'htmlUrl' AND e->>'type'='MODEL_PAGE')
 THEN classification:='INCOMPATIBLE';reason:='OFFICIAL_ORIGIN_NOT_QUALIFIED';
 ELSIF manifest IS NULL THEN reason:='PDF_CONTENT_HASH_NOT_RECOGNIZED';
 ELSIF manifest->>'version' IS DISTINCT FROM p.version OR manifest->>'modelYear' IS DISTINCT FROM p.model_year::text
   OR manifest->>'propulsion' IS DISTINCT FROM m.propulsion OR manifest->>'powertrain' IS DISTINCT FROM m.powertrain_label
   OR manifest->>'generationKey' IS DISTINCT FROM v.generation_key
 THEN classification:='INCOMPATIBLE';reason:='DOCUMENT_CONTENT_DIFFERS_FROM_CANONICAL_SCOPE';
 ELSIF snapshot->>'mmvId' IS DISTINCT FROM p.mmv_id::text OR snapshot->>'version' IS DISTINCT FROM p.version
   OR snapshot->>'modelYear' IS DISTINCT FROM manifest->>'modelYear'
   OR snapshot->>'mvs' IS DISTINCT FROM manifest->>'mvs'
   OR snapshot#>>'{row,mvsCode}' IS DISTINCT FROM manifest->>'mvs'
   OR snapshot#>>'{row,year}' IS DISTINCT FROM manifest->>'modelYear'
   OR snapshot->>'pdfUrl' IS DISTINCT FROM ('https://www.jeep.com.br'||(snapshot#>>'{row,sheetDownloadFile}'))
   OR v.valid_from_my<>p.model_year OR v.checked_through_my<>p.model_year OR v.valid_until_my IS DISTINCT FROM p.model_year
 THEN reason:='OFFICIAL_VERSION_GENERATION_OR_MY_CONFLICT';
 ELSE classification:='APPLICABLE';reason:='OFFICIAL_PDF_CONTENT_CANONICAL_AND_VERSION_DATA_MATCH';END IF;
 audit:=md5(jsonb_build_array('S28B-SOURCE.2',v.id,d.content_sha256,c.revision,connector.fingerprint,m.identity_key,p.model_year)::text)::uuid;
 proof:=jsonb_build_object('classification',classification,'reasonCode',reason,'classifierVersion','S28B-SOURCE.2',
   'agent','SPEC_INTELLIGENCE','sourceHash',d.content_sha256,'sourceDocumentId',d.id,'sourceRunId',r.id,
   'sourceUrl',d.source_url,'connectorId',connector.id,'connectorFingerprint',connector.fingerprint,
   'canonicalIdentity',m.identity_key,'productVersion',p.version,'productId',p.id,'modelYear',p.model_year,
   'content',manifest,'auditRunId',audit,'decidedAt',clock_timestamp(),
   'generationEvidence','OEM MVS and powertrain exact match; no cross-year or cross-generation carryover');
 INSERT INTO public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
   started_at,completed_at,input,summary,config_snapshot)
 VALUES(audit,'SPEC_INTELLIGENCE','COMPLETED','BR','Jeep','deterministic','AUTOMATIC_SOURCE_APPLICABILITY','S28B-SOURCE.2',
   now(),now(),jsonb_build_object('sourceValidityId',v.id,'sourceDocumentId',d.id,'productId',p.id),
   proof||jsonb_build_object('aiCalls',0,'estimatedCostUsd',0,'humanDecision',false),
   '{"qaOnly":true,"maximumUsd":0,"maximumProviderCalls":0}') ON CONFLICT(id) DO NOTHING;
 -- Historical cases remain auditable; only ambiguous cases remain actionable in Reviews.
 IF classification<>'AMBIGUOUS' THEN
   UPDATE public.agent_review_cases SET status=CASE WHEN classification='APPLICABLE' THEN 'APPROVED' ELSE 'REJECTED' END,
     revision=revision+1,updated_at=now() WHERE id=c.id;
 END IF;
 UPDATE public.agent_spec_source_validities SET
   status=CASE classification WHEN 'APPLICABLE' THEN 'VERIFIED' WHEN 'INCOMPATIBLE' THEN 'REVOKED' ELSE 'PENDING' END,
   applicability_evidence=(applicability_evidence-'noAutomaticSourceApproval')||
     jsonb_build_object('automaticClassification',proof,'requiresHumanReview',classification='AMBIGUOUS'),updated_at=now()
 WHERE id=v.id;
 RETURN proof||jsonb_build_object('status','CLASSIFIED','sourceValidityId',v.id,'requiresSourceReview',classification='AMBIGUOUS');
END $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28b_spec_source_entry_valid(e jsonb, approved boolean DEFAULT true)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path TO '' AS $function$
BEGIN
 IF (e->>'wire')::jsonb->>'brand'='Ford' THEN
  RETURN coalesce(e->>'agent'='SPEC_INTELLIGENCE' AND e->>'hash'=encode(sha256(convert_to(e->>'wire','UTF8')),'hex')
 AND (e->>'wire')::jsonb->>'kind'='SPEC_SOURCE_FIRST' AND (e->>'wire')::jsonb->>'maximumUsd'='0'
 AND (e->>'wire')::jsonb->>'maximumProviderCalls'='0' AND (e->>'wire')::jsonb->'target'=e->'target'
 AND (e->>'wire')::jsonb->>'extractionRevision'='FORD_VERIFIED_DOCUMENT_V1'
 AND EXISTS(SELECT FROM public.products pr JOIN public.catalog_mmv_model_years y ON y.mmv_id=pr.mmv_id AND y.model_year=pr.model_year
   JOIN public.agent_spec_source_validities v ON v.mmv_id=pr.mmv_id AND v.version_label=pr.version AND v.valid_from_my=pr.model_year
   JOIN public.agent_spec_documents d ON d.id=v.source_document_id
   JOIN public.agent_review_cases c ON c.id=v.source_review_case_id
   JOIN public.agent_runs r ON r.id=v.source_run_id
   WHERE pr.brand='Ford' AND pr.is_active AND pr.id::text=e#>>'{target,productId}' AND pr.mmv_id::text=e->>'mmvId'
     AND pr.mmv_id::text=e#>>'{target,mmvId}' AND pr.model=e#>>'{target,model}' AND pr.version=e#>>'{target,version}'
     AND pr.model_year::text=e#>>'{target,modelYear}' AND v.id::text=(e->>'wire')::jsonb->>'sourceValidityId'
     AND v.status='VERIFIED' AND c.status='APPROVED' AND v.valid_until_my=pr.model_year AND v.checked_through_my=pr.model_year
     AND v.applicability_evidence#>>'{automaticClassification,classification}'='APPLICABLE'
     AND r.run_mode='OFFICIAL_SPEC_SOURCE_BINDING' AND r.status='COMPLETED'
     AND r.id::text=(e->>'wire')::jsonb->>'sourceRunId'
     AND r.summary#>'{snapshot,manifest}'=public.qa_s28d_ford_document_manifest(pr.model,pr.version,pr.model_year)
     AND v.brand='Ford' AND v.market='BR' AND v.model=pr.model AND v.section_scope='OEM_HTML_SPECIFIC'
     AND d.source_url=(r.summary#>'{snapshot,manifest}')->>'pdfUrl' AND c.source_snapshot_fingerprint=d.content_sha256
     AND d.content_sha256=(r.summary#>'{snapshot,manifest}')->>'pdfSha256'
     AND d.content_sha256=(e->>'wire')::jsonb->>'pdfSha256' AND d.content_sha256=v.source_scope_sha256
     AND r.summary#>>'{snapshot,technicalSha256}'=(e->>'wire')::jsonb->>'technicalSha256'
     AND r.summary#>'{snapshot,manifest}'=(e->>'wire')::jsonb->'manifest'
 ),false);
 END IF;
 RETURN coalesce(e->>'agent'='SPEC_INTELLIGENCE'
  AND e->>'hash'=encode(sha256(convert_to(e->>'wire','UTF8')),'hex')
  AND (e->>'wire')::jsonb->>'kind'='SPEC_SOURCE_FIRST'
  AND (e->>'wire')::jsonb->>'maximumUsd'='0' AND (e->>'wire')::jsonb->>'maximumProviderCalls'='0'
  AND (e->>'wire')::jsonb->'target'=e->'target'
  AND (NOT ((e->>'wire')::jsonb ? 'extractionRevision') OR ((e->>'wire')::jsonb->>'extractionRevision'='JEEP_RASTER_V1'
    AND (e->>'wire')::jsonb->>'rasterClaimsHash'=public.qa_s28b_jeep_raster_manifest((e#>>'{target,productId}')::integer)->>'hash'))
  AND EXISTS(SELECT FROM public.agent_spec_source_validities v
    JOIN public.agent_review_cases c ON c.id=v.source_review_case_id
    JOIN public.agent_spec_documents d ON d.id=v.source_document_id
    JOIN public.agent_runs r ON r.id=v.source_run_id
    JOIN public.products pr ON pr.mmv_id=v.mmv_id AND pr.model_year=2027 AND pr.is_active
    JOIN public.catalog_mmv_model_years y ON y.mmv_id=pr.mmv_id AND y.model_year=pr.model_year
    WHERE pr.id IN (1240,1241) AND v.id::text=(e->>'wire')::jsonb->>'sourceValidityId'
      AND e->>'mmvId'=v.mmv_id::text AND pr.id::text=e#>>'{target,productId}'
      AND e#>>'{target,mmvId}'=v.mmv_id::text AND e#>>'{target,modelYear}'='2027'
      AND e#>>'{target,model}'=pr.model AND e#>>'{target,version}'=pr.version
      AND pr.brand='Jeep' AND v.brand=pr.brand AND v.model=pr.model AND v.version_label=pr.version
      AND v.section_scope='OEM_HTML_SPECIFIC' AND v.valid_from_my=2027 AND v.checked_through_my=2027 AND v.valid_until_my=2027
      AND d.content_sha256=v.source_scope_sha256 AND c.source_snapshot_fingerprint=d.content_sha256
      AND c.case_kind='SPEC_SOURCE_VALIDITY' AND c.source_ref=d.id::text
      AND r.status='COMPLETED' AND r.run_mode='OFFICIAL_SPEC_SOURCE_BINDING'
      AND r.id::text=(e->>'wire')::jsonb->>'sourceRunId'
      AND r.input->>'pdfSha256'=d.content_sha256 AND r.input->>'pdfUrl'=d.source_url
      AND (e->>'wire')::jsonb->>'pdfSha256'=d.content_sha256
      AND (e->>'wire')::jsonb->>'technicalSha256'=r.summary#>>'{snapshot,technicalSha256}'
      AND ((v.status='VERIFIED' AND c.status='APPROVED') OR
        (NOT approved AND v.status='PENDING' AND c.status IN ('WAITING','POSTPONED')))
  ),false);
END $function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_materialize_work(p_expected bigint, p_candidates jsonb, p_actor uuid, p_simulate boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.qa_execution_policy_revisions; settings jsonb; candidate jsonb;
  scope jsonb; job public.agent_jobs; receipt jsonb; metadata jsonb;
  outcomes jsonb:='[]'; result text; mmv uuid; proposal_key text; job_id uuid;
  attempts int; max_attempts int; backoff_ms bigint; stage text; pilot boolean; batch boolean; frozen_entry jsonb;
begin
  -- Same serialization point as the gate and 28A policy/admission RPCs.
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  settings:=p.profiles->'brandPlanner';
  if p_simulate is null or settings is null or jsonb_typeof(p_candidates) is distinct from 'array'
    or not coalesce((settings->>'maxBatchSize') ~ '^[1-9][0-9]?$',false)
    or (settings->>'maxBatchSize')::int > 20
    or jsonb_array_length(p_candidates) not between 1 and (settings->>'maxBatchSize')::int
  then raise exception 'PLANNER_BATCH_INVALID'; end if;
  batch:=public.qa_s28_fipe_batch_ready(p);
  pilot:=public.qa_s28_fipe_pilot_current(p) or batch;
  if not p_simulate and (p.mode not in ('SUPERVISED','AUTONOMOUS') or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' not in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE')
      or (case when p_candidates#>>'{0,agent}'='SPEC_INTELLIGENCE' then
        not (batch and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
          where e->>'agent'='SPEC_INTELLIGENCE' and e->'target'=p_candidates#>'{0,target}'
            and public.qa_s28b_spec_source_entry_valid(e,true)))
        when batch then not public.qa_s28_fipe_batch_contains(p,
        p_candidates#>>'{0,target,mmvId}',p_candidates#>>'{0,evidenceVersion}')
        else p_candidates#>>'{0,target,mmvId}' is distinct from p.profiles#>>'{fipePilot,mmvId}'
          or p_candidates#>>'{0,evidenceVersion}' is distinct from p.profiles#>>'{fipePilot,evidenceVersion}' end)
    then raise exception 'PLANNER_MATERIALIZATION_DISABLED'; end if;
  end if;
  -- Prevent phantoms from legacy enqueue, catalog writes and append-only review decisions.
  -- NOWAIT leaves dispatcher claim locks and operator review transactions in control.
  lock table public.catalog_mmvs,public.catalog_mmv_model_years,
    public.catalog_mmv_fipe_mappings,public.agent_fipe_mapping_candidates,
    public.agent_fipe_model_year_candidates,public.agent_fipe_valuation_history,
    public.agent_findings,public.agent_reviews,public.agent_review_cases,public.agent_decision_events,
    public.agent_runs,public.products,public.agent_spec_source_validities,
    public.vw_current_product_public_prices in share mode nowait;
  lock table public.agent_jobs in share row exclusive mode nowait;

  for candidate in select value from jsonb_array_elements(p_candidates) loop
    stage:=candidate->>'agent';
    -- New discovery only. Already materialized work is never held by brand backlog.
    if stage in ('WATCHER','BRAND_CONNECTOR') and candidate->>'discoveryCycle'='true'
      and exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b
        where b->>'key'=upper(btrim(candidate->>'brand'))
          and (b->>'pending')::int+(b->>'reviews')::int>=20) then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('outcome','BRAND_DISCOVERY_BACKPRESSURE','writes',false));
      continue;
    end if;
    if not coalesce(stage in ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY',
      'PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE'),false)
      or candidate->>'market' is distinct from 'BR'
      or candidate->>'state' is distinct from 'READY'
      or nullif(btrim(candidate->>'reason'),'') is null
      or not coalesce(candidate->>'priority' in ('P0','P1','P2','P3'),false)
      or not coalesce(candidate->>'idempotencyKey' ~ '^[a-f0-9]{64}$',false)
      or not coalesce(candidate->>'evidenceVersion' ~ '^[a-f0-9]{32}$',false)
      or candidate->'dependsOnJobIds' is distinct from '[]'
      or candidate->'dependsOnPlanKeys' is distinct from '[]'
    then raise exception 'PLANNER_PROPOSAL_INVALID'; end if;
    if not pilot and public.qa_s28_brand_policy_reason(p,candidate->>'brand',stage,
      stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR') and candidate->>'provider' is distinct from 'source-first')
        <> 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('proposalKey',candidate->>'idempotencyKey','writes',false,
        'outcome',public.qa_s28_brand_policy_reason(p,candidate->>'brand',stage,
          stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR') and candidate->>'provider' is distinct from 'source-first')));
      continue;
    end if;
    if not public.qa_s28_agent_enabled(p.profiles,stage) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    -- The eight agentControls switches own admission; enabledStages is legacy planning metadata.



    if stage='SPEC_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target';
      proposal_key:=CASE WHEN (frozen_entry->>'wire')::jsonb->>'extractionRevision'='JEEP_RASTER_V1' THEN md5(jsonb_build_array(stage,scope->'brand',scope->'target',(frozen_entry->>'wire')::jsonb->>'technicalSha256',(frozen_entry->>'wire')::jsonb->>'pdfSha256','JEEP_RASTER_V1')::text) ELSE md5(jsonb_build_array(stage,scope->'brand',scope->'target',(frozen_entry->>'wire')::jsonb->>'technicalSha256',(frozen_entry->>'wire')::jsonb->>'pdfSha256')::text) END;
      select * into job from public.agent_jobs where job_type=stage and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion'
          or not public.qa_s28b_spec_source_entry_valid(frozen_entry,true) then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,SPEC_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' AND (frozen_entry->>'wire')::jsonb->>'extractionRevision'='JEEP_RASTER_V1'
          AND NOT EXISTS(SELECT FROM public.agent_spend_reservations sr WHERE sr.job_id=job.id)
          AND EXISTS(SELECT FROM public.agent_runs ar WHERE ar.id=job.id AND ar.status='COMPLETED'
            AND ar.run_mode='OFFICIAL_RASTER_SPEC_DOCUMENT'
            AND ar.summary->>'claimsHash'=(frozen_entry->>'wire')::jsonb->>'rasterClaimsHash'
            AND ar.summary->'rasterClaims'=public.qa_s28b_jeep_raster_manifest((scope#>>'{target,productId}')::integer)->'claims'
            AND ar.input->>'pdfSha256'=(frozen_entry->>'wire')::jsonb->>'pdfSha256')
          THEN 'RECOVER_PERSISTED_RESULT'
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status in ('UNKNOWN','PENDING') and q.job_type=stage and q.input#>>'{s28Planner,target,productId}'=scope#>>'{target,productId}')
          then 'PRIOR_SPEC_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result='RECOVER_PERSISTED_RESULT' then
        UPDATE public.agent_jobs SET status='QUEUED',run_id=job.id,claimed_at=null,completed_at=null,error=null,updated_at=now(),
          input=input||jsonb_build_object('s28Planner',(input->'s28Planner')||jsonb_build_object(
            'policyRevision',p.version,'batchApproval',p.profiles#>>'{fipePilot,approval}','evidenceVersion',scope->>'evidenceVersion',
            'canonicalRecovery',true,'priorFailures',coalesce(input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('error',job.error,'completedAt',job.completed_at,'runId',job.id,
                'diagnosis','SQLSTATE_42501_REDUNDANT_FINANCIAL_ROW_LOCK'))))
          WHERE id=job.id AND status='FAILED' RETURNING id INTO job_id;
      end if;
      if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,'target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,'batchApproval',p.profiles#>>'{fipePilot,approval}',
          'priority',candidate->>'priority','attempts',1,'actorId',p_actor,'reason','SPEC_SOURCE_FIRST_ZERO_PROVIDER');
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),jsonb_build_object('provider','source-first','mmvId',scope#>>'{target,mmvId}',
          'specSourceFirst',true,'specSourceValidityId',(frozen_entry->>'wire')::jsonb->>'sourceValidityId',
          'expectedRequestHash',frozen_entry->>'hash','frozenSpec',jsonb_build_object('wire',frozen_entry->>'wire'),'s28Planner',metadata),p_actor)
        returning id into job_id;
      end if;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('jobId',job_id,'outcome',result));
      continue;
    end if;

    if stage='PRICE_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target'
          and value->>'evidenceVersion'=candidate->>'evidenceVersion';
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion',frozen_entry->>'hash')::text);
      select * into job from public.agent_jobs where job_type=stage
        and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion' or frozen_entry is null then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,PRICE_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' and job.run_id is null
          and job.input->>'provider'='source-first'
          and job.input#>>'{s28Planner,attempts}'='1'
          and settings#>>'{limitsByStage,PRICE_INTELLIGENCE,maxAttempts}'='2'
          and job.error->>'code' in ('PRICE_UNEXPECTED_ERROR','COST_POLICY_NOT_ACTIVE')
          and job.error#>>'{diagnostic,stage}'='SETUP'
          and job.error#>>'{diagnostic,sendState}'='NOT_STARTED'
          and job.error#>>'{diagnostic,resultState}'='NOT_PERSISTED'
          and not (job.input ? 'priceRecoveryBundle')
          and not exists(select from public.agent_spend_reservations r where r.job_id=job.id)
          and not exists(select from public.qa_openai_send_decisions d where d.job_id=job.id and d.result='ALLOWED')
          and not exists(select from public.agent_runs r where r.input->>'jobId'=job.id::text)
          then case when p_simulate then 'WOULD_RECOVER' else 'SAFE_CONTEXT_RECOVERY' end
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status='UNKNOWN' and q.input#>>'{frozenPrice,productId}'=scope#>>'{target,productId}') then 'PRIOR_PRICE_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result in ('MATERIALIZED','SAFE_CONTEXT_RECOVERY') then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'target',scope->'target','evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'batchApproval',p.profiles#>>'{fipePilot,approval}','priority',candidate->>'priority',
          'attempts',coalesce((job.input#>>'{s28Planner,attempts}')::int,0)+1,'actorId',p_actor,'reason','PRICE_SOURCE_FIRST_ZERO_PROVIDER');
        if result='SAFE_CONTEXT_RECOVERY' then
          metadata:=metadata||jsonb_build_object('priorFailures',
            coalesce(job.input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('approval',job.input#>>'{s28Planner,batchApproval}',
                'completedAt',job.completed_at,'error',job.error,'runId',job.run_id)));
          update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
            updated_at=now(),input=jsonb_set(jsonb_set(input,'{s28Planner}',metadata),
              '{frozenPrice}',input->'frozenPrice'||jsonb_build_object('policyRevision',p.version))
            where id=job.id and status='FAILED' returning id into strict job_id;
          result:='MATERIALIZED';
        else
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),
          jsonb_build_object('provider','source-first','mmvId',scope#>>'{target,mmvId}',
            'expectedRequestHash',frozen_entry->>'hash','persistFindings',true,'s28Planner',metadata,
            'frozenPrice',(scope->'target')||jsonb_build_object('wire',frozen_entry->>'wire','policyRevision',p.version,
              'evidenceVersion',scope->>'evidenceVersion')),p_actor) returning id into job_id;
        end if;
      end if;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('jobId',job_id,'outcome',result));
      continue;
    end if;
    if stage='PRODUCT_YEAR' then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion')::text);
      select * into job from public.agent_jobs where job_type=stage
        and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case
        when scope is null or candidate->'target' is distinct from scope->'target'
          or candidate->>'brand' is distinct from scope->>'brand'
          or candidate->>'evidenceVersion' is distinct from scope->>'evidenceVersion' then 'STALE_EVIDENCE'
        when scope->>'eligibility' is distinct from 'true' then scope->>'reason'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' and job.run_id is null
          and job.input#>>'{s28Planner,attempts}'='1'
          and settings#>>'{limitsByStage,PRODUCT_YEAR,maxAttempts}'='2'
          and job.error#>>'{diagnostic,stage}'='SOURCE_RESEARCH'
          and job.error#>>'{diagnostic,sendState}'='NOT_STARTED'
          and job.error#>>'{diagnostic,resultState}'='NOT_PERSISTED'
          and job.error->>'code' in ('AGENT_UNEXPECTED_ERROR','MODEL_YEAR_CONTEXT_PERMISSION_DENIED')
          and not (job.input ? 'agentRecoveryBundle')
          and not exists(select from public.agent_spend_reservations r where r.job_id=job.id)
          and not exists(select from public.qa_openai_send_decisions d where d.job_id=job.id and d.result='ALLOWED')
          then 'SAFE_CONTEXT_RECOVERY'
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_jobs a where a.job_type=stage and a.market='BR'
          and a.status in ('RUNNING','QUEUED') and a.input->>'mmvId'=scope#>>'{target,mmvId}') then 'ALREADY_ACTIVE'
        when coalesce((settings#>>'{limitsByStage,PRODUCT_YEAR,maximumExposureUsd}')::numeric,-1)<>0
          or settings#>>'{limitsByStage,PRODUCT_YEAR,maxAttempts}' not in ('1','2')
          then 'LIMITS_NOT_CONFIGURED'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result in ('MATERIALIZED','SAFE_CONTEXT_RECOVERY') then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'idempotencyKey',candidate->>'idempotencyKey','target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'priority',candidate->>'priority','reason','MY_REUSE_EXISTING_EVIDENCE','attempts',coalesce((job.input#>>'{s28Planner,attempts}')::int,0)+1,'actorId',p_actor);
        if batch then metadata:=metadata||jsonb_build_object('batchApproval',p.profiles#>>'{fipePilot,approval}'); end if;
        if result='SAFE_CONTEXT_RECOVERY' then
          metadata:=metadata||jsonb_build_object('priorFailures',
            coalesce(job.input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('approval',job.input#>>'{s28Planner,batchApproval}',
                'completedAt',job.completed_at,'error',job.error,'runId',job.run_id)));
          update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
            updated_at=now(),input=jsonb_set(input,'{s28Planner}',metadata)
            where id=job.id and status='FAILED' returning id into strict job_id;
          result:='MATERIALIZED';
        else
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),
          jsonb_build_object('mmvId',scope#>>'{target,mmvId}','provider','reused-evidence','s28Planner',metadata),p_actor)
        returning id into job_id;
        end if;
      end if;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('proposalKey',candidate->>'idempotencyKey',
        'jobId',job_id,'outcome',result));
      continue;
    end if;

    if stage<>'FIPE_DISCOVERY' then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',
        (candidate->>'handoffRef')::uuid);
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',scope->'evidenceVersion')::text);
      job_id:=null;
      if stage='PRICE_INTELLIGENCE' and p.mode='SUPERVISED' and not p.paused
        and scope->>'eligibility'='true' and scope->>'evidenceVersion'=candidate->>'evidenceVersion'
      then
        -- Reuse a permit already issued through 28A, for this exact product and MY.
        select j.id into job_id
        from public.qa_supervised_price_permits pp join public.agent_jobs j on j.id=pp.job_id
        where pp.policy_version=p.version and j.job_type=stage and j.market='BR'
          and upper(btrim(j.brand))=scope->>'brand' and j.status in ('QUEUED','RUNNING')
          and j.input->>'provider'='compact-match' and j.input->>'supervisedPrice'='true'
          and j.input->>'expectedRequestHash' ~ '^[a-f0-9]{64}$'
          and j.input#>'{s28Planner,target}'=scope->'target'
        order by j.id limit 1;
      end if;
      result:=case when scope is null or scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion'
        then 'STALE_EVIDENCE'
        when job_id is not null then 'EXISTING_PRICE_PERMIT_HANDOFF'
        when exists(select 1 from public.agent_jobs j where j.job_type=stage and j.market='BR'
          and upper(btrim(j.brand))=scope->>'brand'
          and j.input#>>'{s28Planner,scopeKey}'=proposal_key and j.status='COMPLETED')
        then 'ALREADY_COMPLETED'
        when exists(select 1 from public.agent_jobs j where j.job_type=stage and j.market='BR'
          and upper(btrim(j.brand))=scope->>'brand' and j.status in ('QUEUED','RUNNING')
          and (j.input#>>'{s28Planner,target,mmvId}' is null
            or j.input#>'{s28Planner,target}'=scope->'target'))
        then 'ALREADY_ACTIVE'
        else scope->>'reason' end;
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object(
        'proposalKey',candidate->>'idempotencyKey','jobId',job_id,'outcome',result,'writes',false));
      continue;
    end if;
    if not coalesce(candidate#>>'{target,mmvId}' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',false)
    then raise exception 'PLANNER_PROPOSAL_INVALID'; end if;
    mmv:=(candidate#>>'{target,mmvId}')::uuid;
    scope:=public.qa_s28b_fipe_proposal(mmv);
    -- Derive the uniqueness key independently of the client correlation hash.
    proposal_key:=md5('s28b:BR:FIPE_DISCOVERY:'||mmv::text||':'||(scope->>'evidenceVersion'));
    job_id:=null;
    select * into job from public.agent_jobs
      where job_type='FIPE_DISCOVERY' and input->'s28Planner'->>'scopeKey'=proposal_key;
    if scope is null or candidate->'target' is distinct from scope->'target'
      or candidate->>'brand' is distinct from regexp_replace(upper(btrim(scope->>'brand')),'\s+',' ','g')
      or candidate->>'evidenceVersion' is distinct from scope->>'evidenceVersion'
    then result:='STALE_EVIDENCE';
    elsif nullif(btrim(scope#>>'{target,model}'),'') is null
      or nullif(btrim(scope#>>'{target,version}'),'') is null
    then result:='CANONICAL_IDENTITY_INCOMPLETE';
    elsif (scope->>'reviewBlocked')::boolean or scope->>'eligibility'<>'ELIGIBLE' then
      result:='DEPENDENCY_OR_REVIEW_BLOCKED';
    elsif job.status='COMPLETED' then result:='ALREADY_COMPLETED'; job_id:=job.id;
    elsif exists(select 1 from public.agent_jobs j
      where j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.status in ('QUEUED','RUNNING')
      and (j.input->>'mmvId'=mmv::text or (j.input->>'mmvId' is null
        and lower(btrim(j.brand))=lower(btrim(scope->>'brand')))))
    then result:='ALREADY_ACTIVE'; job_id:=job.id;
    elsif exists(select 1 from public.agent_jobs j
      where j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.status='COMPLETED'
      and j.input->>'mmvId'=mmv::text and j.completed_at>now()-interval '30 days')
    then result:='RECENT_EVIDENCE';
    else
      max_attempts:=(settings#>>'{limitsByStage,FIPE_DISCOVERY,maxAttempts}')::int;
      backoff_ms:=(settings#>>'{limitsByStage,FIPE_DISCOVERY,retryDelayMs}')::bigint;
      attempts:=coalesce((job.input#>>'{s28Planner,attempts}')::int,0);
      if coalesce(max_attempts,0)<1 or backoff_ms is null
        or coalesce((settings#>>'{limitsByStage,FIPE_DISCOVERY,maximumExposureUsd}')::numeric,-1)<>0
      then result:='LIMITS_NOT_CONFIGURED';
      elsif job.id is not null and (pilot or job.status<>'FAILED' or attempts>=max_attempts) then
        result:='RETRY_BLOCKED'; job_id:=job.id;
      elsif job.id is not null and (job.completed_at is null or
        job.completed_at+backoff_ms*interval '1 millisecond'>clock_timestamp()) then
        result:='RETRY_BACKOFF'; job_id:=job.id;
      elsif p_simulate then result:='WOULD_MATERIALIZE'; job_id:=job.id;
      else
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'idempotencyKey',candidate->>'idempotencyKey','target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'priority',candidate->>'priority','reason',left(candidate->>'reason',160),
          'attempts',attempts+1,'actorId',p_actor);
        if batch then
          metadata:=metadata||jsonb_build_object('batchApproval',p.profiles#>>'{fipePilot,approval}');
        end if;
        if job.id is null and pilot then
          insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
          values('FIPE_DISCOVERY','QUEUED','BR',scope->>'brand',jsonb_build_object(
            'mmvId',mmv,'reason','MMV_CANONICAL_FIPE_FIRST','allowMyFallback',false,'s28Planner',metadata),p_actor)
          returning id into strict job_id;
          result:='MATERIALIZED';
        elsif job.id is null then
          receipt:=public.qa_dispatch_fipe_my(scope->>'brand',mmv,false);
          if receipt->>'fipeQueued' is distinct from '1' then
            raise exception 'PLANNER_DISPATCH_REFUSED'; end if;
          update public.agent_jobs j set input=(j.input-'allowMyFallback')||
            jsonb_build_object('s28Planner',metadata),created_by=p_actor
          where j.job_type='FIPE_DISCOVERY' and j.input->>'mmvId'=mmv::text and j.status='QUEUED'
          returning j.id into strict job_id;
          result:='MATERIALIZED';
        else
          update public.agent_jobs j set status='QUEUED',claimed_at=null,completed_at=null,
            updated_at=now(),run_id=null,error=null,input=(j.input-'allowMyFallback')||
              jsonb_build_object('s28Planner',metadata||jsonb_build_object(
                'priorFailures',coalesce(job.input#>'{s28Planner,priorFailures}','[]'::jsonb)||
                  jsonb_build_array(jsonb_build_object('runId',job.run_id,'finishedAt',job.completed_at,'error',job.error))))
          where j.id=job.id and j.status='FAILED' returning j.id into strict job_id;
          result:='REQUEUED';
        end if;
      end if;
    end if;
    outcomes:=outcomes||jsonb_build_array(jsonb_build_object(
      'proposalKey',candidate->>'idempotencyKey','jobId',job_id,'outcome',result));
  end loop;
  return jsonb_build_object('policyRevision',p.version,'mode',p.mode,'simulated',p_simulate,'outcomes',outcomes);
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28b_reconcile_spec_document(p_run uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE r public.agent_runs;j public.agent_jobs;p public.products;v public.agent_spec_source_validities;
 d public.agent_spec_documents;spec public.specs;existing public.product_specs;
 policy public.qa_execution_policy_revisions;c jsonb;manifest jsonb;ref jsonb;
 f public.agent_findings;obs uuid;num numeric;present boolean;outcome text;reason text;
 receipts jsonb:='[]';result jsonb;applied int:=0;pending int:=0;
BEGIN
 -- Admission/financial serialization belongs to the existing dispatcher; this transaction only records received results.
 SELECT * INTO r FROM public.agent_runs WHERE id=p_run FOR UPDATE;
 SELECT * INTO j FROM public.agent_jobs WHERE id=p_run FOR UPDATE;
 SELECT * INTO p FROM public.products WHERE id::text=r.input->>'productId' FOR SHARE;
 IF r.brand='Ford' THEN
  manifest:=public.qa_s28d_ford_document_manifest(p.model,p.version,p.model_year);
  IF manifest IS NULL OR NOT p.is_active OR p.mmv_id IS NULL OR r.status<>'COMPLETED'
    OR r.agent_type<>'SPEC_INTELLIGENCE' OR r.market<>'BR'
    OR r.run_mode<>'OFFICIAL_VERIFIED_SPEC_DOCUMENT' OR r.schema_version<>'FORD_VERIFIED_DOCUMENT_V1'
    OR r.summary->'rasterClaims' IS DISTINCT FROM manifest->'claims'
    OR r.summary->>'claimsHash' IS DISTINCT FROM manifest->>'hash'
  THEN RAISE EXCEPTION 'SPEC_RASTER_DOCUMENT_NOT_VERIFIED';END IF;
 ELSE
 manifest:=public.qa_s28b_jeep_raster_manifest(p.id::integer);
 IF r.id IS NULL OR p.id IS NULL OR p.id NOT IN (1240,1241) OR manifest IS NULL OR NOT p.is_active
   OR p.brand<>'Jeep' OR p.model<>'Compass' OR jsonb_array_length(manifest->'claims')>70
   OR r.agent_type<>'SPEC_INTELLIGENCE' OR r.brand<>'Jeep' OR r.market<>'BR' OR r.status<>'COMPLETED'
   OR r.run_mode<>'OFFICIAL_RASTER_SPEC_DOCUMENT' OR r.schema_version<>'JEEP_RASTER_V1'
   OR p.model_year<>2027 OR r.summary->'rasterClaims' IS DISTINCT FROM manifest->'claims'
   OR r.summary->>'claimsHash' IS DISTINCT FROM manifest->>'hash'
 THEN RAISE EXCEPTION 'SPEC_RASTER_DOCUMENT_NOT_VERIFIED';END IF;

 END IF;
 IF r.summary ? 'reconciliation' THEN RETURN r.summary->'reconciliation';END IF;
 SELECT * INTO policy FROM public.qa_execution_policy_revisions ORDER BY version DESC LIMIT 1;
 SELECT * INTO v FROM public.agent_spec_source_validities WHERE id=(j.input->>'specSourceValidityId')::uuid;
 SELECT * INTO d FROM public.agent_spec_documents WHERE id=v.source_document_id;
 IF j.status IS DISTINCT FROM 'RUNNING' OR NOT public.qa_s28_job_start_allowed(policy,j)
   OR j.input#>>'{frozenSpec,wire}' IS NULL
   OR (j.input#>>'{frozenSpec,wire}')::jsonb->>'extractionRevision' IS DISTINCT FROM r.schema_version
   OR (j.input#>>'{frozenSpec,wire}')::jsonb->>'rasterClaimsHash' IS DISTINCT FROM manifest->>'hash'
   OR j.input#>>'{s28Planner,target,productId}' IS DISTINCT FROM p.id::text
   OR v.status IS DISTINCT FROM 'VERIFIED' OR v.mmv_id IS DISTINCT FROM p.mmv_id
   OR d.content_sha256 IS DISTINCT FROM r.input->>'pdfSha256'
   OR d.source_url IS DISTINCT FROM r.input->>'pdfUrl'
 THEN RAISE EXCEPTION 'SPEC_RASTER_JOB_OR_SOURCE_NOT_CURRENT';END IF;
 FOR c IN SELECT value FROM jsonb_array_elements(manifest->'claims') LOOP
   spec:=null;existing:=null;f:=null;num:=null;present:=null;obs:=null;
   outcome:='REVIEW_REQUIRED';reason:='NO_UNEQUIVOCAL_CANONICAL_EQUIVALENCE';
   SELECT * INTO f FROM public.agent_findings af WHERE af.run_id=r.id AND af.payload->>'sourceOrdinal'=c->>'ordinal';
   IF f.id IS NULL THEN
     SELECT value INTO ref FROM jsonb_array_elements(r.summary->'originalFindingRefs') q
       WHERE q->>'ordinal'=c->>'ordinal';
     SELECT af.* INTO f FROM public.agent_findings af JOIN public.agent_runs ar ON ar.id=af.run_id
       WHERE af.id::text=ref->>'findingId' AND ar.run_mode='OFFICIAL_VERSION_SPEC_SOURCE_FIRST'
       AND ar.status='COMPLETED' AND af.subject->>'productId'=p.id::text
       AND af.subject->>'mmvId'=p.mmv_id::text AND af.subject->>'modelYear'='2027'
       AND af.payload->>'sourceDocumentSha256'=d.content_sha256;
   END IF;
   IF f.id IS NULL THEN RAISE EXCEPTION 'SPEC_RASTER_OBSERVATION_MISSING';END IF;
   IF EXISTS(SELECT FROM public.agent_reviews rv WHERE rv.finding_id=f.id AND rv.decision IN ('ACCEPT','REJECT'))
     OR EXISTS(SELECT FROM public.agent_decision_events e JOIN public.agent_review_cases rc ON rc.id=e.case_id WHERE rc.source_ref=f.id::text)
   THEN outcome:='HUMAN_DECISION_PRESERVED';reason:='PRIOR_CANONICAL_DECISION';
   ELSE
     SELECT * INTO spec FROM public.specs WHERE code=c->>'targetCode' AND is_active FOR SHARE;
     IF spec.id IS NOT NULL AND spec.type=c->>'kind'
       AND spec.display_pt IS NOT DISTINCT FROM c->>'canonicalLabel'
       AND lower(coalesce(spec.unit,''))=lower(coalesce(c->>'unit',''))
       AND (spec.type<>'scale' OR coalesce(spec.detail_pt,spec.detail)=c->>'canonicalDetail') THEN
       outcome:='AUTO_APPLIED';reason:='EXACT_DICTIONARY_TYPE_UNIT_AND_DOCUMENT_REGION';
       IF spec.type='numeric' THEN
         num:=(c->>'rawValue')::numeric;
         IF num<0 OR NOT (
           (lower(coalesce(nullif(spec.display_unit_pt,''),spec.unit,''))=lower(coalesce(spec.unit,'')) AND abs(spec.display_multiplier-1)<.00000001)
           OR (lower(spec.unit)='nm' AND lower(spec.display_unit_pt)='kgfm' AND abs(spec.display_multiplier-.101971621297793)<.00000001)
           OR (lower(spec.unit)='inch' AND lower(spec.display_unit_pt) IN ('pol','polegada','polegadas') AND abs(spec.display_multiplier-1)<.00000001))
         THEN outcome:='REVIEW_REQUIRED';reason:='DISPLAY_CONVERSION_NOT_VERIFIED';END IF;
       ELSE present:=true;END IF;
       SELECT * INTO existing FROM public.product_specs WHERE product_id=p.id AND equipment_id=spec.id FOR UPDATE;
       IF existing.product_id IS NOT NULL AND
         (existing.value IS DISTINCT FROM num OR existing.is_present IS DISTINCT FROM present
           OR lower(coalesce(existing.input_unit,''))<>lower(coalesce(c->>'unit','')))
       THEN outcome:='REVIEW_REQUIRED';reason:='EXISTING_VALUE_CONFLICT';END IF;
       IF spec.type='scale' AND EXISTS(SELECT FROM public.product_specs ps JOIN public.specs other ON other.id=ps.equipment_id
         WHERE ps.product_id=p.id AND other.spec_set=spec.spec_set AND other.id<>spec.id AND other.type='scale' AND ps.is_present)
       THEN outcome:='REVIEW_REQUIRED';reason:='EXISTING_SCALE_OPTION_CONFLICT';END IF;
       IF outcome='AUTO_APPLIED' THEN
         INSERT INTO public.agent_spec_observations(product_id,model_year,spec_id,source_document_id,source_locator,
           raw_label,raw_value,availability,numeric_value,measurement_operator,measurement_method,input_unit,observed_at,confirmation_status)
         VALUES(p.id,p.model_year,spec.id,d.id,c->>'locator',c->>'rawLabel',c->>'rawValue',
           CASE WHEN spec.type='numeric' THEN null ELSE 'STANDARD' END,num,'=','MANUFACTURER_RASTER_VERIFIED',c->>'unit',now(),'CONFIRMED')
         ON CONFLICT(product_id,model_year,spec_id,source_document_id,source_locator) DO UPDATE SET raw_value=excluded.raw_value RETURNING id INTO obs;
         INSERT INTO public.agent_spec_selected_values(product_id,model_year,spec_id,measurement_method,observation_id,is_confirmed)
         VALUES(p.id,p.model_year,spec.id,'MANUFACTURER_RASTER_VERIFIED',obs,true)
         ON CONFLICT(product_id,model_year,spec_id,measurement_method) DO NOTHING;
         INSERT INTO public.product_specs(product_id,equipment_id,value,is_present,input_unit)
         VALUES(p.id,spec.id,num,present,c->>'unit') ON CONFLICT(product_id,equipment_id) DO NOTHING;
         INSERT INTO public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
         VALUES('s28b:raster-value:'||f.id::text,CASE WHEN f.proposal->>'action'='SPEC_NEW' THEN 'SPEC_NEW' ELSE 'SPEC_AMBIGUOUS' END,
           'AGENT_PLATFORM',f.id::text,f.fingerprint,r.completed_at,'APPROVED') ON CONFLICT(scope_key) DO NOTHING;
         applied:=applied+1;
         IF applied>43 THEN RAISE EXCEPTION 'SPEC_RASTER_SCOPE_EXCEEDED';END IF;
       END IF;
     ELSIF spec.id IS NOT NULL THEN reason:='CANONICAL_DICTIONARY_CHANGED';END IF;
   END IF;
   IF outcome='REVIEW_REQUIRED' THEN pending:=pending+1;END IF;
   receipts:=receipts||jsonb_build_array(jsonb_build_object('ordinal',c->'ordinal','findingId',f.id,'specId',spec.id,
     'status',outcome,'reason',reason,'observationId',obs,'sourceDocumentId',d.id,'sourceHash',d.content_sha256));
 END LOOP;
 result:=jsonb_build_object('applied',applied,'pending',pending,'receipts',receipts,'globalSpecsCreated',0,'humanDecisions',0);
 UPDATE public.agent_runs SET summary=summary||jsonb_build_object('reconciliation',result) WHERE id=r.id;
 RETURN result;
END $function$
;
