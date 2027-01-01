CREATE OR REPLACE FUNCTION public.qa_runtime_job_contract(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare lane text:=public.qa_runtime_job_lane(j);controller text;reason text;recovery text;executor text;
 q public.qa_execution_policy_revisions;ok boolean:=false;paid boolean:=j.input->>'provider'='flight-paid';
begin
 executor:=case when j.input->>'provider' in ('official-panel','canonical-cached-evidence','legacy-product-reconciliation','fipe-reference') then 'DATABASE' else 'WORKER' end;
 controller:=case when j.input->>'provider'='commercial-source' then 'PRICE_INTELLIGENCE'
  when j.input->>'provider'='runtime-spec-source' then 'SPEC_INTELLIGENCE'
  when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else j.job_type end;
 reason:=case when p.version is distinct from (select max(version) from public.qa_execution_policy_revisions) then 'STALE_POLICY'
  when p.paused then 'GLOBAL_PAUSED' when p.mode='SHADOW' then 'SHADOW_PLAN_ONLY'
  when p.mode not in ('SUPERVISED','AUTONOMOUS') then 'GLOBAL_DISABLED'
  when j.market<>'BR' then 'MARKET_UNSUPPORTED'
  when p.global_slots<>1 or p.brand_slots<>1 then 'CONCURRENCY_POLICY_UNSUPPORTED'
  when lane='UNSUPPORTED_CAPABILITY' then lane
  when public.qa_s28_brand_policy_reason(p,j.brand,controller,paid)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   then public.qa_s28_brand_policy_reason(p,j.brand,controller,paid)
  when exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
    or exists(select from public.watcher_schedule_jobs where status='RUNNING') then 'GLOBAL_CONCURRENCY_BUSY'
  else null end;
 if reason is null and j.job_type='FIPE_DISCOVERY' and exists(
  select from public.qa_runtime_job_state s join public.agent_jobs failed on failed.id=s.job_id
  where failed.job_type='FIPE_DISCOVERY' and s.contract->>'code'='FIPE_RATE_LIMITED' and s.retry_at>now()
 ) then reason:='FIPE_SOURCE_COOLDOWN';end if;
 q:=case when lane='NORMAL' then public.qa_runtime_planning_policy(p) else p end;
 if reason is null and lane='NORMAL' and not public.qa_s28e_open(q,j) then reason:='SCHEDULE_WAIT';end if;
 if reason is null then
  if lane='LEGACY_COMPATIBILITY' and j.input->>'provider' in ('commercial-source','runtime-spec-source','flight-paid') then
   ok:=false; -- New automatic providers never inherit an unrelated historical permit.
  elsif j.input->>'provider'='runtime-spec-source' then
   ok:=j.job_type='SPEC_INTELLIGENCE' and j.input->>'revision'=p.version::text and j.created_by=p.actor_id
    and j.input->>'maximumProviderCalls'='0' and j.input->>'maximumUsd'='0' and public.qa_runtime_worker_ready('RUNTIME_SPEC_V1');
  else ok:=public.qa_runtime_prev_job_start_allowed(q,j);end if;
  if coalesce(ok,false) then reason:='ELIGIBLE';
  elsif lane='LEGACY_COMPATIBILITY' then reason:='LEGACY_SCOPED_PERMIT_REQUIRED';
  elsif paid then
   reason:=public.qa_s28i_finance(q,j.brand,(j.input->>'usd')::numeric,false,j.job_type,0);
   if reason in ('ELIGIBLE','NO_NEW_EVIDENCE') then reason:='DEPENDENCY_OR_EVIDENCE_CHANGED';end if;
  else reason:='DEPENDENCY_OR_SOURCE_REQUIRED';end if;
 end if;
 recovery:=case
  when reason='ELIGIBLE' then 'CLAIM_AND_REVALIDATE'
  when reason='FIPE_SOURCE_COOLDOWN' then 'SHARED_SOURCE_RETRY_AT'
  when reason='SCHEDULE_WAIT' then 'NEXT_ELIGIBLE_AGENT_WINDOW'
  when reason='GLOBAL_CONCURRENCY_BUSY' then 'RUNNING_JOB_OR_WATCHER_COMPLETION'
  when reason like '%BUDGET%' or reason like '%LIMIT%' or reason like '%EXPOSURE%' then 'BUDGET_CAPACITY_OR_UNKNOWN_RECONCILIATION'
  when reason in ('GLOBAL_PAUSED','GLOBAL_DISABLED','SHADOW_PLAN_ONLY','BRAND_DISABLED','AGENT_DISABLED','STALE_POLICY') then 'AUTHORIZED_POLICY_CHANGE'
  when reason='LEGACY_SCOPED_PERMIT_REQUIRED' then 'ORIGINAL_SCOPED_COMPATIBILITY_PERMIT_OR_RETIREMENT'
  when reason='UNSUPPORTED_CAPABILITY' then 'IMPLEMENT_VERIFIED_CAPABILITY_OR_RETIRE_JOB'
  else 'CANONICAL_REVIEW_SOURCE_OR_EVIDENCE_CHANGE' end;
 return jsonb_build_object('version','RUNTIME_ADMISSION_V1','lane',lane,'controller',controller,
  'allowed',reason='ELIGIBLE','reason',reason,'recovery',recovery,'policyVersion',p.version,
  'executor',executor,'workerClaimable',reason='ELIGIBLE' and executor='WORKER',
  'financialPreflightRequired',coalesce(paid,false) or (lane='LEGACY_COMPATIBILITY' and j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
   and j.input->>'provider' is distinct from 'source-first' and j.input->>'provider' is distinct from 'classified-sources' and j.input->>'provider' is distinct from 'vw-catalog-evidence'));
exception when invalid_text_representation or numeric_value_out_of_range or invalid_parameter_value then
 return jsonb_build_object('version','RUNTIME_ADMISSION_V1','lane',lane,'controller',controller,'allowed',false,
  'reason','INVALID_FROZEN_SCOPE','recovery','REPLAN_VERIFIED_SCOPE','sqlstate',sqlstate,'policyVersion',p.version);
end $function$;

CREATE OR REPLACE FUNCTION public.qa_runtime_job_lane(j agent_jobs)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select case
 when j.input ? 'priceBatchApproval' or j.input#>>'{s28Planner,batchApproval}' is not null
  or j.input->>'provider' in ('vw-catalog-evidence','source-first','classified-sources','compact-match')
  or j.input ?| array['supervisedSpecSource','supervisedPdfSource','xlsMatrixStageOnly','xlsCoordinateProbeOnly',
   'xlsFusionOnly','xlsReviewPreviewOnly','specApprovedAliasFindingId','officialLeapmotorHtmlSpecProductId',
   'leapmotorConfiguratorSpec','specCarryoverFusionRunId','specDocumentInbox','specDocumentSemanticReplayRunId','specInboxConfiguratorReview',
   'brandPriceSourceRefresh','benchmarkModel','xlsMatrixProductId','specCarryoverProductId','launchWatchId','launchWatchAuditMmvId','shadowConnectorRunId','marketReconcile']
 then 'LEGACY_COMPATIBILITY'
 when j.input->>'provider' in ('flight-paid','commercial-source','runtime-spec-source','semantic-evidence',
  'canonical-cached-evidence','legacy-product-reconciliation','fipe-reference','reused-evidence','official-panel',
  'deterministic-expansion','operator-fipe')
  or (j.input->>'provider' is null and j.job_type in ('SOURCE_MONITOR','FIPE_DISCOVERY')) then 'NORMAL'
 else 'UNSUPPORTED_CAPABILITY' end
$function$;

