-- QA 28D: classified official evidence in existing Brand/MMV jobs and canonical transaction.
CREATE OR REPLACE FUNCTION public.apply_catalog_mmvs(p_finding_id uuid, p_actor uuid, p_proposal jsonb, p_expected_fingerprint text)
 RETURNS SETOF catalog_mmvs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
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
  if p_actor is null then raise exception 'MMV_APPLY_NOT_ALLOWED'; end if;
  if auto_mode then
    if current_user<>'service_role' then raise exception 'MMV_AUTOMATIC_WORKER_REQUIRED'; end if;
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
      select * into existing from public.catalog_mmvs
        where market=v_market and identity_key=v_identity_key for update;
      if found then
        if existing.brand<>v_brand or existing.model<>v_model or existing.official_version_label is distinct from v_version
          or (item->>'resolvedMmvId' is not null and existing.id::text<>item->>'resolvedMmvId')
          then raise exception 'MMV_IDENTITY_KEY_COLLISION'; end if;
        auto_reused:=auto_reused+1;
      else
        if item->>'resolvedMmvId' is not null then raise exception 'MMV_CANONICAL_TARGET_STALE'; end if;
        insert into public.catalog_mmvs(market,identity_key,brand,model,official_version_label,
          body_style,powertrain_label,propulsion,engine_displacement,source_finding_id,last_confirmed_finding_id,created_by)
          values(v_market,v_identity_key,v_brand,v_model,v_version,null,null,null,null,f.id,f.id,p_actor)
          returning * into existing;
        auto_created:=auto_created+1;
      end if;
      auto_effects:=auto_effects||jsonb_build_array(jsonb_build_object('mmvId',existing.id,
        'effect',case when item->>'resolvedMmvId' is not null then 'REUSED' else 'CREATED' end,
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
    insert into public.catalog_mmvs (
      market, identity_key, brand, model, official_version_label,
      body_style, powertrain_label, propulsion, engine_displacement,
      source_finding_id, last_confirmed_finding_id, created_by
    )
    values (
      v_market, v_identity_key, btrim(v_brand), btrim(v_model), nullif(btrim(v_version), ''),
      v_body, v_powertrain, v_propulsion, v_displacement,
      f.id, f.id, p_actor
    )
    on conflict (market, identity_key) do update
      set last_confirmed_finding_id = excluded.last_confirmed_finding_id,
          updated_at = now()
    returning * into existing;
    if existing.brand is distinct from btrim(v_brand)
      or existing.model is distinct from btrim(v_model)
      or existing.official_version_label is distinct from nullif(btrim(v_version), '')
      or existing.body_style is distinct from v_body
      or existing.powertrain_label is distinct from v_powertrain
      or existing.propulsion is distinct from v_propulsion
      or existing.engine_displacement is distinct from v_displacement
    then raise exception 'MMV_IDENTITY_KEY_COLLISION'; end if;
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
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce((not exists(select from public.agent_jobs running where running.status='RUNNING' and running.id<>j.id)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or public.qa_s28_brand_policy_reason(p,j.brand,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end,
        not coalesce(((j.job_type in ('FIPE_DISCOVERY','SOURCE_MONITOR') or (((j.job_type='BRAND_CONNECTOR' and j.input->>'brandIdentitySourceRunId' in
          (select ar.id::text from public.agent_runs ar where ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market))
        or (j.job_type='MMV_DISCOVERY' and exists(select from public.agent_runs ar
          where ar.id::text=j.input->>'classifiedBrandRunId' and ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market
            and ar.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
            and ar.input->>'classificationFingerprint'=j.input#>>'{s28Planner,evidenceVersion}')))
        and j.brand='Ford' and j.market='BR' and j.input->>'provider'='classified-sources')) or (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand)))) or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence') or (j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and j.input->>'provider'='source-first')),false))
        ='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
    and public.qa_s28_agent_enabled(p.profiles,case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end)
    and (public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
      or (j.job_type in ('FIPE_DISCOVERY','SOURCE_MONITOR') or (((j.job_type='BRAND_CONNECTOR' and j.input->>'brandIdentitySourceRunId' in
          (select ar.id::text from public.agent_runs ar where ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market))
        or (j.job_type='MMV_DISCOVERY' and exists(select from public.agent_runs ar
          where ar.id::text=j.input->>'classifiedBrandRunId' and ar.agent_type='BRAND_CONNECTOR'
            and ar.status='COMPLETED' and ar.brand=j.brand and ar.market=j.market
            and ar.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
            and ar.input->>'classificationFingerprint'=j.input#>>'{s28Planner,evidenceVersion}')))
        and j.brand='Ford' and j.market='BR' and j.input->>'provider'='classified-sources')) or (j.job_type='BRAND_CONNECTOR' and j.input->>'provider'='deterministic-expansion'
        and j.input->>'brandSourceExpandRunId' in (select ar.id::text from public.agent_runs ar
          where ar.agent_type='BRAND_CONNECTOR' and ar.status='COMPLETED' and ar.market=j.market
            and upper(btrim(ar.brand))=upper(btrim(j.brand))))
      or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
      or (j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') and j.input->>'provider'='source-first')
      or (exists(select from public.qa_budget_policy where singleton and enabled)
        and exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status='PENDING'
          and r.amount_usd>0 and r.amount_usd<=p.agent_day_usd)))
    and case
    when p.profiles#>>'{priceBatch,status}'='OPEN' then public.qa_s28_price_batch_job_allowed(p,j)
    when j.input ? 'priceBatchApproval' then false
    when public.qa_s28_fipe_batch_open(p) then coalesce(public.qa_s28_fipe_batch_ready(p)
      and (j.job_type='FIPE_DISCOVERY' or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence')
        or (j.job_type in ('PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') and j.input->>'provider'='source-first'))
      and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        where coalesce(e->>'agent','FIPE_DISCOVERY')=j.job_type and e->>'mmvId'=j.input->>'mmvId')
      and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') or j.input->>'allowMyFallback'='false')
      and (j.job_type='SPEC_INTELLIGENCE' or public.qa_s28_fipe_batch_contains(p,j.input->>'mmvId',j.input#>>'{s28Planner,evidenceVersion}'))
      and (j.job_type in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') or j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(j.input#>>'{s28Planner,evidenceVersion}')))
      and (j.job_type<>'PRICE_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'hash'=j.input->>'expectedRequestHash'
          and e->>'wire'=j.input#>>'{frozenPrice,wire}' and e->'target'=j.input#>'{s28Planner,target}'
          and r->>'eligibility'='true' and r->>'evidenceVersion'=e->>'evidenceVersion'))
      and (j.job_type<>'SPEC_INTELLIGENCE' or exists(
        select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        cross join lateral public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',j.brand,e->'target',null) r
        where e->>'agent'=j.job_type and e->>'wire'=j.input#>>'{frozenSpec,wire}'
          and e->>'hash'=j.input->>'expectedRequestHash' and e->'target'=j.input#>'{s28Planner,target}'
          and public.qa_s28b_spec_source_entry_valid(e,true) and r->>'eligibility'='true'
          and r->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'))
      and not exists(select from public.agent_jobs other
        where other.id is distinct from j.id and other.status in ('QUEUED','RUNNING')),false)
    when j.input#>>'{s28Planner,batchApproval}' is not null then false
    when public.qa_s28_fipe_pilot_current(p) then coalesce(
      j.job_type='FIPE_DISCOVERY' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,policyRevision}'=p.version::text
      and j.input->>'mmvId'=p.profiles#>>'{fipePilot,mmvId}'
      and j.input#>>'{s28Planner,evidenceVersion}'=p.profiles#>>'{fipePilot,evidenceVersion}'
      and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(p.profiles#>>'{fipePilot,evidenceVersion}'))
      and j.input->>'allowMyFallback'='false',false)
    when j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.job_type='FIPE_DISCOVERY'
      then coalesce(not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
        and j.input#>>'{s28Planner,evidenceVersion}'=public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid)->>'evidenceVersion',false)
    else true end),false)
$function$
;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_job_blocks(p_jobs uuid[])
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_object_agg(j.id::text,case
    when public.qa_s28_job_start_allowed(latest.p,j) then null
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
$function$
;
CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare job_id uuid; p public.qa_execution_policy_revisions; review_job record;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb; connector record; monitor public.agent_jobs; handoff record;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  -- Consume incremental checkpoints in the existing Worker poll. No new queue.
  for review_job in
    select j.id,public.qa_s28b_replan_fingerprint(j) as checkpoint
    from public.agent_jobs j
    where j.job_type in ('PRODUCT_YEAR','FIPE_DISCOVERY') and j.status='COMPLETED'
      and j.run_id is not null and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input->>'mmvId' is not null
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
    exception when others then
      update public.agent_jobs set input=jsonb_set(jsonb_set(input,'{s28Planner,replanCheckpoint}',to_jsonb(review_job.checkpoint)),
        '{s28Planner,reviewReplanError}',jsonb_build_object('code',SQLSTATE,'stage','EVENT_REPLAN','checkpoint',review_job.checkpoint,'at',now())),
        updated_at=now() where id=review_job.id;
    end;
  end loop;
  -- Official classified evidence uses the same queue, switches and Worker poll.
  -- No connector activation or per-URL human approval is required within an already approved official origin.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs a where a.status='RUNNING' or
      (a.status='QUEUED' and public.qa_s28_job_start_allowed(p,a))) then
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
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then
    for m in
      select cm.* from public.catalog_mmvs cm
      cross join lateral (select public.qa_s28b_fipe_proposal(cm.id) as receipt) fp
      cross join lateral (select public.qa_s28b_stage_proposal('PRODUCT_YEAR',cm.brand,fp.receipt->'target',null) as receipt) yp
      where cm.market='BR' and cm.status='ACTIVE'
        and (public.qa_s28_brand_policy_reason(p,cm.brand,'FIPE_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
          or public.qa_s28_brand_policy_reason(p,cm.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
        and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=cm.id)
        and ((fp.receipt->>'eligibility'='ELIGIBLE' and not exists(select from public.agent_jobs prior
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
        if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then exit; end if;
      end loop;
      if exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then exit; end if;
    end loop;
  end if;

  -- Incremental deterministic Brand work uses the existing SOURCE_MONITOR transport.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job))) then
    select t.brand,c.id,c.fingerprint into connector
      from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
      where c.status='ACTIVE' and t.market='BR'
        and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR'
          and upper(btrim(j.brand))=upper(btrim(t.brand))
          and (j.status in ('RUNNING','QUEUED') or (j.created_at>now()-interval '24 hours'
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
  where j.status='QUEUED' and public.qa_s28_job_start_allowed(p,j)
  order by case j.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 when 'P2' then 2 else 3 end,j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_s28b_my_reuse_snapshot(p_mmv uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object('mmvId',m.id,'brand',m.brand,'sources',coalesce(s.sources,'[]'::jsonb)||coalesce(classified.sources,'[]'::jsonb))
  from public.catalog_mmvs m
  left join lateral (
    select jsonb_agg(jsonb_build_object('findingId',f.id,'runId',r.id,
      'candidate',c.value,'evidence',coalesce(e.items,'[]'::jsonb)) order by f.id,c.value::text) sources
    from public.agent_findings f join public.agent_runs r on r.id=f.run_id
    cross join lateral jsonb_array_elements(
      jsonb_build_array(f.payload->'structuredCandidate')||coalesce(f.payload->'resolvedVariants','[]'::jsonb)
    ) c(value)
    left join lateral (
      select jsonb_agg(jsonb_build_object('url',source_url,'title',title,'excerpt',excerpt,
        'evidenceType','OTHER_OFFICIAL','sourceKind','MANUFACTURER') order by id) items
      from public.agent_evidence where finding_id=f.id
    ) e on true
    where r.agent_type='MMV_DISCOVERY' and r.status='COMPLETED' and r.market='BR'
      and lower(btrim(r.brand))=lower(btrim(m.brand))
      and f.id in (m.source_finding_id,m.last_confirmed_finding_id)
      and jsonb_typeof(c.value)='object'
  ) s on true
  left join lateral (
    select jsonb_agg(c.value order by r.id,c.value::text) as sources
    from public.agent_runs r cross join lateral jsonb_array_elements(coalesce(r.input->'classifiedCandidates','[]')) c(value)
    where r.agent_type='MMV_DISCOVERY' and r.status='COMPLETED' and r.provider='classified-sources'
      and r.brand=m.brand and r.market=m.market and c.value#>>'{candidate,resolvedMmvId}'=m.id::text
      and c.value#>>'{candidate,modelYear}' is not null
  ) classified on true
  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';
$function$
;
