-- QA only. Add a scoped planner entry to the existing dispatch path.
create function public.qa_s28b_fipe_proposal(p_mmv uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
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
    left join lateral (
      select ar.id,ar.decision from public.agent_reviews ar
      where ar.finding_id=f.id order by ar.created_at desc,ar.id desc limit 1
    ) r on true
    left join public.agent_review_cases c on c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text
    where f.requires_review and f.finding_type !~ '^(SPEC_|PRICE_)' and (
      f.subject->>'mmvId'=m.id::text or f.subject_key=m.id::text
    )
  ) reviews
  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';
$$;

-- Recompute stage-specific evidence. A supplied receipt is a lookup key, not approval.
create function public.qa_s28b_stage_proposal(p_agent text,p_brand text,p_target jsonb,p_handoff uuid default null)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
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
    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt);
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
end $$;

create function public.qa_s28b_record_planner_policy(
  p_expected bigint,p_settings jsonb,p_actor uuid,p_reason text
)
returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; v bigint; entry record;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if not p.paused or p.mode not in ('DISABLED','SHADOW') then
    raise exception 'PLANNER_POLICY_MUST_BE_PAUSED';
  end if;
  if jsonb_typeof(p_settings) is distinct from 'object'
    or jsonb_typeof(p_settings->'enabledStages') is distinct from 'array'
    or jsonb_typeof(p_settings->'priorityByStage') is distinct from 'object'
    or jsonb_typeof(p_settings->'limitsByStage') is distinct from 'object'
    or not coalesce((p_settings->>'agePromotionMs') ~ '^[1-9][0-9]{0,11}$',false)
    or not coalesce((p_settings->>'maxBatchSize') ~ '^[1-9][0-9]?$' and
      (p_settings->>'maxBatchSize')::int <= 20,false)
  then raise exception 'PLANNER_POLICY_INVALID'; end if;
  if exists(select 1 from jsonb_array_elements_text(p_settings->'enabledStages') stage where stage not in
    ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'))
    or exists(select 1 from unnest(array[
      'WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'
    ]) stage where coalesce(p_settings->'priorityByStage'->>stage,'') not in ('P0','P1','P2','P3'))
  then raise exception 'PLANNER_POLICY_INVALID'; end if;
  for entry in select key,value from jsonb_each(p_settings->'limitsByStage') loop
    if entry.key not in ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
      or jsonb_typeof(entry.value) is distinct from 'object'
      or not coalesce(entry.value->>'maxAttempts' ~ '^[1-9][0-9]?$'
        and entry.value->>'retryDelayMs' ~ '^[0-9]{1,12}$'
        and entry.value->>'maxInputTokens' ~ '^[0-9]{1,9}$'
        and entry.value->>'maxOutputTokens' ~ '^[0-9]{1,9}$'
        and entry.value->>'maximumExposureUsd' ~ '^[0-9]+(\.[0-9]+)?$'
        and (entry.value->>'maximumExposureUsd')::numeric<=p.agent_day_usd,false)
    then raise exception 'PLANNER_POLICY_INVALID'; end if;
  end loop;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
  values('SHADOW',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    jsonb_set(p.profiles,'{brandPlanner}',p_settings),p_actor,p_reason)
  returning version into v;
  return v;
end $$;

create unique index agent_jobs_s28b_proposal_unique
  on public.agent_jobs(job_type,(input->'s28Planner'->>'scopeKey'))
  where input->'s28Planner'->>'scopeKey' is not null;

-- Covers competing calls through the legacy FIPE dispatcher too.
create unique index agent_jobs_s28b_fipe_active_mmv_unique
  on public.agent_jobs(market,(input->>'mmvId'))
  where job_type='FIPE_DISCOVERY' and status in ('QUEUED','RUNNING') and input->>'mmvId' is not null;

create function public.qa_s28b_materialize_work(
  p_expected bigint,p_candidates jsonb,p_actor uuid,p_simulate boolean default true
)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  p public.qa_execution_policy_revisions; settings jsonb; candidate jsonb;
  scope jsonb; job public.agent_jobs; receipt jsonb; metadata jsonb;
  outcomes jsonb:='[]'; result text; mmv uuid; proposal_key text; job_id uuid;
  attempts int; max_attempts int; backoff_ms bigint; stage text;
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
  if not p_simulate and (p.mode<>'SUPERVISED' or p.paused) then
    raise exception 'PLANNER_MATERIALIZATION_DISABLED'; end if;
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
    if not coalesce(settings->'enabledStages' ? stage,false) then
      raise exception 'PLANNER_STAGE_DISABLED'; end if;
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
      elsif job.id is not null and (job.status<>'FAILED' or attempts>=max_attempts) then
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
        if job.id is null then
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
end $$;

-- Compatibility for the first FIPE-only integration.
create function public.qa_s28b_materialize_fipe(p_expected bigint,p_candidates jsonb,p_actor uuid,p_simulate boolean default true)
returns jsonb language sql security invoker set search_path='' as $$
  select public.qa_s28b_materialize_work(p_expected,p_candidates,p_actor,p_simulate);
$$;

create function public.qa_s28b_can_start_fipe(p_job uuid)
returns boolean language sql stable security invoker set search_path='' as $$
  select exists (
    select 1 from public.agent_jobs j
    cross join lateral public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid) evidence
    cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) p
    where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
      and j.market='BR' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and p.mode='SUPERVISED' and not p.paused
      and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
      and j.input#>>'{s28Planner,policyRevision}'=p.version::text
      and evidence->>'brand'=j.brand
      and evidence->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'
      and nullif(btrim(evidence#>>'{target,model}'),'') is not null
      and nullif(btrim(evidence#>>'{target,version}'),'') is not null
      and evidence->>'eligibility'='ELIGIBLE' and evidence->>'reviewBlocked'='false'
  );
$$;

revoke all on function public.qa_s28b_fipe_proposal(uuid),
  public.qa_s28b_stage_proposal(text,text,jsonb,uuid),
  public.qa_s28b_record_planner_policy(bigint,jsonb,uuid,text),
  public.qa_s28b_materialize_work(bigint,jsonb,uuid,boolean),
  public.qa_s28b_materialize_fipe(bigint,jsonb,uuid,boolean),
  public.qa_s28b_can_start_fipe(uuid) from public,anon,authenticated;
grant execute on function public.qa_s28b_fipe_proposal(uuid),
  public.qa_s28b_stage_proposal(text,text,jsonb,uuid),
  public.qa_s28b_record_planner_policy(bigint,jsonb,uuid,text),
  public.qa_s28b_materialize_work(bigint,jsonb,uuid,boolean),
  public.qa_s28b_materialize_fipe(bigint,jsonb,uuid,boolean),
  public.qa_s28b_can_start_fipe(uuid) to service_role;
