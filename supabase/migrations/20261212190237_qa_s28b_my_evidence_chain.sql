-- QA only. Extend the existing FIPE batch/planner to zero-provider MY evidence reuse.
-- No new queue, financial ledger, administrative switch or provider authorization.
create function public.qa_s28b_my_reuse_snapshot(p_mmv uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
  select jsonb_build_object('mmvId',m.id,'brand',m.brand,'sources',coalesce(s.sources,'[]'::jsonb))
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
  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';
$$;

create function public.qa_s28b_read_my_job(p_job uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
  select public.qa_s28b_my_reuse_snapshot(m.id)||jsonb_build_object(
    'evidenceVersion',receipt->>'evidenceVersion')
  from public.agent_jobs j join public.catalog_mmvs m on m.id=(j.input->>'mmvId')::uuid
  cross join lateral public.qa_s28b_stage_proposal('PRODUCT_YEAR',j.brand,j.input#>'{s28Planner,target}',null) receipt
  cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) p
  where j.id=p_job and j.job_type='PRODUCT_YEAR' and j.status='RUNNING'
    and j.input->>'provider'='reused-evidence'
    and public.qa_s28_job_start_allowed(p,j)
    and receipt->>'eligibility'='true'
    and receipt->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}';
$$;

-- Reassess existing downstream contracts after a real MY completion.
-- Persist the read-only decision in the existing job; human review is never applied here.
create function public.qa_s28b_reassess_completed_job(p_job uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs; m public.catalog_mmvs; next_stages jsonb:='[]'; pr record; receipt jsonb;
begin
  select * into strict j from public.agent_jobs where id=p_job for update;
  if j.status<>'COMPLETED' or j.job_type not in ('PRODUCT_YEAR','FIPE_DISCOVERY')
    or j.run_id is null then raise exception 'AGENT_COMPLETED_JOB_REQUIRED'; end if;
  select * into strict m from public.catalog_mmvs where id=(j.input->>'mmvId')::uuid;
  for pr in select id,model_year from public.products where mmv_id=m.id and is_active order by id loop
    for receipt in select public.qa_s28b_stage_proposal(stage,m.brand,jsonb_build_object(
      'mmvId',m.id,'model',m.model,'version',m.official_version_label,
      'productId',pr.id::text,'modelYear',pr.model_year),null)||jsonb_build_object('agent',stage)
      from unnest(array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) stage loop
      next_stages:=next_stages||jsonb_build_array(receipt);
    end loop;
  end loop;
  if next_stages='[]'::jsonb then next_stages:=jsonb_build_array(jsonb_build_object(
    'reason','CANONICAL_MY_REVIEW_REQUIRED','mmvId',m.id,'materialized',false)); end if;
  update public.agent_jobs set input=jsonb_set(input,'{s28Planner,downstream}',next_stages) where id=j.id;
  return next_stages;
end $$;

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

CREATE OR REPLACE FUNCTION public.qa_s28_fipe_batch_ready(p qa_execution_policy_revisions)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(public.qa_s28_fipe_batch_open(p) and p.mode='DISABLED' and not p.paused
    and p.global_slots=1 and p.brand_slots=1 and public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
    and not exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
      where not public.qa_s28_agent_enabled(p.profiles,coalesce(e->>'agent','FIPE_DISCOVERY'))
        or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? coalesce(e->>'agent','FIPE_DISCOVERY'),false))
    and exists(select from public.qa_budget_policy where singleton and not enabled),false)
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select public.qa_s28_agent_enabled(p.profiles,j.job_type)
    and case
    when p.profiles#>>'{priceBatch,status}'='OPEN' then public.qa_s28_price_batch_job_allowed(p,j)
    when j.input ? 'priceBatchApproval' then false
    when public.qa_s28_fipe_batch_open(p) then coalesce(public.qa_s28_fipe_batch_ready(p)
      and (j.job_type='FIPE_DISCOVERY' or (j.job_type='PRODUCT_YEAR' and j.input->>'provider'='reused-evidence'))
      and exists(select from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') e
        where coalesce(e->>'agent','FIPE_DISCOVERY')=j.job_type and e->>'mmvId'=j.input->>'mmvId')
      and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'
      and (j.job_type='PRODUCT_YEAR' or j.input->>'allowMyFallback'='false')
      and public.qa_s28_fipe_batch_contains(p,j.input->>'mmvId',j.input#>>'{s28Planner,evidenceVersion}')
      and (j.job_type='PRODUCT_YEAR' or j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||
        (j.input->>'mmvId')||':'||(j.input#>>'{s28Planner,evidenceVersion}')))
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
      then coalesce(not p.paused and p.mode='SUPERVISED'
        and j.input#>>'{s28Planner,policyRevision}'=p.version::text,false)
    else true end
$function$;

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
  attempts int; max_attempts int; backoff_ms bigint; stage text; pilot boolean; batch boolean;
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
  if not p_simulate and (p.mode<>'SUPERVISED' or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' not in ('FIPE_DISCOVERY','PRODUCT_YEAR')
      or (case when batch then not public.qa_s28_fipe_batch_contains(p,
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
    if not public.qa_s28_agent_enabled(p.profiles,stage) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    if not coalesce(settings->'enabledStages' ? stage,false) then
      raise exception 'PLANNER_STAGE_DISABLED'; end if;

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
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_jobs a where a.job_type=stage and a.market='BR'
          and a.status in ('RUNNING','QUEUED') and a.input->>'mmvId'=scope#>>'{target,mmvId}') then 'ALREADY_ACTIVE'
        when coalesce((settings#>>'{limitsByStage,PRODUCT_YEAR,maximumExposureUsd}')::numeric,-1)<>0
          or settings#>>'{limitsByStage,PRODUCT_YEAR,maxAttempts}' is distinct from '1'
          then 'LIMITS_NOT_CONFIGURED'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,
          'idempotencyKey',candidate->>'idempotencyKey','target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,
          'priority',candidate->>'priority','reason','MY_REUSE_EXISTING_EVIDENCE','attempts',1,'actorId',p_actor);
        if batch then metadata:=metadata||jsonb_build_object('batchApproval',p.profiles#>>'{fipePilot,approval}'); end if;
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR',(select brand from public.catalog_mmvs where id=(scope#>>'{target,mmvId}')::uuid),
          jsonb_build_object('mmvId',scope#>>'{target,mmvId}','provider','reused-evidence','s28Planner',metadata),p_actor)
        returning id into job_id;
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
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_authorize_fipe_batch(p_expected bigint, p_actor uuid, p_approval uuid, p_entries jsonb, p_reason text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; v bigint; item jsonb; receipt jsonb; stage text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
    or jsonb_typeof(p_entries) is distinct from 'array'
  then raise exception 'FIPE_BATCH_INVALID'; end if;
  if jsonb_array_length(p_entries) not between 1 and 11
    or (select count(distinct e->>'mmvId') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries)
  then raise exception 'FIPE_BATCH_INVALID'; end if;
  if p.mode not in ('DISABLED','SHADOW') or not p.paused or p.global_slots<>1 or p.brand_slots<>1
    or public.qa_s28_fipe_batch_open(p)
    or not public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY',false)
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.agent_spend_reservations where budget_key like 'qa:%' and status='PENDING')
    or exists(select from public.qa_supervised_price_permits where policy_version=p.version)
    or exists(select from public.qa_execution_policy_revisions where profiles#>>'{fipePilot,approval}'=p_approval::text)
  then raise exception 'FIPE_BATCH_NOT_ISOLATED'; end if;
  for item in select value from jsonb_array_elements(p_entries) loop
    if not coalesce(item->>'mmvId' ~ '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$',false)
      or not coalesce(item->>'evidenceVersion' ~ '^[a-f0-9]{32}$',false)
    then raise exception 'FIPE_BATCH_INVALID_ENTRY'; end if;
    stage:=coalesce(item->>'agent','FIPE_DISCOVERY');
    if stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR')
      or not public.qa_s28_agent_enabled(p.profiles,stage)
      or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false)
    then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    receipt:=public.qa_s28b_fipe_proposal((item->>'mmvId')::uuid);
    if stage='PRODUCT_YEAR' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',receipt->'target',null);
      if receipt->>'eligibility' is distinct from 'true' then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
      receipt:=receipt||jsonb_build_object('eligibility','ELIGIBLE','reviewBlocked',false);
    end if;
    if not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false)
      or receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion'
      or receipt->>'eligibility' is distinct from 'ELIGIBLE'
      or receipt->>'reviewBlocked' is distinct from 'false'
      or nullif(btrim(receipt#>>'{target,model}'),'') is null
      or nullif(btrim(receipt#>>'{target,version}'),'') is null
    then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',false,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('fipePilot',jsonb_build_object(
      'kind','BATCH','status','OPEN','approval',p_approval,'actorId',p_actor,'entries',p_entries)),
    p_actor,btrim(p_reason)) returning version into v;
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_advance_fipe_batch(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  item jsonb; receipt jsonb; proposal jsonb; response jsonb; outcomes jsonb:='[]';
  approval text:=p.profiles#>>'{fipePilot,approval}';
  actor uuid:=(p.profiles#>>'{fipePilot,actorId}')::uuid;
  prior public.agent_jobs; recover public.agent_jobs; outcome text; scope_id text; stage text;
begin
  if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
  then return; end if;
  for item in select value from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') loop
    scope_id:=item->>'mmvId';
    stage:=coalesce(item->>'agent','FIPE_DISCOVERY');
    select * into prior from public.agent_jobs j where j.job_type=stage
      and j.input#>>'{s28Planner,batchApproval}'=approval and j.input->>'mmvId'=scope_id;
    if prior.id is not null then
      outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'jobId',prior.id,
        'outcome',prior.status,'runId',prior.run_id,'error',prior.error));
      continue;
    end if;
    receipt:=public.qa_s28b_fipe_proposal(scope_id::uuid);
    if stage='PRODUCT_YEAR' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',receipt->'target',null);
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility',
        case when receipt->>'eligibility'='true' then 'ELIGIBLE' else receipt->>'reason' end);
    end if;
    outcome:=case
      when receipt is null or not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false) then 'SCOPE_CHANGED'
      when receipt->>'reviewBlocked' is distinct from 'false' then 'REVIEW_BLOCKED'
      when receipt->>'eligibility' is distinct from 'ELIGIBLE' then 'NO_LONGER_ELIGIBLE'
      when receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion' then 'STALE_EVIDENCE'
    end;
    if outcome is null and stage='PRODUCT_YEAR' then
      proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','state','READY',
        'priority','P1','reason','AUTHORIZED_EXISTING_EVIDENCE_REUSE',
        'idempotencyKey',encode(sha256(convert_to('s28b:BR:PRODUCT_YEAR:'||scope_id||':'||
          (item->>'evidenceVersion'),'UTF8')),'hex'),'target',receipt->'target','brand',upper(receipt->>'brand'),
        'evidenceVersion',item->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
      response:=public.qa_s28b_materialize_work(p.version,proposal,actor,false);
      outcome:=response#>>'{outcomes,0,outcome}';
      if outcome='MATERIALIZED' then return; end if;
    end if;
    if outcome is null then
      -- Reuse the same job for at most one recovery across approved batches.
      -- Generic errors and already recorded runs cannot be safely replayed.
      select j.* into recover from public.agent_jobs j
      where j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.status='FAILED' and j.run_id is null
        and j.input->>'allowMyFallback'='false'
        and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
        and j.input#>>'{s28Planner,attempts}'='1'
        and j.input#>>'{s28Planner,scopeKey}'=md5('s28b:BR:FIPE_DISCOVERY:'||scope_id||':'||(item->>'evidenceVersion'))
        and j.error->>'code' in ('FIPE_HTTP_502','FIPE_HTTP_503','FIPE_HTTP_504','FIPE_REQUEST_TIMEOUT','FIPE_NETWORK_TRANSIENT')
        and exists(select from public.qa_execution_policy_revisions old
          cross join lateral jsonb_array_elements(old.profiles#>'{fipePilot,outcomes}') as previous(entry)
          where old.profiles#>>'{fipePilot,approval}'=j.input#>>'{s28Planner,batchApproval}'
            and old.profiles#>>'{fipePilot,status}'='CLOSED'
            and previous.entry->>'jobId'=j.id::text and previous.entry->>'outcome'='FAILED')
        and not exists(select from public.agent_spend_reservations a where a.job_id=j.id)
        and not exists(select from public.agent_runs ar where ar.input->>'jobId'=j.id::text)
      for update;
      if found then
        update public.agent_jobs j set status='QUEUED',claimed_at=null,completed_at=null,updated_at=now(),
          error=null,input=jsonb_set(j.input,'{s28Planner}',(j.input->'s28Planner')||jsonb_build_object(
            'batchApproval',approval,'policyRevision',p.version,'attempts',2,'actorId',actor,
            'recovery',jsonb_build_object('previousApproval',j.input#>>'{s28Planner,batchApproval}',
              'failedAt',j.completed_at,'error',j.error)))
        where j.id=recover.id;
        return;
      end if;
      proposal:=jsonb_build_array(jsonb_build_object(
        'agent','FIPE_DISCOVERY','market','BR','state','READY','priority',
        p.profiles#>>'{brandPlanner,priorityByStage,FIPE_DISCOVERY}','reason','AUTHORIZED_FIPE_BATCH',
        'idempotencyKey',encode(sha256(convert_to('s28b:BR:FIPE_DISCOVERY:'||scope_id||':'||
          (item->>'evidenceVersion'),'UTF8')),'hex'),
        'target',receipt->'target','brand',upper(receipt->>'brand'),
        'evidenceVersion',item->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
      response:=public.qa_s28b_materialize_fipe(p.version,proposal,actor,false);
      outcome:=response#>>'{outcomes,0,outcome}';
      if outcome='MATERIALIZED' then return; end if;
      if outcome is null then raise exception 'FIPE_BATCH_MATERIALIZATION_RESULT_MISSING'; end if;
    end if;
    outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'outcome',outcome));
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    jsonb_set(p.profiles,'{fipePilot}',p.profiles->'fipePilot'||jsonb_build_object(
      'status','CLOSED','outcomes',outcomes,'closedAt',clock_timestamp())),
    actor,'FIPE/MY determinístico: fechamento automático do escopo autorizado');
end $function$;

revoke all on function public.qa_s28b_my_reuse_snapshot(uuid),public.qa_s28b_read_my_job(uuid),
  public.qa_s28b_reassess_completed_job(uuid) from public,anon,authenticated;
grant execute on function public.qa_s28b_my_reuse_snapshot(uuid),public.qa_s28b_read_my_job(uuid),
  public.qa_s28b_reassess_completed_job(uuid) to service_role;

