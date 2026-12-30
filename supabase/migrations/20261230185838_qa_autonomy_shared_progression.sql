CREATE OR REPLACE FUNCTION public.qa_runtime_spec_target(p qa_execution_policy_revisions, pr products)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare reason text;scope jsonb;panel jsonb;state public.qa_runtime_target_state;begin
 reason:=public.qa_s28_brand_policy_reason(p,pr.brand,'SPEC_INTELLIGENCE',false);
 if reason<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
  return jsonb_build_object('state',reason,'reason',reason,'recovery','AUTHORIZED_POLICY_CHANGE');end if;
 if pr.mmv_id is null or not exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
  where m.id=pr.mmv_id and m.status='ACTIVE' and m.market='BR' and y.status='ACTIVE' and y.model_year=pr.model_year
   and public.qa_s28f_key(m.brand)=public.qa_s28f_key(pr.brand))
 then return '{"state":"IDENTITY_OR_MY_REQUIRED","reason":"IDENTITY_OR_MY_REQUIRED","recovery":"CANONICAL_MMV_AND_MY_CONFIRMATION"}';end if;
 scope:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',pr.brand,jsonb_build_object('mmvId',pr.mmv_id,
  'productId',pr.id::text,'model',pr.model,'version',pr.version,'modelYear',pr.model_year),null);
 if scope->>'reason'='DEPENDENCY_OR_REVIEW_BLOCKED' then
  return '{"state":"AWAITING_REVIEW","reason":"SCOPED_IDENTITY_OR_SPEC_REVIEW","recovery":"HUMAN_REVIEW_OR_NEW_EVIDENCE"}';end if;
 panel:=public.qa_runtime_spec_panel(pr);
 if panel is null then return '{"state":"AWAITING_SOURCE","reason":"NO_VERIFIED_TRIM_MY_SNAPSHOT","recovery":"NEW_OFFICIAL_SOURCE_OR_SCHEDULED_SOURCE_REFRESH"}';end if;
 select * into state from public.qa_runtime_target_state where stage='SPEC_INTELLIGENCE' and product_id=pr.id;
 if state.details->>'inputVersion'=public.qa_runtime_spec_input(pr,panel) then return state.details||jsonb_build_object('state',state.state,'reason',state.reason,'recovery',state.recovery,'cached',true);end if;
 return jsonb_build_object('state','READY_SOURCE_INVESTIGATION','reason','VERIFIED_TRIM_MY_SOURCE','recovery','AUTOMATIC_WORKER_INVESTIGATION','panel',panel);
end $function$
;
CREATE OR REPLACE FUNCTION public.qa_runtime_prev_qa_s28h_gap(p qa_execution_policy_revisions, pr products, stage text, panel jsonb, previous jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare reason text; quote jsonb; k text; attempt int:=0; receipt jsonb; current_amount numeric; last_known boolean; observed_quote jsonb;
 spec_count int; prior_review text; scope jsonb; covered boolean;
begin
 reason:=public.qa_s28_brand_policy_reason(p,pr.brand,stage,false);
 if reason is distinct from 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 then return jsonb_build_object('state',reason);end if;
 if p.profiles#>>array['agentSchedules',stage,'autoRun'] is distinct from 'true'
 and not exists(select from public.qa_s28e_windows where agent=stage and brand=public.qa_s28f_key(pr.brand)
 and scanned_at is not null and now()<last_at+interval '1 hour')
 then return '{"state":"WAIT_SCHEDULE"}';end if;
 if not exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
   where m.id=pr.mmv_id and m.status='ACTIVE' and m.market='BR' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(pr.brand) and upper(m.model)=upper(pr.model)
   and nullif(btrim(m.official_version_label),'') is not null and y.model_year=pr.model_year
 and y.status='ACTIVE')
 then return '{"state":"IDENTITY_OR_MY_REQUIRED"}';end if;
 if stage='PRICE_INTELLIGENCE' then
  select amount,is_last_known into current_amount,last_known from public.vw_current_product_public_prices where product_id=pr.id limit 1;
  quote:=public.qa_s28h_msrp(panel#>>'{v,excerpt}',(now() at time zone 'America/Sao_Paulo')::date);
  if panel#>>'{v,sheet}'='TRIM_COLUMN' then
    -- A retail heading is a supervised proposal. Never infer an effective start or a page MY.
    quote:=null;
    panel:=panel #- '{v,rows}';
    if panel#>>'{v,offer,amount}' ~ '^[1-9][0-9]{4,6}$'
     and panel#>>'{v,offer,terms}' ~ '^\*?Válido até [0-9]{2}/[0-9]{2}/[0-9]{4}( ou até esgotar o primeiro lote de [0-9]+ unidades, o que ocorrer primeiro)?\.$'
     and replace(substring(panel#>>'{v,excerpt}' from 'R\$ ([0-9]+\.[0-9]{3}) '),'.','')=panel#>>'{v,offer,amount}'
    then
     select jsonb_build_object('amount',(panel#>>'{v,offer,amount}')::numeric,'currencyCode','BRL',
       'priceType','msrp','startsOn',null,'endsOn',expiry,'commercialTerms',panel#>>'{v,offer,terms}',
       'sourceModelYear',null,'basis','ADVERTISED_TRIM_PRICE')
      into quote from (select to_date(substring(panel#>>'{v,offer,terms}' from '[0-9]{2}/[0-9]{2}/[0-9]{4}'),'DD/MM/YYYY') expiry) dates
      where expiry>=(now() at time zone 'America/Sao_Paulo')::date;
    end if;
  end if;
  -- A captured amount can be observed again even when the campaign expired.
  -- It is never a renewal or a publication.
  observed_quote:=quote;
  if current_amount>0 and panel is not null and quote is null then
    if panel#>>'{v,sheet}'='TRIM_COLUMN' and panel#>>'{v,offer,amount}'=trunc(current_amount)::text
      and current_amount=trunc(current_amount) and position('R$ '||to_char(current_amount,'FM999,999') in replace(panel#>>'{v,excerpt}','.',','))>0
    then observed_quote:=jsonb_build_object('amount',current_amount);
    elsif panel#>>'{v,excerpt}' ~* 'válido de [0-9]{2}/[0-9]{2}/[0-9]{4}' then
      observed_quote:=public.qa_s28h_msrp(panel#>>'{v,excerpt}',to_date(substring(panel#>>'{v,excerpt}' from '(?i)válido de ([0-9/]{10})'),'DD/MM/YYYY'));
    end if;
  end if;
  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric) then
    if (observed_quote->>'amount')::numeric=current_amount
     and (panel->>'observed_at')::timestamptz>=(now()-interval '7 days')
     and not exists(select from public.agent_price_observations o where o.product_id=pr.id and o.model_year=pr.model_year
      and o.source_url=panel->>'source_url' and o.observed_at>=(panel->>'observed_at')::timestamptz)
     and exists(select from public.qa_s28j_sources(public.qa_s28f_key(pr.brand)) src where src.id::text=panel->>'id')
    then quote:=jsonb_build_object('amount',current_amount,'observationOnly',true,'lastKnown',last_known,'snapshot',panel->>'id');
    else return jsonb_build_object('state',case when last_known then 'REFRESH_REQUIRED' else 'RESOLVED' end,
       'priceStatus',case when last_known then 'LAST_KNOWN' else 'CURRENT' end,'amount',current_amount); end if;
  end if;
  select max(r.created_at)::text into prior_review from public.agent_reviews r join public.agent_findings f
   on f.id=r.finding_id where f.subject->>'productId'=pr.id::text and f.finding_type in ('NEW_PRICE','PRICE_CHANGE');
 else
  select count(*) into spec_count from public.product_specs where product_id=pr.id;
  select exists(select from public.agent_spec_coverage c where c.product_id=pr.id and c.model_year=pr.model_year
    and c.status='CONFIRMED' and c.pending_count=0 and c.confirmed_count>0
    and c.status_reason='VERIFIED_RASTER_ALL_PAGE_REGIONS' and c.confirmed_count=spec_count) into covered;
  if covered and panel is null then return '{"state":"RESOLVED"}';end if;
 end if;
 if panel is not null and not exists(select from public.catalog_mmvs m where m.id=pr.mmv_id and
   upper(m.official_version_label)=upper(panel#>>'{v,version}')) then panel:=null;end if;
 if panel is null or (stage='PRICE_INTELLIGENCE' and quote is null) then
   return public.qa_s28h_fallback(p,pr,stage)||jsonb_build_object('specs',spec_count,'local','NO_UNIQUE_CURRENT_PANEL');
 end if;
 scope:=public.qa_s28b_fipe_proposal(pr.mmv_id);
 if scope->>'reviewBlocked' is distinct from 'false' then return '{"state":"IDENTITY_REVIEW"}';end if;
 if exists(select from public.agent_jobs a where a.status in ('QUEUED','RUNNING') and a.job_type=stage
  and (a.input->>'mmvId'=pr.mmv_id::text or a.input#>>'{s28Planner,target,productId}'=pr.id::text))
 then return '{"state":"WAIT_ACTIVE_JOB"}';end if;
 if stage='SPEC_INTELLIGENCE' and upper(pr.brand)='KIA' and upper(pr.model)='NIRO'
 and not exists(select from public.qa_s28h_specs(panel#>>'{v,excerpt}') h
 join public.specs s on s.code=h.code and s.is_active
 where h.contradictory or not exists(select from public.product_specs ps where ps.product_id=pr.id
 and ps.equipment_id=s.id and (ps.value,ps.is_present) is not distinct from (h.amount,h.present)))
 then panel:=coalesce(public.qa_s28i_sheet(pr,panel),panel);end if;
 k:=md5(jsonb_build_array(stage,pr.id,pr.mmv_id,pr.model_year,panel->'v',panel->'source_url',
    scope->'evidenceVersion',prior_review,current_amount,quote)::text);
 if stage='SPEC_INTELLIGENCE' and not exists(
   select from public.qa_s28i_extract(panel) h join public.specs s on s.code=h.code and s.is_active
   where not exists(select from public.product_specs ps where ps.product_id=pr.id and ps.equipment_id=s.id)
   or h.contradictory or exists(select from public.product_specs ps where ps.product_id=pr.id
    and ps.equipment_id=s.id and (ps.value,ps.is_present) is distinct from (h.amount,h.present)))
 then return jsonb_build_object('state',case when covered then 'RESOLVED' else 'AWAITING_SOURCE' end,
  'specs',spec_count,'reason','NO_ADDITIONAL_CONFIRMED_FIELDS');end if;

 select r.summary into receipt from public.agent_jobs j join public.agent_runs r on r.id=j.run_id
 where j.job_type=stage and j.status='COMPLETED' and j.input->>'provider'='official-panel'
 and j.input#>>'{s28Planner,evidenceVersion}'=k order by j.created_at desc limit 1;
 if found then
   if stage='PRICE_INTELLIGENCE' or receipt->>'state'='CONTRADICTORY' then
     return receipt||jsonb_build_object('key',k);
   end if;
   -- A canonical value was removed after a successful run. Evaluate the changed gap once.
   k:=md5(k||coalesce((select string_agg(ps.equipment_id::text,',' order by ps.equipment_id)
     from public.product_specs ps where ps.product_id=pr.id),''));
   if exists(select from public.agent_jobs where input->>'provider'='official-panel'
      and input#>>'{s28Planner,evidenceVersion}'=k and status='COMPLETED')
   then return '{"state":"AWAITING_SOURCE","reason":"ALREADY_ATTEMPTED"}';end if;
 end if;
 if previous->>'key'=k and previous->>'policy'=p.version::text then
   attempt:=coalesce((previous->>'attempt')::int,0);
   if attempt>=3 or (previous->>'retryAt')::timestamptz>now() then return previous; end if;
 end if;
 begin
  receipt:=public.qa_s28h_apply(p,pr,stage,panel,k,quote);
  return receipt||jsonb_build_object('key',k);
 exception when others then
  attempt:=attempt+1;
  return jsonb_build_object('state',case when attempt>=3 then 'WAIT_CHANGED_EVIDENCE' else 'BACKOFF' end,
   'key',k,'policy',p.version,'attempt',attempt,'sqlstate',sqlstate,'retryAt',now()+interval '1 hour'*(2^(attempt-1)));
 end;
end $function$
;
-- A source cooldown applies across brands; it never grants a financial permit.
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
end $function$
;
-- Complete the dirty signal for inputs omitted by the historical MMV-only trigger.
create function public.qa_autonomy_input_changed() returns trigger language plpgsql security definer set search_path='' as $fn$
declare row_data jsonb;old_data jsonb;b text;pid bigint;
begin
 if tg_op='UPDATE' and to_jsonb(new) is not distinct from to_jsonb(old) then return new;end if;
 row_data:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 old_data:=case when tg_op='UPDATE' then to_jsonb(old) else row_data end;
 for b in
  select distinct public.qa_s28f_key(brand) from (
   select row_data->>'brand' brand where tg_table_name in('catalog_models','agent_source_snapshots')
   union all select old_data->>'brand' where tg_table_name in('catalog_models','agent_source_snapshots')
   union all select p.brand from public.products p where tg_table_name in('product_public_prices','product_specs')
    and p.id in((row_data->>'product_id')::bigint,(old_data->>'product_id')::bigint)
  ) brands where nullif(brand,'') is not null
 loop
  insert into public.qa_legacy_mmv_dirty_brands(brand) values(b)
   on conflict(brand) do update set changed_at=clock_timestamp();
  update public.qa_s28e_windows set planner_checkpoint=null,enrichment=enrichment-'hour' where brand=b;
 end loop;
 return case when tg_op='DELETE' then old else new end;
end $fn$;
revoke all on function public.qa_autonomy_input_changed() from public,anon,authenticated,service_role;
create trigger qa_autonomy_input_changed after insert or update or delete on public.catalog_models for each row execute function public.qa_autonomy_input_changed();
create trigger qa_autonomy_input_changed after insert or update or delete on public.product_public_prices for each row execute function public.qa_autonomy_input_changed();
create trigger qa_autonomy_input_changed after insert or update or delete on public.product_specs for each row execute function public.qa_autonomy_input_changed();
create trigger qa_autonomy_input_changed after insert or update or delete on public.agent_source_snapshots for each row execute function public.qa_autonomy_input_changed();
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
 'analysisAdmission','BLOCKED_LEGACY_FINANCIAL_CONTRACT','analysisRecovery','INTEGRATE_GLOBAL_FINANCIAL_PREFLIGHT_BEFORE_ENABLEMENT') from p cross join facts f;
$function$
;
