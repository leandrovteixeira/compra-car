-- Actual QA function bodies captured read-only. Isolation only. No canonical data or secrets.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.watcher_claim_source(p_source_id text, p_owner text, p_ttl_seconds integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare s public.watcher_sources; st public.watcher_source_state; n timestamptz;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then return null; end if;
 if not public.watcher_text_ok(p_owner,200) or p_ttl_seconds is null or p_ttl_seconds not between 1 and 300 then raise exception 'WATCHER_INVALID_LEASE'; end if;
 select * into strict s from public.watcher_sources where id=p_source_id for share;
 if s.definition->>'enabled'<>'true' then return null; end if;
 select * into strict st from public.watcher_source_state where source_id=p_source_id for update;
 n:=clock_timestamp();
 if st.lease_expires_at>n then return null; end if;
 update public.watcher_source_state set lease_token=gen_random_uuid(),lease_owner=p_owner,lease_expires_at=n+make_interval(secs=>p_ttl_seconds),
 consecutive_failures=consecutive_failures+case when st.lease_token is not null then 1 else 0 end,
 last_failure_code=case when st.lease_token is not null then 'LEASE_EXPIRED' else last_failure_code end
 where source_id=p_source_id returning * into st;
 return jsonb_build_object('source_id',s.id,'token',st.lease_token,'owner',st.lease_owner,'expires_at',st.lease_expires_at,'config_version',s.config_version,'state_version',st.state_version);
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.watcher_enqueue_schedule_job(p_source_id text, p_window_utc timestamp with time zone)
 RETURNS TABLE(job_id uuid, inserted boolean)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare v_id uuid;
begin
 if p_source_id is distinct from 'motor1-br-pilot' or p_window_utc is null
  or not exists(select from public.qa_s28e_windows w where w.agent='WATCHER' and w.last_at=p_window_utc
   and w.scanned_at is not null and now()>=w.last_at and now()<w.last_at+interval '1 hour')
 then return;end if;
 if not public.qa_s28_read_agent_control('WATCHER') then return;end if;
 insert into public.watcher_schedule_jobs(source_id,window_utc) values(p_source_id,p_window_utc)
 on conflict(source_id,window_utc) do nothing returning id into v_id;
 if v_id is not null then return query select v_id,true;
 else return query select w.id,false from public.watcher_schedule_jobs w where w.source_id=p_source_id and w.window_utc=p_window_utc;end if;
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.watcher_claim_schedule_job()
 RETURNS SETOF watcher_schedule_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare c jsonb;v_id uuid;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'<>'true' or exists(select from public.agent_jobs where status='RUNNING')
 or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 select id into v_id from public.watcher_schedule_jobs where status='QUEUED' and source_id='motor1-br-pilot'
 order by window_utc,id limit 1 for update skip locked;
 if v_id is null then return;end if;
 return query update public.watcher_schedule_jobs set status='RUNNING',claimed_at=now() where id=v_id and status='QUEUED' returning *;
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_s28b_reassess_completed_job(p_job uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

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
      and requires_review and public.qa_review_active('FINDING',agent_findings.id) and not exists(select from public.agent_reviews where finding_id=agent_findings.id) loop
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
  if j.job_type='FIPE_DISCOVERY' then actor:=j.created_by; end if;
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
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_s28e_tick(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare w record; cfg jsonb; n timestamptz; slot timestamptz;
begin
 for w in select * from public.qa_s28e_windows where next_at<=now() for update loop
  cfg:=p.profiles#>array['agentSchedules',w.agent];
  if cfg is null or public.qa_s28_brand_policy_reason(p,w.brand,w.agent,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  n:=public.qa_s28e_next(now(),(cfg->>'frequency')::int,(cfg->>'hour')::int);
  slot:=n-make_interval(hours=>24/nullif((cfg->>'frequency')::int,0));
  update public.qa_s28e_windows set next_at=n,
    last_at=slot,scanned_at=now()
    where agent=w.agent and brand=w.brand;
 end loop;
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_watcher_schedule_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare c jsonb;v jsonb;n integer:=0;p public.qa_execution_policy_revisions;
begin
 perform pg_advisory_xact_lock(28301230);
 -- Reuse the Flight clock even when the agent Worker is unavailable. No job dispatch or AI here.
 if pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  perform public.qa_s28e_tick(p);
 end if;
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'='true' and c->>'admissionWindow' is not null then
  with added as(insert into public.watcher_schedule_jobs(source_id,window_utc)
   values('motor1-br-pilot',(c->>'admissionWindow')::timestamptz) on conflict(source_id,window_utc) do nothing returning id)
  select count(*) into n from added;
 end if;
 v:=public.qa_watcher_chain_health()||c||jsonb_build_object('status',case when c->>'allowed'='true' then 'ADMITTED' else c->>'status' end,'inserted',n,'aiCalls',0,'coverage','CURRENT_FEED_ONLY');
 insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt) values((c->>'policyVersion')::bigint,v->>'status',v);
 return v;
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.apply_catalog_mmvs(p_finding_id uuid, p_actor uuid, p_proposal jsonb, p_expected_fingerprint text)
 RETURNS SETOF catalog_mmvs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare
 auto_effect_kind text;
  f public.agent_findings;
  auto_job public.agent_jobs; auto_parent public.agent_runs; auto_policy public.qa_execution_policy_revisions;
  auto_mode boolean:=p_finding_id is null; auto_source jsonb; auto_variant jsonb;
  auto_effects jsonb:='[]'; auto_candidates jsonb:='[]'; auto_created int:=0; auto_reused int:=0;
  r public.agent_runs;
  decision text;
  item jsonb;
  reconciliation_item jsonb;
  observation jsonb;
  existing public.catalog_mmvs;
  v_market text;
  v_identity_key text;
  v_brand text;
  v_model text;
  v_version text;
  v_body text;
  v_powertrain text;
  v_propulsion text;
  v_displacement numeric;
  v_fipe_code text;
  v_source_kind text;
  v_source_url text;
  v_model_label text;
  v_reference_period text;
  v_model_year integer;
  v_confidence numeric;
  v_mapping_status text;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if p_finding_id is not null then perform public.qa_review_assert_active('FINDING',p_finding_id);end if;
  if p_actor is null then raise exception 'MMV_APPLY_NOT_ALLOWED'; end if;
  if auto_mode then
    if current_setting('role',true)<>'service_role' then raise exception 'MMV_AUTOMATIC_WORKER_REQUIRED'; end if;
    select * into strict auto_job from public.agent_jobs where id=(p_proposal->>'sourceJobId')::uuid for update;
    select * into strict auto_policy from public.qa_execution_policy_revisions order by version desc limit 1;
    if auto_job.job_type<>'MMV_DISCOVERY' or auto_job.status<>'RUNNING'
      or auto_job.brand<>'Ford' or auto_job.market<>'BR' or auto_job.created_by is distinct from p_actor
      or auto_job.input->>'provider' is distinct from 'classified-sources'
      or not public.qa_s28_job_start_allowed(auto_policy,auto_job)
      or not exists(select from public.profiles actor where actor.id=p_actor and lower(actor.status::text)='active' and lower(actor.role::text) in ('admin','master'))
      or auto_job.input->'canonicalProposal' is distinct from p_proposal
      or auto_job.input#>>'{s28Planner,evidenceVersion}' is distinct from p_expected_fingerprint
    then raise exception 'MMV_AUTOMATIC_JOB_NOT_ALLOWED'; end if;
    select * into strict auto_parent from public.agent_runs where id=(auto_job.input->>'classifiedBrandRunId')::uuid;
    select * into strict r from public.agent_runs where id=(auto_job.input->>'mmvHandoffRunId')::uuid;
    if auto_parent.agent_type<>'BRAND_CONNECTOR' or auto_parent.status<>'COMPLETED'
      or auto_parent.brand<>auto_job.brand or auto_parent.market<>auto_job.market
      or auto_parent.input->>'classificationRevision' is distinct from 'FORD_LITERAL_IDENTITY_V1'
      or auto_parent.input->>'classificationFingerprint' is distinct from p_expected_fingerprint
      or r.agent_type<>'MMV_DISCOVERY' or r.status<>'COMPLETED' or r.provider<>'classified-sources'
      or r.brand is distinct from auto_job.brand or r.market is distinct from auto_job.market
      or r.input->>'sourceBrandRunId' is distinct from auto_parent.id::text
      or p_proposal->>'action'<>'STAGE_MMV_IDENTITIES'
      or jsonb_typeof(p_proposal->'identities') is distinct from 'array'
      or jsonb_array_length(p_proposal->'identities')>50
    then raise exception 'MMV_AUTOMATIC_EVIDENCE_NOT_ALLOWED'; end if;
    if auto_job.input#>>'{mmvCanonicalReceipt,evidenceVersion}'=p_expected_fingerprint then
      return query select m.* from public.catalog_mmvs m where m.id in
        (select (e->>'mmvId')::uuid from jsonb_array_elements(auto_job.input#>'{mmvCanonicalReceipt,effects}') e);
      return;
    end if;
    select * into strict f from public.agent_findings where id=(auto_parent.input->>'sourceFindingId')::uuid;
    if not exists(select from public.agent_runs ar where ar.id=f.run_id and ar.agent_type='BRAND_CONNECTOR'
      and ar.status='COMPLETED' and ar.brand=auto_job.brand and ar.market=auto_job.market)
      then raise exception 'MMV_AUTOMATIC_PROVENANCE_REQUIRED'; end if;
    f.proposal:=p_proposal;
  else
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_finding_id::text, 19));
  select * into f from public.agent_findings where id = p_finding_id;
  if not found then raise exception 'MMV_FINDING_REQUIRED'; end if;
  select * into r from public.agent_runs where id = f.run_id;
  if not found then raise exception 'MMV_RUN_REQUIRED'; end if;
  select ar.decision into decision
  from public.agent_reviews ar
  where ar.finding_id = f.id
  order by ar.created_at desc, ar.id desc
  limit 1;
  if r.status <> 'COMPLETED'
    or r.agent_type <> 'MMV_DISCOVERY'
    or f.finding_type not in ('NEW_MODEL','NEW_VERSION')
    or decision is distinct from 'ACCEPT'
    or f.fingerprint is distinct from p_expected_fingerprint
    or f.proposal is distinct from p_proposal
    or f.proposal->>'action' is distinct from 'STAGE_MMV_IDENTITIES'
    or f.payload->>'reasonCode' not in ('NEW_MODEL','NEW_COMMERCIAL_VARIANT','SAME_LABEL_DISTINCT_POWERTRAIN')
    or jsonb_typeof(f.proposal->'identities') is distinct from 'array'
    or jsonb_array_length(f.proposal->'identities') not between 1 and 50
  then raise exception 'MMV_APPLY_NOT_ALLOWED'; end if;
  if exists (
    select 1
    from public.agent_findings newer
    join public.agent_runs newer_run on newer_run.id = newer.run_id
    where newer.id <> f.id
      and newer.subject_key is not distinct from f.subject_key
      and newer.created_at > f.created_at
      and newer_run.agent_type = 'MMV_DISCOVERY'
      and newer_run.status = 'COMPLETED'
  ) then raise exception 'MMV_STALE_PROPOSAL'; end if;
  end if;
  v_market := f.proposal->>'market';
  if v_market is distinct from r.market or v_market !~ '^[A-Z]{2}$' then
    raise exception 'MMV_APPLY_NOT_ALLOWED';
  end if;
  for item in select value from jsonb_array_elements(f.proposal->'identities')
  loop
    v_identity_key := item->>'identityKey';
    v_brand := item->>'brand';
    v_model := item->>'model';
    v_version := item->>'officialVersionLabel';
    v_body := nullif(btrim(item->>'bodyStyle'), '');
    v_powertrain := nullif(btrim(item->>'powertrainLabel'), '');
    v_propulsion := nullif(btrim(item->>'propulsion'), '');
    v_displacement := case when item->>'engineDisplacement' is null then null else (item->>'engineDisplacement')::numeric end;
    if coalesce(length(btrim(v_identity_key)), 0) not between 1 and 2000
      or coalesce(length(btrim(v_brand)), 0) not between 1 and 120
      or coalesce(length(btrim(v_model)), 0) not between 1 and 200
      or (v_version is not null and coalesce(length(btrim(v_version)), 0) not between 1 and 200)
      or (v_propulsion is not null and v_propulsion not in ('ICE','MHEV','HEV','PHEV','BEV'))
      or (v_displacement is not null and (v_displacement <= 0 or v_displacement > 20))
    then raise exception 'MMV_APPLY_INVALID_IDENTITY'; end if;
    if auto_mode then
      if v_brand<>'Ford' or v_market<>'BR' or v_version is null or v_body is not null
        or v_powertrain is not null or v_propulsion is not null or v_displacement is not null
        or v_identity_key is distinct from format('[%s,%s,%s,%s,null]',
          to_json('mmv-current:v2'::text)::text,to_json('ford'::text)::text,
          to_json(lower(btrim(regexp_replace(v_model,'[[:space:]]+',' ','g'))))::text,
          to_json(lower(btrim(regexp_replace(v_version,'[[:space:]]+',' ','g'))))::text)
      then raise exception 'MMV_AUTOMATIC_IDENTITY_INVALID'; end if;
      select s,v into auto_source,auto_variant
      from jsonb_array_elements(auto_parent.input->'classifiedSources') s
      cross join lateral jsonb_array_elements(s->'variants') v
      join public.agent_source_snapshots snap on snap.id=(s->>'snapshotId')::uuid
      where s->>'brand'='Ford' and s->>'status' in ('VERIFIED','AMBIGUOUS')
        and s->>'sourceType'='MODEL_PAGE' and snap.market='BR' and snap.brand='Ford'
        and snap.source_type='MODEL_PAGE' and s->>'url'=item->>'sourceUrl' and s->>'sha256'=item->>'sourceSha256'
        and s->>'snapshotId'=item->>'sourceSnapshotId'
        and s->>'url' like 'https://www.ford.com.br/%'
        and snap.source_url=s->>'url' and snap.content_sha256=s->>'sha256' and snap.http_status=200
        and v->>'model'=v_model and v->>'version'=v_version and v->>'evidence'=item->>'evidence'
        and v->'modelYear' is not distinct from item->'modelYear' limit 1;
      if auto_source is null then raise exception 'MMV_AUTOMATIC_LITERAL_PROOF_REQUIRED'; end if;
      select * into existing from public.catalog_mmvs where id=(select (x->>'id')::uuid
       from jsonb_array_elements(public.qa_canonical_identity_search(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version),'')->'matches')x
       where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS') limit 1) for update;
      if found then
        if false
          or (item->>'resolvedMmvId' is not null and existing.id::text<>item->>'resolvedMmvId')
          then raise exception 'MMV_IDENTITY_KEY_COLLISION'; end if;
        auto_reused:=auto_reused+1;auto_effect_kind:='REUSED';
      else
        if item->>'resolvedMmvId' is not null then raise exception 'MMV_CANONICAL_TARGET_STALE'; end if;
        existing:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version),f.id,p_actor);
        auto_created:=auto_created+1;auto_effect_kind:='CREATED';
      end if;
      auto_effects:=auto_effects||jsonb_build_array(jsonb_build_object('mmvId',existing.id,
        'effect',auto_effect_kind,
        'sourceUrl',item->>'sourceUrl','sourceSnapshotId',item->>'sourceSnapshotId'));
      if auto_variant->>'modelYear' is not null then
        auto_candidates:=auto_candidates||jsonb_build_array(jsonb_build_object('findingId',f.id,'runId',r.id,
          'candidate',jsonb_build_object('brand','Ford','model',v_model,'officialVersionLabel',v_version,
            'resolvedMmvId',existing.id,'modelYear',(auto_variant->>'modelYear')::integer,'confidence',1),
          'evidence',jsonb_build_array(jsonb_build_object('url',item->>'sourceUrl','title',v_model||' '||v_version,
            'excerpt',auto_variant->>'evidence','evidenceType','MODEL_PAGE','sourceKind','MANUFACTURER'))));
      end if;
      return next existing;
      continue;
    end if;
    existing:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version,
      'bodyStyle',v_body,'powertrain',v_powertrain,'propulsion',v_propulsion),f.id,p_actor);
    if existing.id is null then continue;end if;
    if jsonb_typeof(f.payload->'marketReconciliation') = 'array' then
      for reconciliation_item in
        select value from jsonb_array_elements(f.payload->'marketReconciliation')
        where v_version is not null and lower(btrim(value->>'manufacturerVersionLabel')) = lower(btrim(v_version))
      loop
        if jsonb_typeof(reconciliation_item->'observations') = 'array' then
          for observation in select value from jsonb_array_elements(reconciliation_item->'observations')
          loop
            v_fipe_code := observation->>'fipeCode';
            v_source_kind := observation->>'sourceKind';
            v_source_url := observation->>'sourceUrl';
            v_model_label := observation->>'modelLabel';
            v_reference_period := nullif(btrim(observation->>'referencePeriod'), '');
            v_model_year := case when observation->>'modelYear' is null then null else (observation->>'modelYear')::integer end;
            v_confidence := coalesce((observation->>'confidence')::numeric, 0);
            v_mapping_status := case when v_source_kind = 'FIPE' then 'CONFIRMED' else 'CANDIDATE' end;
            if v_fipe_code ~ '^[0-9]{6}-[0-9]$'
              and v_source_kind in ('FIPE','SECONDARY')
              and coalesce(length(btrim(v_source_url)),0) between 1 and 2048
              and coalesce(length(btrim(v_model_label)),0) between 1 and 300
              and v_confidence between 0 and 1
            then
              insert into public.catalog_mmv_fipe_mappings (
                mmv_id, fipe_code, fipe_model_label, model_year_hint,
                reference_period, source_kind, source_url, confidence, status,
                source_finding_id, reviewed_by, confirmed_at
              )
              values (
                existing.id, v_fipe_code, btrim(v_model_label), v_model_year,
                v_reference_period, v_source_kind, btrim(v_source_url), v_confidence,
                v_mapping_status, f.id,
                case when v_mapping_status = 'CONFIRMED' then p_actor else null end,
                case when v_mapping_status = 'CONFIRMED' then now() else null end
              )
              on conflict (mmv_id, fipe_code) do update
                set fipe_model_label = excluded.fipe_model_label,
                    model_year_hint = excluded.model_year_hint,
                    reference_period = excluded.reference_period,
                    source_kind = excluded.source_kind,
                    source_url = excluded.source_url,
                    confidence = greatest(public.catalog_mmv_fipe_mappings.confidence, excluded.confidence),
                    status = case when public.catalog_mmv_fipe_mappings.status = 'CONFIRMED' then 'CONFIRMED' else excluded.status end,
                    source_finding_id = excluded.source_finding_id,
                    reviewed_by = case when excluded.status = 'CONFIRMED' then p_actor else public.catalog_mmv_fipe_mappings.reviewed_by end,
                    confirmed_at = case when excluded.status = 'CONFIRMED' then coalesce(public.catalog_mmv_fipe_mappings.confirmed_at, now()) else public.catalog_mmv_fipe_mappings.confirmed_at end,
                    updated_at = now();
            end if;
          end loop;
        end if;
      end loop;
    end if;
    return next existing;
  end loop;
  if auto_mode then
    update public.agent_jobs set input=jsonb_set(input,'{mmvCanonicalReceipt}',jsonb_build_object(
      'evidenceVersion',p_expected_fingerprint,'effects',auto_effects,'created',auto_created,'reused',auto_reused,
      'sourceBrandRunId',auto_parent.id,'runId',r.id,'at',now())) where id=auto_job.id;
    update public.agent_runs set input=jsonb_set(input,'{classifiedCandidates}',auto_candidates),
      summary=summary||jsonb_build_object('canonicalCreated',auto_created,'canonicalReused',auto_reused,
        'canonicalApplied',true,'humanApprovals',0) where id=r.id;
  end if;
  return;
end;
end;$function$
;

CREATE OR REPLACE FUNCTION public.apply_catalog_mmv_model_year(p_finding_id uuid, p_actor uuid, p_proposal jsonb, p_expected_fingerprint text)
 RETURNS SETOF catalog_mmv_model_years
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare
  f public.agent_findings;
  r public.agent_runs;
  decision text;
  mmv public.catalog_mmvs;
  applied public.catalog_mmv_model_years;
  v_mmv_id uuid;
  v_model_year smallint;
  v_status text;
  v_confidence numeric;
  auto_mode boolean:=false; auto_job public.agent_jobs; auto_policy public.qa_execution_policy_revisions; auto_proof jsonb; auto_receipt jsonb;
begin
 perform public.qa_review_assert_active('FINDING',p_finding_id);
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
      or f.proposal->>'action'<>'STAGE_PRODUCT_YEAR'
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
  v_model_year := (f.proposal->>'modelYear')::smallint;
  v_status := coalesce(nullif(btrim(f.proposal->>'status'), ''), 'ACTIVE');
  v_confidence := f.confidence;

  if v_model_year not between 2001 and 2100
    or v_status not in ('ACTIVE','LIKELY_ACTIVE','DISCONTINUED','UNKNOWN')
  then raise exception 'PRODUCT_YEAR_INVALID_PROPOSAL'; end if;

  select * into mmv
  from public.catalog_mmvs
  where id = v_mmv_id and market = r.market and status = 'ACTIVE';
  if not found then raise exception 'PRODUCT_YEAR_MMV_REQUIRED'; end if;
  perform 1 from public.catalog_mmvs where id=mmv.id for update;
  if v_model_year < public.qa_s28l_catalog_max(mmv.id) then
    raise exception 'PRODUCT_YEAR_HISTORY_ONLY';
  end if;
  if f.payload->>'source'='FIPE' or f.payload ? 'fipeCandidateId' or f.proposal ? 'fipeCode'
     or exists(select from public.agent_evidence ae where ae.finding_id=f.id and ae.source_type='FIPE') then
    if not public.qa_s28l_fipe_year_allowed(mmv.id,v_model_year) then raise exception 'FIPE_MY_HISTORY_ONLY';end if;
    if v_model_year=public.qa_s28l_catalog_max(mmv.id) then
      select * into applied from public.catalog_mmv_model_years y where y.mmv_id=mmv.id and y.model_year=v_model_year
        order by y.id limit 1;
      if not found then raise exception 'FIPE_MY_EXISTING_PRODUCT';end if;
      return next applied;
      return;
    end if;
  end if;

  select * into applied from public.catalog_mmv_model_years
    where mmv_id=mmv.id and model_year=v_model_year order by id limit 1 for update;
  if applied.id is null then
    insert into public.catalog_mmv_model_years(mmv_id,model_year,status,confidence,source_finding_id,last_confirmed_finding_id,created_by)
    values(mmv.id,v_model_year,v_status,v_confidence,f.id,f.id,p_actor)
    on conflict(mmv_id,model_year) do update set status=excluded.status,
      confidence=greatest(public.catalog_mmv_model_years.confidence,excluded.confidence),
      last_confirmed_finding_id=excluded.last_confirmed_finding_id,updated_at=now()
    returning * into applied;
  else
    update public.catalog_mmv_model_years set status=v_status,
      confidence=greatest(confidence,v_confidence),last_confirmed_finding_id=f.id,updated_at=now()
      where id=applied.id returning * into applied;
  end if;
  -- Existing identity must be unique; never choose between historical duplicates using PY.
  if (select count(*) from public.products p where
    public.qa_my_only_identity(p.brand,p.model,p.version,p.model_year)=
    public.qa_my_only_identity(mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year))>1
  then raise exception 'PRODUCT_YEAR_PRODUCT_IDENTITY_AMBIGUOUS';end if;
  update public.products p set mmv_id=mmv.id,updated_at=now()
    where p.mmv_id is null and public.qa_my_only_identity(p.brand,p.model,p.version,p.model_year)=
      public.qa_my_only_identity(mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year);
  insert into public.products(brand,model,version,model_year,is_active,is_public,mmv_id)
    select mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year,true,false,mmv.id
    where not exists(select from public.products p where
      public.qa_my_only_identity(p.brand,p.model,p.version,p.model_year)=
      public.qa_my_only_identity(mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year));

  if auto_mode then
    auto_receipt:=auto_proof||jsonb_build_object('method','OFFICIAL_LITERAL_MY_V1','findingId',f.id,
      'findingFingerprint',f.fingerprint,'jobId',auto_job.id,'modelYearId',applied.id,
      'productId',(select id from public.products where mmv_id=mmv.id and model_year=v_model_year order by id limit 1),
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
end;$function$
;

CREATE OR REPLACE FUNCTION public.s26_enqueue_model_year_handoffs()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

DECLARE
 f public.agent_findings;
 v_brand text; v_model text; v_version text;
 b text; m text; v text;
 sk text; tid uuid;
BEGIN
 IF NEW.status<>'COMPLETED' OR OLD.status='COMPLETED'
    OR NEW.agent_type<>'PRODUCT_YEAR' THEN RETURN NEW; END IF;
 FOR f IN SELECT * FROM public.agent_findings
     WHERE run_id=NEW.id AND finding_type='POSSIBLE_NEW_MMV'
       AND payload->>'reasonCode'='POSSIBLE_NEW_MMV'
       AND requires_review=true
 LOOP
   v_brand:=nullif(btrim(f.subject->>'brand'),'');
   v_model:=nullif(btrim(f.subject->>'model'),'');
   v_version:=nullif(btrim(f.subject->>'officialVersionLabel'),'');
   IF v_brand IS NULL OR v_model IS NULL OR v_version IS NULL OR
      length(v_brand)>120 OR length(v_model)>200 OR length(v_version)>200
   THEN CONTINUE; END IF;
   b:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(v_brand),
      '[^a-zA-Z0-9]+',' ','g')));
   m:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(v_model),
      '[^a-zA-Z0-9]+',' ','g')));
   v:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(v_version),
      '[^a-zA-Z0-9]+',' ','g')));
   IF b='' OR m='' OR v='' THEN CONTINUE; END IF;
   IF b='vw' THEN b:='volkswagen'; END IF;
   sk:=pg_catalog.jsonb_build_array('RESOLVE_MMV_IDENTITY',NEW.market,b,m,v)::text;
   INSERT INTO public.agent_handoff_tasks(
     task_type,source_agent,target_agent,market,brand,model,version_label,
     brand_key,model_key,version_key,semantic_key,latest_finding_id,
     latest_fingerprint
   ) VALUES (
     'RESOLVE_MMV_IDENTITY','PRODUCT_YEAR','MMV_DISCOVERY',NEW.market,
     v_brand,v_model,v_version,b,m,v,sk,f.id,f.fingerprint
   )
   ON CONFLICT(semantic_key) DO UPDATE
     SET latest_finding_id=excluded.latest_finding_id,
         latest_fingerprint=excluded.latest_fingerprint,
         updated_at=now()
     WHERE public.agent_handoff_tasks.status NOT IN ('COMPLETED','CANCELLED')
   RETURNING id INTO tid;
   IF tid IS NULL THEN
     SELECT id INTO tid FROM public.agent_handoff_tasks WHERE semantic_key=sk;
   END IF;
   INSERT INTO public.agent_handoff_observations(
     task_id,source_finding_id,source_run_id,evidence_fingerprint,observed_at)
   VALUES(tid,f.id,NEW.id,f.fingerprint,f.created_at)
   ON CONFLICT(source_finding_id) DO NOTHING;
 END LOOP;
 RETURN NEW;
END;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_dispatch_fipe_my(p_brand text, p_mmv_id uuid DEFAULT NULL::uuid, p_allow_paid_my boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare v_target record; n_fipe integer:=0; n_my integer:=0; n_blocked integer:=0; e text;
begin
 if p_brand is null or length(btrim(p_brand)) not between 1 and 100 then
   raise exception 'FIPE_DISPATCH_BRAND_REQUIRED'; end if;
 for v_target in
   select catalog.id,catalog.brand,coalesce(public.qa_s28b_fipe_proposal(catalog.id)->>'eligibility',e.eligibility) as eligibility
   from public.catalog_mmvs catalog
   join public.agent_my_launch_eligibility e on e.mmv_id=catalog.id
   where catalog.market='BR' and catalog.status='ACTIVE'
    and lower(catalog.brand)=lower(btrim(p_brand))
    and (p_mmv_id is null or catalog.id=p_mmv_id)
   order by catalog.created_at,catalog.id limit 20
 loop
  if v_target.eligibility='HAS_CANONICAL_MY' then continue; end if;
  if v_target.eligibility='ELIGIBLE' and
     not exists(select 1 from public.agent_jobs j
        where j.job_type='FIPE_DISCOVERY'
          and j.status='COMPLETED'
          and j.input->>'mmvId'=v_target.id::text
          and j.completed_at>=coalesce((public.qa_s28b_fipe_proposal(v_target.id)->>'fipeWindow')::timestamptz,now()-interval '30 days'))
   then
    if not exists(select 1 from public.agent_jobs j
        where j.job_type='FIPE_DISCOVERY'
          and j.status in ('QUEUED','RUNNING')
          and j.input->>'mmvId'=v_target.id::text) then
      insert into public.agent_jobs(job_type,status,market,brand,input)
       values('FIPE_DISCOVERY','QUEUED','BR',v_target.brand,
         pg_catalog.jsonb_build_object('mmvId',v_target.id,'reason','MMV_CANONICAL_FIPE_FIRST'));
      n_fipe:=n_fipe+1;
    end if;
  elsif v_target.eligibility='ELIGIBLE' and p_allow_paid_my
     and not exists(select 1 from public.agent_jobs j
       where j.job_type='PRODUCT_YEAR' and j.status in ('QUEUED','RUNNING')
         and j.input->>'mmvId'=v_target.id::text)
  then
    insert into public.agent_jobs(job_type,status,market,brand,input)
     values('PRODUCT_YEAR','QUEUED','BR',v_target.brand,
       pg_catalog.jsonb_build_object('mmvId',v_target.id,'provider','openai',
         'reason','FIPE_UNAVAILABLE_MY_RESEARCH'));
    n_my:=n_my+1;
  else
    n_blocked:=n_blocked+1;
  end if;
 end loop;
 return pg_catalog.jsonb_build_object('fipeQueued',n_fipe,'myQueued',n_my,
   'blockedOrPending',n_blocked,'paidMyEnabled',p_allow_paid_my);
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.s27e_enqueue_approved_alias_finding()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

BEGIN
 IF NEW.finding_type='SPEC_ALIAS_AUTO_APPLY'
    AND NEW.proposal->>'sourceQuality'='CORROBORATED'
    AND NEW.payload->>'sourceQualityGate'='S27D_FORD_V1'
    AND NEW.subject->>'brand'='Ford'
    AND NEW.subject->>'productId' IS NOT NULL
    AND NEW.payload->>'sourceFusionRunId' IS NOT NULL
 THEN
   INSERT INTO public.agent_jobs(job_type,status,market,brand,input)
   VALUES('SPEC_INTELLIGENCE','QUEUED','BR','Ford',
     pg_catalog.jsonb_build_object('specApprovedAliasFindingId',NEW.id,
       'reason','APPROVED_SCOPED_ALIAS_VERIFIED_SOURCE'))
   ON CONFLICT DO NOTHING;
 END IF;
 RETURN NEW;
END;
end;$function$
;

CREATE OR REPLACE FUNCTION public.s27f_enqueue_source_validity_approved()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

DECLARE v_run public.agent_runs;v_case public.agent_review_cases;
 v_product public.products;
BEGIN
 IF NEW.brand='Jeep' AND NEW.section_scope='OEM_HTML_SPECIFIC' THEN
   IF NEW.status='VERIFIED' AND (TG_OP='INSERT' OR OLD.status IS DISTINCT FROM 'VERIFIED') THEN
     PERFORM public.qa_s28b_reassess_completed_job(j.id) FROM public.agent_jobs j
       WHERE j.job_type='PRODUCT_YEAR' AND j.status='COMPLETED' AND j.input->>'mmvId'=NEW.mmv_id::text;
     PERFORM public.qa_s28_advance_fipe_batch(p) FROM public.qa_execution_policy_revisions p
       WHERE p.version=(SELECT max(version) FROM public.qa_execution_policy_revisions);
   END IF;
   RETURN NEW;
 END IF;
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
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_s28_read_agent_control(p_agent text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;
begin
  -- Read-only control projection does not acquire the financial reservation lock.
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  return public.qa_s28_controlled_agent(p_agent) is not null
    and public.qa_s28_agent_enabled(p.profiles,p_agent);
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28e_next(t timestamp with time zone, frequency integer, h integer)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE STRICT
 SET search_path TO ''
AS $function$
 with local_time as (select t at time zone 'America/Sao_Paulo' as local_now,24/nullif(frequency,0) step)
 select (date_trunc('hour',local_now)+make_interval(hours=>step-mod(extract(hour from local_now)::int-h+24,step)))
   at time zone 'America/Sao_Paulo' from local_time where frequency in (1,2,3,4,6,8,12,24) and h between 0 and 23
$function$
;

CREATE OR REPLACE FUNCTION public.watcher_release_source(p_source_id text, p_token uuid, p_failure_code text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare changed integer;
begin
 if p_failure_code is not null and p_failure_code not in ('PERSISTENCE_FAILED','UNAVAILABLE','TIMEOUT') then raise exception 'WATCHER_INVALID_FAILURE'; end if;
 update public.watcher_source_state set lease_token=null,lease_owner=null,lease_expires_at=null,state_version=state_version+1,
 consecutive_failures=case when p_failure_code is not null then consecutive_failures+1 else consecutive_failures end,
 last_failure_code=coalesce(p_failure_code,last_failure_code)
 where source_id=p_source_id and lease_token=p_token and lease_expires_at>clock_timestamp();
 get diagnostics changed=row_count;
 return changed=1;
end $function$
;

CREATE OR REPLACE FUNCTION public.watcher_finish_schedule_job(p_id uuid, p_success boolean, p_error_code text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_rows integer;
begin
 if p_id is null or p_success is null or (not p_success and (p_error_code is null or length(p_error_code)>80)) then
   raise exception 'WATCHER_SCHEDULE_INVALID_FINISH';
 end if;
 update public.watcher_schedule_jobs
 set status=case when p_success then 'COMPLETED' else 'FAILED' end,
 completed_at=now(),error_code=case when p_success then null else p_error_code end
 where id=p_id and status='RUNNING';
 get diagnostics v_rows=row_count;
 return v_rows=1;
end $function$
;

CREATE OR REPLACE FUNCTION bootsy_authority.assert_execution(p_table text, p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint; f bootsy_authority.execution_fences;
begin
  if p_table='agent_jobs' and exists(select from bootsy_planner_v2.job_bindings where job_id=p_id) then
   e:=bootsy_planner_v2.assert_operational();
   if not exists(select from bootsy_planner_v2.job_leases l join bootsy_planner_v2.job_bindings b on b.job_id=l.job_id
     join public.agent_jobs j on j.id=l.job_id where l.job_id=p_id and l.epoch=e and b.epoch=e and l.state='RUNNING'
     and j.status='RUNNING' and j.claimed_at=l.claimed_at and l.expires_at>clock_timestamp())
    then raise exception 'V2_EXACT_LEASE_REQUIRED';end if;
   return;
  end if;
  e:=bootsy_authority.assert_current();
  if p_id is null then raise exception 'PLANNER_AUTHORITY_EXECUTION_REQUIRED';end if;
  select * into f from bootsy_authority.execution_fences
    where execution_table=p_table and execution_id=p_id;
  if not found then
    -- Existing execution can be adopted only in its original V1/1 environment.
    -- After any epoch change adoption requires a separately certified operation.
    if e<>1 then raise exception 'PLANNER_AUTHORITY_ADOPTION_REQUIRED';end if;
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(p_table,p_id,'V1',e) on conflict do nothing;
    select * into strict f from bootsy_authority.execution_fences
      where execution_table=p_table and execution_id=p_id;
  end if;
  if f.epoch<>e then raise exception 'PLANNER_AUTHORITY_EXECUTION_STALE' using errcode='55000';end if;
end $function$
;

CREATE OR REPLACE FUNCTION bootsy_authority.guard_source_lease()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint;
begin
  if new.lease_token is null then return new;end if;
  if tg_op='INSERT' then
    e:=bootsy_authority.assert_current();
  elsif new.lease_token is distinct from old.lease_token then
    e:=bootsy_authority.assert_current();
  elsif new.lease_expires_at is distinct from old.lease_expires_at then
    perform bootsy_authority.assert_execution('watcher_source_state',new.lease_token);
    return new;
  else return new;end if;
  insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
    values('watcher_source_state',new.lease_token,'V1',e) on conflict do nothing;
  perform bootsy_authority.assert_execution('watcher_source_state',new.lease_token);
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION bootsy_authority.guard_execution()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint; active boolean;
begin
  if tg_table_name='agent_jobs' and exists(select from bootsy_planner_v2.job_bindings where job_id=new.id) then
   if tg_op='UPDATE' and bootsy_planner_v2.bound_settlement(old,new) then return new;end if;
   perform bootsy_planner_v2.assert_operational();return new;
  end if;
  if tg_op='INSERT' then
    e:=bootsy_authority.assert_current();
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(tg_table_name,new.id,'V1',e) on conflict do nothing;
    perform bootsy_authority.assert_execution(tg_table_name,new.id);
  else
    if tg_table_name='agent_jobs' then
   if old.status='RUNNING' and new.status=old.status and old.input->>'provider'='flight-paid'
    and (to_jsonb(new)-array['input','updated_at'])=(to_jsonb(old)-array['input','updated_at'])
    and (new.input-'mmvFlight')=(old.input-'mmvFlight')
    and (not old.input ? 'mmvFlight' or old.input->'mmvFlight'=new.input->'mmvFlight')
    and jsonb_typeof(new.input->'mmvFlight')='object'
    and jsonb_typeof(new.input#>'{mmvFlight,diagnostic}')='object'
    and new.input#>>'{mmvFlight,diagnostic,clientRequestId}'=old.id::text
    and (new.input->'mmvFlight') ? 'receipt'
    and octet_length((new.input->'mmvFlight')::text)<=32768
    and exists(select from bootsy_authority.execution_fences f where f.execution_table='agent_jobs' and f.execution_id=old.id)
   then return new;end if;
  end if;
  active:= new.status in ('QUEUED','RUNNING','CLAIMED');
    if tg_table_name='agent_handoff_tasks' then
      active:=active or new.dispatch_enabled or new.claim_owner is distinct from old.claim_owner
        or new.lease_until is distinct from old.lease_until;
    elsif tg_table_name='agent_jobs' then
      active:=active or new.input is distinct from old.input;
    end if;
    -- Terminal settlement may finish an old execution; it grants no new work.
    if active then perform bootsy_authority.assert_execution(tg_table_name,new.id);end if;
  end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION public.s26_complete_matching_mmv_handoffs()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

DECLARE
 b text; m text; v text;
BEGIN
 IF NEW.status<>'ACTIVE' THEN RETURN NEW; END IF;
 b:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(NEW.brand),
     '[^a-zA-Z0-9]+',' ','g')));
 m:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(NEW.model),
     '[^a-zA-Z0-9]+',' ','g')));
 v:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(NEW.official_version_label),
     '[^a-zA-Z0-9]+',' ','g')));
 IF b='vw' THEN b:='volkswagen'; END IF;
 UPDATE public.agent_handoff_tasks h
   SET status='COMPLETED',completed_at=now(),updated_at=now(),
       claim_owner=NULL,lease_until=NULL,last_error_code=NULL
 WHERE task_type='RESOLVE_MMV_IDENTITY'
   AND market=NEW.market AND brand_key=b AND model_key=m AND version_key=v
   AND status IN('QUEUED','BLOCKED','EXHAUSTED');
 RETURN NEW;
END;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_canonical_identity_search(p_identity jsonb, p_query text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare matches jsonb;contexts jsonb;dedupe text;lvl text:=case when nullif(btrim(p_identity->>'version'),'') is null then 'MM' else 'MMV' end;
begin
 if length(coalesce(p_query,''))>160 then raise exception 'MMV_SEARCH_INVALID';end if;
 if lvl='MM' then
  select coalesce(jsonb_agg(row order by rank,id),'[]') into matches from(
   select m.id,case when x.exact then 0 when x.alias then 1 else 2 end rank,
   jsonb_build_object('id',m.id,'kind','CANONICAL_MM','level','MM','brand',m.brand,'model',m.model,'version','',
    'powertrain',null,'propulsion',null,'bodyStyle',null,'compatible',x.exact or x.alias,
    'match',case when x.exact then 'EXACT' when x.alias then 'ALIAS' else 'POSSIBLE_DUPLICATE' end,'differences','{}'::jsonb) row
   from public.catalog_models m cross join lateral(select
    public.qa_legacy_mmv_label(m.model)=public.qa_legacy_mmv_label(p_identity->>'model') exact,
    exists(select from public.qa_canonical_model_aliases a where a.model_id=m.id and a.status='CONFIRMED'
     and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(p_identity->>'model')) alias) x
   where m.market='BR' and m.status='ACTIVE' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(p_identity->>'brand')
   order by rank,m.id limit 20) t;
 else
  select coalesce(jsonb_agg(row order by rank,id),'[]') into matches from(
   select v.id,case when x.exact then 0 when x.alias then 1 else 2 end rank,
   jsonb_build_object('id',v.id,'kind','CANONICAL_MMV','level','MMV','brand',v.brand,'model',v.model,'version',v.official_version_label,
    'powertrain',v.powertrain_label,'propulsion',v.propulsion,'bodyStyle',v.body_style,
    'match',case when x.exact then 'EXACT' when x.alias then 'ALIAS' else 'POSSIBLE_DUPLICATE' end,
    'compatible',(x.exact or x.alias) and not x.conflict,
    'differences',jsonb_strip_nulls(jsonb_build_object('version',case when not x.exact then v.official_version_label end,
     'powertrain',v.powertrain_label,'propulsion',v.propulsion,'bodyStyle',v.body_style))) row
   from public.catalog_mmvs v cross join lateral(select
    public.qa_legacy_mmv_label(v.official_version_label)=public.qa_legacy_mmv_label(p_identity->>'version') exact,
    exists(select from public.mmv_aliases a where a.canonical_mmv_id=v.id and a.market='BR' and a.status='CONFIRMED'
     and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(p_identity->>'version')) alias,
    ((nullif(p_identity->>'propulsion','') is not null and v.propulsion is not null and p_identity->>'propulsion'<>v.propulsion)
     or (nullif(p_identity->>'powertrain','') is not null and v.powertrain_label is not null and public.qa_legacy_mmv_label(p_identity->>'powertrain')<>public.qa_legacy_mmv_label(v.powertrain_label))
     or (nullif(p_identity->>'bodyStyle','') is not null and v.body_style is not null and public.qa_legacy_mmv_label(p_identity->>'bodyStyle')<>public.qa_legacy_mmv_label(v.body_style))) conflict) x
   where v.market='BR' and v.status='ACTIVE' and v.official_version_label is not null
    and public.qa_s28f_key(v.brand)=public.qa_s28f_key(p_identity->>'brand')
    and (public.qa_legacy_mmv_label(v.model)=public.qa_legacy_mmv_label(p_identity->>'model')
     or exists(select from public.qa_canonical_model_aliases ma where ma.model_id=v.model_id and ma.status='CONFIRMED'
      and public.qa_legacy_mmv_label(ma.alias)=public.qa_legacy_mmv_label(p_identity->>'model')))
   order by rank,v.id limit 20) t;
 end if;
 dedupe:=case when exists(select from jsonb_array_elements(matches)m where m->>'match'='EXACT') then 'EXACT'
  when exists(select from jsonb_array_elements(matches)m where m->>'match'='ALIAS') then 'ALIAS'
  when jsonb_array_length(matches)>0 then 'POSSIBLE_DUPLICATE' else 'NONE' end;
 select coalesce(jsonb_agg(jsonb_build_object('id',id::text,'kind','PRODUCT_CONTEXT','brand',brand,'model',model,'version',version,'modelYear',model_year,'canonical',mmv_id is not null)),'[]')
 into contexts from(select * from public.products where public.qa_s28f_key(brand)=public.qa_s28f_key(p_identity->>'brand')
  and public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(p_identity->>'model') order by id limit 10) p;
 select coalesce(jsonb_agg(m),'[]') into matches from jsonb_array_elements(matches)m where coalesce(btrim(p_query),'')=''
  or not exists(select from regexp_split_to_table(lower(btrim(p_query)),'\s+') term where position(term in lower(concat_ws(' ',m->>'brand',m->>'model',m->>'version')))=0);
 return jsonb_build_object('level',lvl,'status',dedupe,'matches',matches,'productContexts',contexts);
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_canonical_product_save(p_product bigint, p_actor uuid, p_input jsonb, p_token text, p_command uuid, p_confirmed boolean, p_target uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pr public.products;oldrow public.products;a jsonb;idn jsonb;search jsonb;source jsonb;
 prior public.qa_canonical_identity_events;new_id bigint;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into prior from public.qa_canonical_identity_events where command_id=p_command;
 if found then
  if prior.actor_id<>p_actor or prior.source->'input' is distinct from p_input or (prior.source->>'productId')::bigint is distinct from p_product
  then raise exception 'MMV_IDEMPOTENCY_CONFLICT';end if;
  return prior.receipt||jsonb_build_object('productId',prior.receipt->>'productId','replayed',true);
 end if;
 if p_product is not null then
  select * into oldrow from public.products where id=p_product for update;
  if oldrow.id is null then return '{"status":"not_found"}';end if;
  if md5(to_jsonb(oldrow)::text) is distinct from p_token then raise exception 'MMV_REVIEW_STALE';end if;
 end if;
 if not coalesce(p_input->>'modelYear' ~ '^[0-9]{4}$',false) or (p_input->>'modelYear')::int not between 2001 and 2100
  or (p_input->>'isPublic'='true' and p_input->>'isActive'<>'true') then raise exception 'MMV_PRODUCT_MY_REQUIRED';end if;
 idn:=jsonb_build_object('brand',p_input->>'brand','model',p_input->>'model','version',p_input->>'version','powertrain',null,'propulsion',null,'bodyStyle',null);
 if nullif(btrim(idn->>'version'),'') is null then raise exception 'MMV_COMMERCIAL_VERSION_REQUIRED';end if;
 search:=public.qa_canonical_identity_search(idn,'');
 if search->>'status' not in('EXACT','ALIAS') and not coalesce(p_confirmed,false) then raise exception 'MMV_CONFIRMATION_REQUIRED';end if;
 if exists(select from public.products where id is distinct from p_product and public.qa_s28f_key(brand)=public.qa_s28f_key(idn->>'brand')
  and public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(idn->>'model') and public.qa_legacy_mmv_label(version)=public.qa_legacy_mmv_label(idn->>'version')
  and model_year=(p_input->>'modelYear')::int) then return '{"status":"duplicate"}';end if;
 source:=jsonb_build_object('origin','ADMINISTRATIVE_ENTRY','input',p_input,'productId',p_product,'previousIdentity',to_jsonb(oldrow),
  'basis','OPERATOR_IDENTITY_DECISION','documentaryVerification','NOT_AUTOMATIC');
 a:=public.qa_canonical_identity_apply(idn,case when p_target is null then 'ENSURE' else 'LINK' end,p_target,p_actor,source,p_command);
 if exists(select from public.products where id is distinct from p_product and mmv_id=(a->>'mmvId')::uuid and model_year=(p_input->>'modelYear')::int)
 then raise exception 'MMV_PRODUCT_CONFLICT';end if;
 if oldrow.id is null then
  insert into public.products(brand,model,version,model_year,is_active,is_public,mmv_id) values(btrim(idn->>'brand'),btrim(idn->>'model'),btrim(idn->>'version'),
   (p_input->>'modelYear')::int,(p_input->>'isActive')::boolean,(p_input->>'isPublic')::boolean,(a->>'mmvId')::uuid) returning * into pr;
 else
  update public.products set brand=btrim(idn->>'brand'),model=btrim(idn->>'model'),version=btrim(idn->>'version'),
   model_year=(p_input->>'modelYear')::int,is_active=(p_input->>'isActive')::boolean,is_public=(p_input->>'isPublic')::boolean,mmv_id=(a->>'mmvId')::uuid
   where id=oldrow.id returning * into pr;
 end if;
 a:=a||jsonb_build_object('productId',pr.id::text,'status',case when oldrow.id is null then 'created' else 'updated' end);
 update public.qa_canonical_identity_events set product_id=pr.id,receipt=a where command_id=p_command;
 return a;
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_register_incremental_identity(p_identity jsonb, p_actor uuid, p_command uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if p_command is null or jsonb_typeof(p_identity) is distinct from 'object' then raise exception 'MMV_IDENTITY_INVALID';end if;
 return public.qa_canonical_identity_apply(p_identity,'ENSURE',null,p_actor,'{"origin":"MANUAL_INCREMENTAL"}'::jsonb,p_command);
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28_agent_enabled(p_profiles jsonb, p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case when public.qa_s28_controlled_agent(p_type) is null then true
    when not coalesce(p_profiles ? 'agentControls',false) then true
    when not (p_profiles->'agentControls' ? public.qa_s28_controlled_agent(p_type))
      then true
    else coalesce(p_profiles#>array['agentControls',public.qa_s28_controlled_agent(p_type)]='true'::jsonb,false)
  end
$function$
;

CREATE OR REPLACE FUNCTION public.qa_s28_brand_policy_reason(p qa_execution_policy_revisions, p_brand text, p_agent text, p_paid boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare b jsonb:=p.profiles#>array['brandControls',public.qa_s28f_key(p_brand)];
begin
  if p.paused then return 'GLOBAL_PAUSED'; end if;
  if p.mode='DISABLED' then return 'GLOBAL_DISABLED'; end if;
  if p.mode='SHADOW' then return 'SHADOW_PLAN_ONLY'; end if;
  if b is null or b->>'enabled' is distinct from 'true' then return 'BRAND_DISABLED'; end if;
  if not public.qa_s28_agent_enabled(p.profiles,p_agent) then return 'AGENT_DISABLED'; end if;
  return 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_watcher_chain_health()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with p as (select * from public.qa_execution_policy_revisions order by version desc limit 1),
 facts as (select
  (select max(created_at) from public.watcher_schedule_jobs) last_job,
  (select max(completed_at) from public.watcher_schedule_jobs where status='COMPLETED') last_collection,
  (select max(last_seen_at) from public.watcher_feed_items) last_feed,
  (select max(finished_at) from public.watcher_ai_revision_jobs where state='COMPLETED') last_analysis,
  (select count(*) from public.watcher_schedule_jobs where status in('QUEUED','RUNNING')) pending_jobs,
  (select count(*) from public.watcher_articles) articles,
  (select count(*) from public.watcher_article_revisions) revisions,
  (select count(*) from public.watcher_ai_revision_jobs where state='COMPLETED') analyses,
  (select count(*) from public.watcher_candidates) candidates,
  (select count(*) from public.watcher_hints) planner_hints,
  (select count(*) from public.qa_canonical_identity_events where origin='WATCHER_CONFIRMED_MM') canonical_handoffs)
 select jsonb_build_object('revision','WATCHER_CHAIN_V1','policyVersion',p.version,
 'agentEnabled',public.qa_s28_read_agent_control('WATCHER'),
 'status',case when p.paused then 'BLOCKED_PAUSED'
   when not public.qa_s28_read_agent_control('WATCHER') then 'BLOCKED_AGENT_DISABLED'
   when f.last_feed is null or f.last_feed<now()-interval '25 hours' then 'STALE_FEED'
   when coalesce((select max(id) from public.qa_watcher_scheduler_receipts where status='CANDIDATE_RECOVERY_PENDING'),0)
     > coalesce((select max(id) from public.qa_watcher_scheduler_receipts where status='CANDIDATE_RECOVERY_COMPLETED'),0)
     then 'CANDIDATE_RECOVERY_PENDING'
   when f.analyses<f.revisions then 'ANALYSIS_BACKLOG' else 'CURRENT' end,
 'lastJobAt',f.last_job,'lastCollectionAt',f.last_collection,'lastFeedAt',f.last_feed,
 'lastAnalysisAt',f.last_analysis,'pendingJobs',f.pending_jobs,'articles',f.articles,
 'revisions',f.revisions,'analyses',f.analyses,'candidates',f.candidates,
 'plannerHints',f.planner_hints,'canonicalHandoffs',f.canonical_handoffs,
 'recoveryCondition',case when not public.qa_s28_read_agent_control('WATCHER') then 'ENABLE_WATCHER_IN_FLIGHT_CONTROL'
 else 'SCHEDULED_COLLECTION_AND_BUDGETED_ANALYSIS' end,
 'historicalCoverage','CURRENT_FEED_ONLY_HISTORICAL_GAPS_REQUIRE_ARCHIVED_SOURCE') ||jsonb_build_object('schedule',public.qa_watcher_schedule_contract(),
 'analysisAdmission',case when public.qa_runtime_worker_ready('WATCHER_FLIGHT_V1') then 'INTEGRATED_GLOBAL_FLIGHT_PREFLIGHT' else 'AWAITING_INTEGRATED_WORKER' end,'analysisRecovery','SCHEDULE_AND_GLOBAL_BUDGET_ADMISSION') from p cross join facts f;
$function$
;

CREATE OR REPLACE FUNCTION public.qa_watcher_schedule_contract()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;cfg jsonb;w record;f integer;h integer;a boolean;reason text;slot timestamptz;next_slot timestamptz;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 cfg:=p.profiles#>'{agentSchedules,WATCHER}';f:=coalesce((cfg->>'frequency')::int,0);h:=coalesce((cfg->>'hour')::int,0);a:=coalesce((cfg->>'autoRun')::boolean,false);
 select last_at,scanned_at into w from public.qa_s28e_windows where agent='WATCHER' and last_at<=now()
 and scanned_at is not null and now()<last_at+interval '1 hour' and scanned_at<=now()
 and public.qa_s28_brand_policy_reason(p,brand,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 order by scanned_at desc limit 1;
 select min(next_at) into next_slot from public.qa_s28e_windows where agent='WATCHER'
 and public.qa_s28_brand_policy_reason(p,brand,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
 reason:=case when p.paused then 'BLOCKED_PAUSED'
 when p.mode not in('SUPERVISED','AUTONOMOUS') then 'BLOCKED_GLOBAL_MODE'
 when not public.qa_s28_read_agent_control('WATCHER') then 'BLOCKED_AGENT_DISABLED'
 when not exists(select from jsonb_object_keys(p.profiles->'brandControls') b where public.qa_s28_brand_policy_reason(p,b,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK') then 'BLOCKED_BRAND_SCOPE'
 when a then 'ELIGIBLE_AUTO_RUN'
 when w.scanned_at is not null then 'ELIGIBLE_SCHEDULE_WINDOW'
 when f=0 then 'SCHEDULE_DISABLED' else 'WAITING_SCHEDULE' end;
 if w.last_at is not null then slot:=w.last_at;
 elsif a and f in(1,2,3,4,6,8,12,24) then slot:=public.qa_s28e_next(now(),f,h)-make_interval(hours=>24/f);end if;
 return jsonb_build_object('revision','WATCHER_SCHEDULE_V2','policyVersion',p.version,'allowed',reason like 'ELIGIBLE_%',
 'status',reason,'autoRun',a,'frequency',f,'hour',h,'timezone','America/Sao_Paulo','nextAt',next_slot,'admissionWindow',slot);
end $function$
;

CREATE OR REPLACE FUNCTION public.watcher_text_ok(v text, max_length integer)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select v is not null and length(btrim(v)) > 0 and length(v)+length(regexp_replace(v,U&'[^\+010000-\+10FFFF]','','g')) <= max_length and v !~ '[[:cntrl:]]';
$function$

set check_function_bodies=on;

