CREATE OR REPLACE FUNCTION public.qa_s28b_spec_source_entry_valid(e jsonb, approved boolean DEFAULT true)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $function$
 SELECT coalesce(e->>'agent'='SPEC_INTELLIGENCE'
  AND e->>'hash'=encode(sha256(convert_to(e->>'wire','UTF8')),'hex')
  AND (e->>'wire')::jsonb->>'kind'='SPEC_SOURCE_FIRST'
  AND (e->>'wire')::jsonb->>'maximumUsd'='0' AND (e->>'wire')::jsonb->>'maximumProviderCalls'='0'
  AND (e->>'wire')::jsonb->'target'=e->'target'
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
  ),false)
$function$;
REVOKE ALL ON FUNCTION public.qa_s28b_spec_source_entry_valid(jsonb,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.qa_s28b_spec_source_entry_valid(jsonb,boolean) TO service_role;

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
    if stage not in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE')
      or not public.qa_s28_agent_enabled(p.profiles,stage)
      or not coalesce(p.profiles#>'{brandPlanner,enabledStages}' ? stage,false)
    then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
    receipt:=public.qa_s28b_fipe_proposal((item->>'mmvId')::uuid);
    if stage='SPEC_INTELLIGENCE' then
      if p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5
        or p.profiles#>>'{brandPlanner,limitsByStage,SPEC_INTELLIGENCE,maximumExposureUsd}' is distinct from '0'
        or p.profiles#>>'{brandPlanner,limitsByStage,SPEC_INTELLIGENCE,maxInputTokens}' is distinct from '0'
        or p.profiles#>>'{brandPlanner,limitsByStage,SPEC_INTELLIGENCE,maxOutputTokens}' is distinct from '0'
        or not public.qa_s28b_spec_source_entry_valid(item,false)
      then raise exception 'SPEC_SOURCE_FIRST_ENVELOPE_INVALID'; end if;
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',item->'target',null);
      if receipt->>'reason' not in ('SPEC_SOURCE_NOT_APPLICABLE','SPEC_PAID_AUTHORIZATION_REQUIRED')
      then raise exception 'SPEC_SOURCE_DEPENDENCY_BLOCKED'; end if;
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility','ELIGIBLE');
    end if;
    if stage='PRICE_INTELLIGENCE' then
      if p.profiles#>>'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maximumExposureUsd}' is distinct from '0'
        or p.profiles#>>'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maxInputTokens}' is distinct from '0'
        or p.profiles#>>'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maxOutputTokens}' is distinct from '0'
        or (item->>'hash') is distinct from encode(sha256(convert_to(item->>'wire','UTF8')),'hex')
        or (item->>'wire')::jsonb->>'kind' is distinct from 'PRICE_SOURCE_FIRST'
        or (item->>'wire')::jsonb->>'maximumProviderCalls' is distinct from '0'
        or (item->>'wire')::jsonb->>'maximumUsd' is distinct from '0'
        or (item->>'wire')::jsonb->'target' is distinct from item->'target'
      then raise exception 'PRICE_SOURCE_FIRST_ENVELOPE_INVALID'; end if;
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',item->'target',null);
      if receipt->>'eligibility' is distinct from 'true' then raise exception 'FIPE_BATCH_STALE_SCOPE'; end if;
      receipt:=receipt||jsonb_build_object('eligibility','ELIGIBLE','reviewBlocked',false);
    end if;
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
  prior public.agent_jobs; recover public.agent_jobs; outcome text; scope_id text; stage text; awaiting_source boolean:=false;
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
    if stage='SPEC_INTELLIGENCE' then
      if public.qa_s28b_spec_source_entry_valid(item,false) and not public.qa_s28b_spec_source_entry_valid(item,true) then
        awaiting_source:=true; continue;
      end if;
      if not public.qa_s28b_spec_source_entry_valid(item,true) then
        outcomes:=outcomes||jsonb_build_array(jsonb_build_object('mmvId',scope_id,'outcome','SOURCE_REJECTED_OR_CHANGED'));
        continue;
      end if;
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',item->'target',null);
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility',
        case when receipt->>'eligibility'='true' then 'ELIGIBLE' else receipt->>'reason' end);
    end if;
    if stage='PRICE_INTELLIGENCE' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',item->'target',null);
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility',
        case when receipt->>'eligibility'='true' then 'ELIGIBLE' else receipt->>'reason' end);
    end if;
    if stage='PRODUCT_YEAR' then
      receipt:=public.qa_s28b_stage_proposal(stage,receipt->>'brand',receipt->'target',null);
      receipt:=receipt||jsonb_build_object('reviewBlocked',false,'eligibility',
        case when receipt->>'eligibility'='true' then 'ELIGIBLE' else receipt->>'reason' end);
    end if;
    outcome:=case
      when receipt is null or not coalesce(upper(receipt->>'brand') in ('FORD','JEEP'),false) then 'SCOPE_CHANGED'
      when receipt->>'reviewBlocked' is distinct from 'false' then 'REVIEW_BLOCKED'
      when receipt->>'eligibility' is distinct from 'ELIGIBLE' then 'NO_LONGER_ELIGIBLE'
      when stage<>'SPEC_INTELLIGENCE' and receipt->>'evidenceVersion' is distinct from item->>'evidenceVersion' then 'STALE_EVIDENCE'
    end;
    if outcome is null and stage in ('PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE') then
      proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','state','READY',
        'priority','P1','reason','AUTHORIZED_EXISTING_EVIDENCE_REUSE',
        'idempotencyKey',encode(sha256(convert_to('s28b:BR:'||stage||':'||scope_id||':'||
          (item->>'evidenceVersion'),'UTF8')),'hex'),'target',receipt->'target','brand',upper(receipt->>'brand'),
        'evidenceVersion',case when stage='SPEC_INTELLIGENCE' then receipt->>'evidenceVersion' else item->>'evidenceVersion' end,'dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb));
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
  if awaiting_source then return; end if;
  insert into public.qa_execution_policy_revisions(
    mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason
  ) values ('DISABLED',true,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
    jsonb_set(p.profiles,'{fipePilot}',p.profiles->'fipePilot'||jsonb_build_object(
      'status','CLOSED','outcomes',outcomes,'closedAt',clock_timestamp())),
    actor,'FIPE/MY/Price source-first: fechamento automático do escopo autorizado');
end $function$;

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
  if not p_simulate and (p.mode<>'SUPERVISED' or p.paused) then
    if not pilot or jsonb_array_length(p_candidates)<>1
      or p_candidates#>>'{0,agent}' not in ('FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE')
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



    if stage='SPEC_INTELLIGENCE' and batch then
      scope:=public.qa_s28b_stage_proposal(stage,candidate->>'brand',candidate->'target',null);
      select value into frozen_entry from jsonb_array_elements(p.profiles#>'{fipePilot,entries}')
        where value->>'agent'=stage and value->'target'=candidate->'target';
      proposal_key:=md5(jsonb_build_array(stage,scope->'brand',scope->'target',(frozen_entry->>'wire')::jsonb->>'technicalSha256',(frozen_entry->>'wire')::jsonb->>'pdfSha256')::text);
      select * into job from public.agent_jobs where job_type=stage and input#>>'{s28Planner,scopeKey}'=proposal_key;
      job_id:=job.id;
      result:=case when scope->>'eligibility' is distinct from 'true' then 'DEPENDENCY_OR_REVIEW_BLOCKED'
        when scope->>'evidenceVersion' is distinct from candidate->>'evidenceVersion'
          or not public.qa_s28b_spec_source_entry_valid(frozen_entry,true) then 'STALE_EVIDENCE'
        when coalesce((settings#>>'{limitsByStage,SPEC_INTELLIGENCE,maximumExposureUsd}')::numeric,-1)<>0 then 'LIMITS_NOT_CONFIGURED'
        when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.id is not null then 'ALREADY_ATTEMPTED'
        when exists(select from public.agent_spend_reservations r join public.agent_jobs q on q.id=r.job_id
          where r.status in ('UNKNOWN','PENDING') and q.job_type=stage and q.input#>>'{s28Planner,target,productId}'=scope#>>'{target,productId}')
          then 'PRIOR_SPEC_OUTCOME_UNCERTAIN'
        when p_simulate then 'WOULD_MATERIALIZE' else 'MATERIALIZED' end;
      if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,'target',scope->'target',
          'evidenceVersion',scope->>'evidenceVersion','policyRevision',p.version,'batchApproval',p.profiles#>>'{fipePilot,approval}',
          'priority',candidate->>'priority','attempts',1,'actorId',p_actor,'reason','SPEC_SOURCE_FIRST_ZERO_PROVIDER');
        insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
        values(stage,'QUEUED','BR','Jeep',jsonb_build_object('provider','source-first','mmvId',scope#>>'{target,mmvId}',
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
end $function$;

CREATE OR REPLACE FUNCTION public.s27f_enqueue_source_validity_approved()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_read_spec_source_job(p_job uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO '' AS $function$
DECLARE j public.agent_jobs;p public.qa_execution_policy_revisions;v public.agent_spec_source_validities;r public.agent_runs;receipt jsonb;
BEGIN
 SELECT * INTO j FROM public.agent_jobs WHERE id=p_job;
 SELECT * INTO p FROM public.qa_execution_policy_revisions ORDER BY version DESC LIMIT 1;
 IF j.id IS NULL OR j.job_type<>'SPEC_INTELLIGENCE' OR j.status<>'RUNNING'
   OR j.input->>'specSourceFirst'<>'true' OR NOT public.qa_s28_job_start_allowed(p,j)
 THEN RAISE EXCEPTION 'SPEC_SOURCE_CONTEXT_NOT_CURRENT';END IF;
 SELECT * INTO v FROM public.agent_spec_source_validities WHERE id=(j.input->>'specSourceValidityId')::uuid;
 SELECT * INTO r FROM public.agent_runs WHERE id=v.source_run_id;
 receipt:=public.qa_s28b_stage_proposal(j.job_type,j.brand,j.input#>'{s28Planner,target}',null);
 IF receipt->>'eligibility' IS DISTINCT FROM 'true' OR
   receipt->>'evidenceVersion' IS DISTINCT FROM j.input#>>'{s28Planner,evidenceVersion}'
 THEN RAISE EXCEPTION 'SPEC_SOURCE_CONTEXT_NOT_CURRENT';END IF;
 RETURN jsonb_build_object('snapshot',r.summary->'snapshot','evidenceVersion',receipt->>'evidenceVersion');
END $function$;
REVOKE ALL ON FUNCTION public.qa_s28b_read_spec_source_job(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.qa_s28b_read_spec_source_job(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.qa_s28b_refresh_spec_coverage(p_product integer,p_run uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $function$
DECLARE yr integer;confirmed integer;pending integer;
BEGIN
 SELECT model_year INTO yr FROM public.products WHERE id=p_product AND is_active;
 IF yr IS NULL OR NOT EXISTS(SELECT FROM public.agent_runs r WHERE r.id=p_run AND r.status='COMPLETED'
   AND r.agent_type='SPEC_INTELLIGENCE' AND r.input->>'productId'=p_product::text)
 THEN RAISE EXCEPTION 'SPEC_SOURCE_COVERAGE_SCOPE_INVALID';END IF;
 SELECT count(*) INTO confirmed FROM public.agent_spec_selected_values WHERE product_id=p_product AND model_year=yr AND is_confirmed;
 SELECT count(*) INTO pending FROM public.agent_findings f JOIN public.agent_runs ar ON ar.id=f.run_id
   WHERE ar.agent_type='SPEC_INTELLIGENCE' AND f.requires_review AND f.subject->>'productId'=p_product::text
   AND NOT EXISTS(SELECT FROM public.agent_reviews rv WHERE rv.finding_id=f.id AND rv.decision IN ('ACCEPT','REJECT'));
 INSERT INTO public.agent_spec_coverage(product_id,model_year,status,status_reason,confirmed_count,pending_count,inherited_count,last_agent_run_id,updated_at)
 VALUES(p_product,yr,CASE WHEN pending>0 THEN 'PENDING_REVIEW' WHEN confirmed>0 THEN 'CONFIRMED' ELSE 'AWAITING_SOURCE' END,
  'PARTIAL_OFFICIAL_VERSION_FEATURES',confirmed,pending,0,p_run,now())
 ON CONFLICT(product_id,model_year) DO UPDATE SET status=excluded.status,status_reason=excluded.status_reason,
  confirmed_count=excluded.confirmed_count,pending_count=excluded.pending_count,last_agent_run_id=excluded.last_agent_run_id,updated_at=now();
 RETURN jsonb_build_object('productId',p_product,'confirmed',confirmed,'pending',pending,'completeVehicle',false);
END $function$;
REVOKE ALL ON FUNCTION public.qa_s28b_refresh_spec_coverage(integer,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.qa_s28b_refresh_spec_coverage(integer,uuid) TO service_role;
