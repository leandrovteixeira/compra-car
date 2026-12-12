-- QA only: connect existing canonical decision/apply contracts to the existing planner.
-- No operator decision is manufactured; no global mode, switch or financial state changes.
create or replace function public.qa_s28b_reassess_completed_job(p_job uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare j public.agent_jobs; m public.catalog_mmvs; p public.qa_execution_policy_revisions;
  next_stages jsonb:='[]'; pr record; receipt jsonb; stage text; decision text; actor uuid;
  proposal jsonb; dispatch jsonb; year_scope int;
begin
  select * into strict j from public.agent_jobs where id=p_job for update;
  if j.status<>'COMPLETED' or j.job_type not in ('PRODUCT_YEAR','FIPE_DISCOVERY')
    or j.run_id is null then raise exception 'AGENT_COMPLETED_JOB_REQUIRED'; end if;
  select * into strict m from public.catalog_mmvs where id=(j.input->>'mmvId')::uuid;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if j.job_type='PRODUCT_YEAR' then
    select (f.subject->>'modelYear')::int,ar.decision,ar.reviewed_by into year_scope,decision,actor
    from public.agent_findings f left join lateral (
      select decision,reviewed_by from public.agent_reviews where finding_id=f.id
      order by created_at desc,id desc limit 1
    ) ar on true where f.run_id=j.run_id and f.subject->>'mmvId'=m.id::text
    order by f.created_at desc,f.id desc limit 1;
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
          when not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false) then 'PLANNER_STAGE_DISABLED'
          else 'ADMISSION_REQUIRED' end);
        if receipt->>'eligibility'='true' and p.mode='SUPERVISED' and not p.paused
          and public.qa_s28_agent_enabled(p.profiles,stage)
          and coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false)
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
  return next_stages;
end $fn$;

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

  if r.status <> 'COMPLETED'
    or r.agent_type <> 'PRODUCT_YEAR'
    or f.finding_type <> 'NEW_PRODUCT_YEAR'
    or decision is distinct from 'ACCEPT'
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

  perform public.qa_s28b_reassess_completed_job(j.id)
  from public.agent_jobs j where j.run_id=f.run_id and j.status='COMPLETED'
    and j.input->>'mmvId'=mmv.id::text;
  return next applied;
  return;
end;
$function$;
CREATE OR REPLACE FUNCTION public.s26_decide_model_year(p_finding uuid, p_fingerprint text, p_decision text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE f public.agent_findings; r public.agent_runs; existing_decision text; applied public.catalog_mmv_model_years;
BEGIN
 IF p_actor IS NULL OR p_decision NOT IN ('ACCEPT','REJECT','DEFER')
 THEN RAISE EXCEPTION 'INVALID_MY_DECISION'; END IF;
 SELECT * INTO f FROM public.agent_findings WHERE id=p_finding FOR UPDATE;
 IF NOT FOUND OR f.fingerprint IS DISTINCT FROM p_fingerprint
 OR f.finding_type IS DISTINCT FROM 'NEW_PRODUCT_YEAR'
 THEN RAISE EXCEPTION 'STALE_MY_FINDING'; END IF;
 SELECT * INTO r FROM public.agent_runs WHERE id=f.run_id;
 IF r.agent_type IS DISTINCT FROM 'PRODUCT_YEAR' OR r.status IS DISTINCT FROM 'COMPLETED'
 THEN RAISE EXCEPTION 'INVALID_MY_RUN'; END IF;
 IF p_decision='ACCEPT' AND (f.proposal IS NULL OR f.proposal->>'action' IS DISTINCT FROM 'STAGE_PRODUCT_YEAR')
 THEN RAISE EXCEPTION 'INVALID_MY_PROPOSAL'; END IF;
 SELECT decision INTO existing_decision FROM public.agent_reviews
 WHERE finding_id=f.id ORDER BY created_at DESC,id DESC LIMIT 1;
 IF existing_decision IS DISTINCT FROM p_decision THEN
 INSERT INTO public.agent_reviews(finding_id,decision,note,reviewed_by)
 VALUES(f.id,p_decision,'Revisão na fila de agentes (aplicação atômica)',p_actor);
 END IF;
 IF p_decision='ACCEPT' THEN
   -- Repeated operator submissions return the canonical receipt without changing
   -- timestamps/evidence versions or creating a second product/job.
   SELECT * INTO applied FROM public.catalog_mmv_model_years y
     WHERE y.mmv_id=(f.proposal->>'mmvId')::uuid
       AND y.model_year=(f.proposal->>'modelYear')::int
       AND y.production_year IS NOT DISTINCT FROM (f.proposal->>'productionYear')::smallint
       AND (y.source_finding_id=f.id OR y.last_confirmed_finding_id=f.id)
     ORDER BY y.id LIMIT 1;
   IF applied.id IS NOT NULL AND existing_decision='ACCEPT' THEN
     PERFORM public.qa_s28b_reassess_completed_job(j.id) FROM public.agent_jobs j
       WHERE j.run_id=f.run_id AND j.status='COMPLETED';
     RETURN jsonb_build_object('decision',p_decision,'modelYearId',applied.id,
       'modelYear',applied.model_year,'productionYear',applied.production_year,'idempotent',true);
   END IF;
   SELECT * INTO applied FROM public.apply_catalog_mmv_model_year(
     f.id,p_actor,f.proposal,f.fingerprint);
   IF applied.id IS NULL THEN RAISE EXCEPTION 'MY_APPLY_NO_RESULT'; END IF;
   RETURN jsonb_build_object('decision',p_decision,'modelYearId',applied.id,
     'modelYear',applied.model_year,'productionYear',applied.production_year);
 END IF;
 PERFORM public.qa_s28b_reassess_completed_job(j.id) FROM public.agent_jobs j
   WHERE j.run_id=f.run_id AND j.status='COMPLETED';
 RETURN jsonb_build_object('decision',p_decision);
END;
$function$;

