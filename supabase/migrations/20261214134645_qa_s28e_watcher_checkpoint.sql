-- Preserve the existing RSS consumer and its single global source lease.
-- Old cron callers can acknowledge only a real window released by Flight Control.
create or replace function public.watcher_enqueue_schedule_job(p_source_id text,p_window_utc timestamptz)
returns table(job_id uuid,inserted boolean) language plpgsql set search_path='' as $$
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
end $$;

create or replace function public.watcher_claim_schedule_job()
returns setof public.watcher_schedule_jobs language plpgsql set search_path='' as $$
declare v_id uuid;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 if not public.qa_s28_read_agent_control('WATCHER')
   or exists(select from public.agent_jobs where status='RUNNING')
   or exists(select from public.watcher_schedule_jobs where status='RUNNING')
 then return;end if;
 select j.id into v_id from public.watcher_schedule_jobs j
 where j.status='QUEUED' and j.source_id='motor1-br-pilot' and exists(
   select from public.qa_s28e_windows w where w.agent='WATCHER' and w.scanned_at is not null
    and w.last_at=j.window_utc and now()<w.last_at+interval '1 hour')
 order by j.window_utc desc limit 1 for update skip locked;
 if v_id is null then return;end if;
 return query update public.watcher_schedule_jobs set status='RUNNING',claimed_at=now()
    where id=v_id and status='QUEUED' returning *;
end $$;

CREATE OR REPLACE FUNCTION public.qa_s28b_can_start_fipe(p_job uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.agent_jobs j
    cross join lateral public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid) evidence
    cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) p
    where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
      and j.market='BR' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and public.qa_s28_job_start_allowed(p,j)
      and ((p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused) or public.qa_s28_fipe_pilot_current(p) or public.qa_s28_fipe_batch_ready(p))
      and (not public.qa_s28_fipe_pilot_current(p) or public.qa_s28_fipe_batch_ready(p) or j.input#>>'{s28Planner,policyRevision}'=p.version::text)
      and evidence->>'brand'=j.brand
      and evidence->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'
      and nullif(btrim(evidence#>>'{target,model}'),'') is not null
      and nullif(btrim(evidence#>>'{target,version}'),'') is not null
      and evidence->>'eligibility'='ELIGIBLE' and evidence->>'reviewBlocked'='false'
  );
$function$;

-- Recompute only after a dependency change, a policy change or a new window.
alter table public.qa_s28e_windows add column planner_checkpoint text;
create function public.qa_s28e_checkpoint(p public.qa_execution_policy_revisions) returns text
language sql stable set search_path='' as $$
 select md5(jsonb_build_array(p.version,
  (select max(scanned_at) from public.qa_s28e_windows),
  (select max(updated_at) from public.agent_jobs),
  (select max(updated_at) from public.catalog_mmvs),
  (select max(updated_at) from public.catalog_mmv_model_years),
  (select max(updated_at) from public.catalog_mmv_fipe_mappings),
  (select max(updated_at) from public.products),
  (select max(updated_at) from public.agent_spec_source_validities),
  (select max(updated_at) from public.agent_review_cases),
  (select max(created_at) from public.agent_reviews),
  (select max(created_at) from public.agent_findings),
  (select max(completed_at) from public.agent_runs),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_mapping_candidates),
  (select max(greatest(created_at,reviewed_at)) from public.agent_fipe_model_year_candidates),
  date_trunc('hour',now()))::text)
$$;
revoke all on function public.qa_s28e_checkpoint(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
create function public.qa_s28e_verified_specs(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare doc record; t jsonb; wire text; h text; k text; scope jsonb;
begin
 if public.qa_s28_brand_policy_reason(p,'Ford','SPEC_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then return;end if;
 for doc in select pr.id,pr.mmv_id,pr.model,pr.version,pr.model_year,v.id validity,r.id source,r.summary->'snapshot' snap
   from public.agent_spec_source_validities v join public.agent_runs r on r.id=v.source_run_id
   join public.products pr on pr.mmv_id=v.mmv_id and pr.model_year=v.valid_from_my and pr.version=v.version_label
   where v.brand='Ford' and v.market='BR' and v.status='VERIFIED' and pr.is_active and pr.brand='Ford'
    and r.status='COMPLETED' and r.run_mode='OFFICIAL_SPEC_SOURCE_BINDING'
    and r.summary#>>'{snapshot,manifest,revision}'='FORD_VERIFIED_DOCUMENT_V1'
    and not exists(select from public.agent_jobs j where j.job_type='SPEC_INTELLIGENCE'
      and j.input#>>'{s28Planner,target,productId}'=pr.id::text and (j.status in ('RUNNING','QUEUED')
        or j.input->>'specSourceValidityId'=v.id::text or exists(select from public.agent_spend_reservations sr
        where sr.job_id=j.id and sr.status in ('UNKNOWN','PENDING'))))
   order by pr.id
 loop
  t:=jsonb_build_object('mmvId',doc.mmv_id,'productId',doc.id::text,'model',doc.model,'version',doc.version,'modelYear',doc.model_year);
  scope:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE','FORD',t,null);
  if scope->>'eligibility' is distinct from 'true' then continue;end if;
  wire:=jsonb_build_object('kind','SPEC_SOURCE_FIRST','brand','Ford','market','BR','target',t,
    'maximumUsd',0,'maximumProviderCalls',0,'extractionRevision','FORD_VERIFIED_DOCUMENT_V1',
    'sourceValidityId',doc.validity,'sourceRunId',doc.source,'manifest',doc.snap->'manifest',
    'technicalSha256',doc.snap->>'technicalSha256','pdfSha256',doc.snap->>'pdfSha256',
    'rasterClaimsHash',doc.snap#>>'{manifest,hash}')::text;
  h:=encode(sha256(convert_to(wire,'UTF8')),'hex');
  if not public.qa_s28b_spec_source_entry_valid(jsonb_build_object('agent','SPEC_INTELLIGENCE',
    'mmvId',doc.mmv_id,'target',t,'wire',wire,'hash',h),true) then continue;end if;
  k:=md5(jsonb_build_array('SPEC_INTELLIGENCE',scope->'brand',t,doc.snap->>'technicalSha256',doc.snap->>'pdfSha256')::text);
  if exists(select from public.agent_jobs j where j.job_type='SPEC_INTELLIGENCE' and j.input#>>'{s28Planner,scopeKey}'=k) then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
  values('SPEC_INTELLIGENCE','QUEUED','BR','Ford',jsonb_build_object('provider','source-first','mmvId',doc.mmv_id,
    'specSourceFirst',true,'specSourceValidityId',doc.validity,'expectedRequestHash',h,'frozenSpec',jsonb_build_object('wire',wire),
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',k,'target',t,'priority','P2',
    'policyRevision',p.version,'attempts',1,'reason','SPEC_SOURCE_FIRST_ZERO_PROVIDER','evidenceVersion',scope->>'evidenceVersion')),p.actor_id);
 end loop;
end $$;
revoke all on function public.qa_s28e_verified_specs(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare checkpoint text; job_id uuid; p public.qa_execution_policy_revisions; review_job record;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb; connector record; monitor public.agent_jobs; handoff record;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') then
    perform public.qa_s28e_tick(p);
    if exists(select from public.qa_s28e_windows where agent='WATCHER' and scanned_at=now()) then
      perform public.watcher_enqueue_schedule_job('motor1-br-pilot',last_at)
        from (select distinct last_at from public.qa_s28e_windows where agent='WATCHER' and scanned_at=now()) slots;
    end if;
  end if;
  if (p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS')) and not public.qa_s28_fipe_batch_open(p)
    and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  -- A running job owns the single slot. Its completion wakes the next pass.
  if exists(select from public.agent_jobs where status='RUNNING') then return;end if;
  if exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
  if not p.paused and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then
    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j)) then return; end if;
  end if;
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
    perform public.qa_s28e_verified_specs(p);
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

  if checkpoint is not null and not exists(select from public.agent_jobs where updated_at>=now()) then
    update public.qa_s28e_windows set planner_checkpoint=checkpoint where planner_checkpoint is distinct from checkpoint;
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
