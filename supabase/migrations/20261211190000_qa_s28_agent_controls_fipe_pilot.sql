-- QA-only: versioned controls and an individually authorized deterministic FIPE.
create function public.qa_s28_controlled_agent(p_type text) returns text
language sql immutable set search_path='' as $$
  select case
    when p_type='MODEL_YEAR' then 'PRODUCT_YEAR'
    when p_type in ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER',
      'FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') then p_type
  end
$$;

create function public.qa_s28_agent_enabled(p_profiles jsonb,p_type text) returns boolean
language sql immutable set search_path='' as $$
  select case when public.qa_s28_controlled_agent(p_type) is null then true
    when not coalesce(p_profiles ? 'agentControls',false) then true
    when not (p_profiles->'agentControls' ? public.qa_s28_controlled_agent(p_type))
      then true
    else coalesce(p_profiles#>array['agentControls',public.qa_s28_controlled_agent(p_type)]='true'::jsonb,false)
  end
$$;

create function public.qa_s28_edit_agent_control(
  p_expected bigint,p_actor uuid,p_reason text,p_agent text,p_enabled boolean
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; v bigint; cfg jsonb; before_value boolean;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p.mode not in ('DISABLED','SHADOW') or not exists(select 1 from public.qa_budget_policy where singleton and not enabled)
  then raise exception 'COST_POLICY_EDIT_LOCKED'; end if;
  if public.qa_s28_controlled_agent(p_agent) is distinct from p_agent or p_agent is null
    or p_enabled is null or p_reason is null or length(btrim(p_reason)) not between 8 and 500
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  before_value:=public.qa_s28_agent_enabled(p.profiles,p_agent);
  if before_value=p_enabled then return p.version; end if;
  cfg:=coalesce(p.profiles->'agentControls','{}'::jsonb)||jsonb_build_object(p_agent,p_enabled);
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values (p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('agentControls',cfg,'agentControlChange',
      jsonb_build_object('previousRevision',p.version,'agent',p_agent,'before',before_value,'after',p_enabled)),
    p_actor,btrim(p_reason)) returning version into v;
  return v;
end $$;

-- The pilot is valid only on the revision that introduced this unique approval.
create function public.qa_s28_fipe_pilot_current(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $$
  select coalesce(p.mode='DISABLED' and not p.paused
    and public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    and (p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY')
    and exists(select from public.qa_budget_policy where singleton and not enabled)
    and p.version=(select min(r.version) from public.qa_execution_policy_revisions r
      where r.profiles#>>'{fipePilot,approval}'=p.profiles#>>'{fipePilot,approval}'),false)
$$;

create function public.qa_s28_authorize_fipe_pilot(
  p_expected bigint,p_actor uuid,p_approval uuid,p_mmv uuid,p_evidence text,p_reason text
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; v bigint; receipt jsonb;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_approval is null or p_mmv is null or not coalesce(p_evidence ~ '^[a-f0-9]{32}$',false)
    or p_reason is null or length(btrim(p_reason)) not between 8 and 500
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  if p.mode<>'DISABLED' or p.paused or p.global_slots<>1 or p.brand_slots<>1
    or public.qa_s28_fipe_pilot_current(p) or not public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY')
    or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY',false)
    or not exists(select from public.qa_budget_policy where singleton and not enabled)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.qa_execution_policy_revisions
      where profiles#>>'{fipePilot,approval}'=p_approval::text)
  then raise exception 'FIPE_PILOT_NOT_ISOLATED'; end if;
  receipt:=public.qa_s28b_fipe_proposal(p_mmv);
  if receipt->>'eligibility' is distinct from 'ELIGIBLE' or receipt->>'reviewBlocked' is distinct from 'false'
    or receipt->>'evidenceVersion' is distinct from p_evidence
    or nullif(btrim(receipt#>>'{target,model}'),'') is null
    or nullif(btrim(receipt#>>'{target,version}'),'') is null
  then raise exception 'FIPE_PILOT_STALE_EVIDENCE'; end if;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values (p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    p.profiles||jsonb_build_object('fipePilot',jsonb_build_object(
      'approval',p_approval,'mmvId',p_mmv,'evidenceVersion',p_evidence)),p_actor,btrim(p_reason))
  returning version into v;
  return v;
end $$;

create function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
  select public.qa_s28_agent_enabled(p.profiles,j.job_type)
    and case when public.qa_s28_fipe_pilot_current(p) then coalesce(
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
$$;

create function public.qa_s28_guard_agent_job() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions;
begin
  if new.status not in ('QUEUED','RUNNING') then return new; end if;
  if tg_op='UPDATE' then
    if new.status=old.status and new.job_type=old.job_type then return new; end if;
  end if;
  -- Legacy writers may already hold a row/table lock. Fail closed on contention.
  perform 1 from public.qa_budget_policy where singleton for update nowait;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not public.qa_s28_job_start_allowed(p,new) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
  return new;
end $$;
create trigger qa_s28_guard_agent_job before insert or update of status,job_type on public.agent_jobs
for each row execute function public.qa_s28_guard_agent_job();

-- Older NG scripts persist a run before paid vision and have no admission receipt.
create function public.qa_s28_guard_generation_run() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.run_mode='generation-pilot-qa' then
    raise exception 'GENERATION_PAID_ADMISSION_NOT_AVAILABLE';
  end if;
  return new;
end $$;
create trigger qa_s28_guard_generation_run before insert on public.agent_runs
for each row execute function public.qa_s28_guard_generation_run();

create or replace function public.claim_next_agent_job()
returns setof public.agent_jobs language plpgsql security definer set search_path='' as $$
declare job_id uuid; p public.qa_execution_policy_revisions;
begin
  if not exists(select from public.agent_jobs where status='QUEUED') then return; end if;
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  select j.id into job_id from public.agent_jobs j
  where j.status='QUEUED' and public.qa_s28_job_start_allowed(p,j)
  order by j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $$;

-- Lease-free consumers use this check at the start of their deterministic work.
create function public.qa_s28_read_agent_control(p_agent text) returns boolean
language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions;
begin
  perform 1 from public.qa_budget_policy where singleton for update nowait;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  return public.qa_s28_controlled_agent(p_agent) is not null
    and public.qa_s28_agent_enabled(p.profiles,p_agent) and not public.qa_s28_fipe_pilot_current(p);
end $$;

-- The legacy profile writer may replace planner settings but cannot change
-- administrative switches or mint/renew a deterministic approval.
create or replace function public.qa_s28_record_policy(
  p_expected bigint,p_profile jsonb,p_actor uuid,p_reason text
) returns bigint language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; next_version bigint; preserved jsonb;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  if not exists(select from public.profiles where id=p_actor and status='active'
    and lower(role::text) in ('admin','master')) then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p_expected is distinct from p.version then raise exception 'COST_POLICY_STALE'; end if;
  if jsonb_typeof(p_profile) is distinct from 'object' then raise exception 'COST_POLICY_PROFILE_INVALID'; end if;
  preserved := jsonb_strip_nulls(jsonb_build_object(
    'agentControls',p.profiles->'agentControls','agentControlChange',p.profiles->'agentControlChange',
    'fipePilot',p.profiles->'fipePilot'));
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values('SHADOW',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    (p_profile-array['agentControls','agentControlChange','fipePilot'])||preserved,p_actor,p_reason)
  returning version into next_version;
  return next_version;
end $$;


create or replace function public.qa_s28b_materialize_work(
  p_expected bigint,p_candidates jsonb,p_actor uuid,p_simulate boolean default true
)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  p public.qa_execution_policy_revisions; settings jsonb; candidate jsonb;
  scope jsonb; job public.agent_jobs; receipt jsonb; metadata jsonb;
  outcomes jsonb:='[]'; result text; mmv uuid; proposal_key text; job_id uuid;
  attempts int; max_attempts int; backoff_ms bigint; stage text; pilot boolean;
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
  pilot:=public.qa_s28_fipe_pilot_current(p);
  if not p_simulate and (p.mode<>'SUPERVISED' or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' is distinct from 'FIPE_DISCOVERY'
      or p_candidates#>>'{0,target,mmvId}' is distinct from p.profiles#>>'{fipePilot,mmvId}'
      or p_candidates#>>'{0,evidenceVersion}' is distinct from p.profiles#>>'{fipePilot,evidenceVersion}'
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
end $$;

create or replace function public.qa_s28b_can_start_fipe(p_job uuid)
returns boolean language sql stable security invoker set search_path='' as $$
  select exists (
    select 1 from public.agent_jobs j
    cross join lateral public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid) evidence
    cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) p
    where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
      and j.market='BR' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and public.qa_s28_job_start_allowed(p,j)
      and ((p.mode='SUPERVISED' and not p.paused) or public.qa_s28_fipe_pilot_current(p))
      and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
      and j.input#>>'{s28Planner,policyRevision}'=p.version::text
      and evidence->>'brand'=j.brand
      and evidence->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'
      and nullif(btrim(evidence#>>'{target,model}'),'') is not null
      and nullif(btrim(evidence#>>'{target,version}'),'') is not null
      and evidence->>'eligibility'='ELIGIBLE' and evidence->>'reviewBlocked'='false'
  );
$$;

create or replace function public.qa_s28_gate_openai_send(p_agent text,p_job uuid,p_scope text,p_hash text,p_count boolean default false)
returns text language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; decision text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
  decision:=case
    when p.version is null then 'POLICY_UNAVAILABLE'
    when p.paused or p.mode='DISABLED' then 'OFF'
    when p.mode='SHADOW' then 'SHADOW'
    when not public.qa_s28_agent_enabled(p.profiles,p_agent) then 'AGENT_DISABLED'
    when p.mode<>'SUPERVISED' then 'DISPATCHER_UNAVAILABLE'
    when p_count then case when exists (
      select 1 from public.qa_supervised_price_permits permit
      join public.agent_jobs j on j.id=permit.job_id and j.status='RUNNING'
      where permit.job_id=p_job and permit.policy_version=p.version
        and j.job_type='PRICE_INTELLIGENCE' and p_agent=j.job_type
    ) then 'COUNT_ALLOWED' else 'AUTHORIZATION_REQUIRED' end
    when not exists (
      select 1 from public.qa_execution_authorizations a
      join public.qa_supervised_price_permits permit on permit.job_id=a.job_id and permit.policy_version=p.version
      join public.agent_jobs j on j.id=a.job_id and j.status='RUNNING'
      join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
        and r.status='PENDING' and r.budget_key like 'qa:%'
      where a.job_id=p_job and a.policy_version=p.version and a.request_hash=p_hash
        and j.job_type=p_agent and a.maximum_usd<=r.amount_usd
    ) then 'AUTHORIZATION_REQUIRED'
    when exists(select 1 from public.qa_openai_send_decisions where job_id=p_job and result='ALLOWED')
      then 'ALREADY_ATTEMPTED'
    else 'ALLOWED'
  end;
  insert into public.qa_openai_send_decisions(agent,job_id,policy_version,scope,result)
  values(left(coalesce(p_agent,'UNKNOWN'),80),p_job,p.version,left(coalesce(p_scope,''),240),decision);
  return case when decision='COUNT_ALLOWED' then 'ALLOWED' else decision end;
end $$;

CREATE OR REPLACE FUNCTION public.watcher_ai_claim_revision()
 RETURNS TABLE(revision_id uuid, article_title text, article_excerpt text)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_revision uuid;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then return; end if;
 perform pg_advisory_xact_lock(24901027);
 -- Daily limit in Sao Paulo: 20 reservations * $0.05 maximum permitted cost per item = $1.
 -- Reservations are counted even if processing fails, avoiding repeated billable attempts.
 if (select count(*) from public.watcher_ai_revision_jobs
     where claimed_at >= (date_trunc('day',now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo')
       and claimed_at < ((date_trunc('day',now() at time zone 'America/Sao_Paulo') + interval '1 day') at time zone 'America/Sao_Paulo')) >= 20
 then return; end if;
 select r.id into v_revision
 from public.watcher_article_revisions r
 join public.watcher_feed_items i on i.id=r.feed_item_id
 where i.source_id='motor1-br-pilot'
 and not exists(select 1 from public.watcher_ai_revision_jobs j where j.revision_id=r.id)
 order by r.first_observed_at,r.id limit 1;
 if v_revision is null then return; end if;
 insert into public.watcher_ai_revision_jobs(revision_id,source_id,model)
 values(v_revision,'motor1-br-pilot','gpt-5.4-mini')
 on conflict do nothing;
 if not found then return; end if;
 return query select r.id,r.item_payload->>'title',r.item_payload->>'excerpt'
 from public.watcher_article_revisions r where r.id=v_revision;
end $function$;

CREATE OR REPLACE FUNCTION public.watcher_claim_schedule_job()
 RETURNS SETOF watcher_schedule_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_id uuid;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then return; end if;
 select id into v_id from public.watcher_schedule_jobs where status='QUEUED'
 order by window_utc,id for update skip locked limit 1;
 if v_id is null then return; end if;
 return query update public.watcher_schedule_jobs
 set status='RUNNING',claimed_at=now()
 where id=v_id and status='QUEUED' returning *;
end $function$;

CREATE OR REPLACE FUNCTION public.watcher_claim_source(p_source_id text, p_owner text, p_ttl_seconds integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
end $function$;

CREATE OR REPLACE FUNCTION public.watcher_enqueue_schedule_job(p_source_id text, p_window_utc timestamp with time zone)
 RETURNS TABLE(job_id uuid, inserted boolean)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_id uuid;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
 if p_source_id is distinct from 'motor1-br-pilot' or p_window_utc is null
 or extract(hour from p_window_utc at time zone 'UTC') not in (11,23)
 or extract(minute from p_window_utc at time zone 'UTC') <> 0
 or p_window_utc > now() + interval '2 minutes'
 or p_window_utc < now() - interval '4 hours' then
   raise exception 'WATCHER_SCHEDULE_WINDOW_REJECTED';
 end if;
 insert into public.watcher_schedule_jobs(source_id,window_utc)
 values(p_source_id,p_window_utc)
 on conflict (source_id,window_utc) do nothing
 returning id into v_id;
 if v_id is not null then
   return query select v_id,true;
 else
   return query select w.id,false from public.watcher_schedule_jobs w
     where w.source_id=p_source_id and w.window_utc=p_window_utc;
 end if;
end $function$;

revoke all on function public.qa_s28_edit_agent_control(bigint,uuid,text,text,boolean),
  public.qa_s28_authorize_fipe_pilot(bigint,uuid,uuid,uuid,text,text),
  public.qa_s28_read_agent_control(text),
  public.qa_s28_guard_agent_job(),public.claim_next_agent_job()
from public,anon,authenticated;
grant execute on function public.qa_s28_edit_agent_control(bigint,uuid,text,text,boolean),
  public.qa_s28_authorize_fipe_pilot(bigint,uuid,uuid,uuid,text,text),
  public.qa_s28_read_agent_control(text),public.claim_next_agent_job()
to service_role;
