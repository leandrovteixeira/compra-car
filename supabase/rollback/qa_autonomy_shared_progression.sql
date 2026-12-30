-- QA only. Coordinate binary rollback and disable Watcher scheduling at service level first.
-- Restores historical definitions, not data or financial history. Never execute automatically.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $guard$ begin
 if current_setting('app.qa_autonomy_rollback_ack',true) is distinct from 'WATCHER_SCHEDULING_DISABLED' then raise exception 'COORDINATED_WATCHER_ROLLBACK_REQUIRED';end if;
 if md5(pg_get_functiondef('public.qa_autonomy_input_changed()'::regprocedure))<>'5c251980c992385392f62f12c3995caa' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_autonomy_input_changed';end if;
 if md5(pg_get_functiondef('public.qa_runtime_job_contract(qa_execution_policy_revisions, agent_jobs)'::regprocedure))<>'03e48e63cce18d05921437d0fe67dc6b' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_runtime_job_contract';end if;
 if md5(pg_get_functiondef('public.qa_runtime_prev_qa_s28h_gap(qa_execution_policy_revisions, products, text, jsonb, jsonb)'::regprocedure))<>'2de918987a798722f666ff3d15c0f967' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_runtime_prev_qa_s28h_gap';end if;
 if md5(pg_get_functiondef('public.qa_runtime_spec_target(qa_execution_policy_revisions, products)'::regprocedure))<>'e7bd975672536649255a8fc60b3795a9' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_runtime_spec_target';end if;
 if md5(pg_get_functiondef('public.qa_s28e_checkpoint(qa_execution_policy_revisions)'::regprocedure))<>'18dfab423a22fa40eb1557b36ab36d58' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_s28e_checkpoint';end if;
 if md5(pg_get_functiondef('public.qa_s28l_replan_revision(qa_execution_policy_revisions)'::regprocedure))<>'7f3570acde5fb21d6dd1aa35aa7e6ca0' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_s28l_replan_revision';end if;
 if md5(pg_get_functiondef('public.qa_watcher_chain_health()'::regprocedure))<>'fd9f8a70cc36b2e43ccc115432a0c3c8' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_watcher_chain_health';end if;
 if md5(pg_get_functiondef('public.qa_watcher_schedule_contract()'::regprocedure))<>'8b20dbcc3f9552812e6c37d43424cfba' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_watcher_schedule_contract';end if;
 if md5(pg_get_functiondef('public.qa_watcher_schedule_tick()'::regprocedure))<>'f2fb47a1a108abc645d4c57cb17c4b28' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_watcher_schedule_tick';end if;
 if md5(pg_get_functiondef('public.watcher_ai_claim_revision()'::regprocedure))<>'a413c4f1c44dfce5ab46e8f9c80b1ecc' then raise exception 'ROLLBACK_DEFINITION_CHANGED watcher_ai_claim_revision';end if;
 if md5(pg_get_functiondef('public.watcher_claim_schedule_job()'::regprocedure))<>'3972ed496077ee15627625c9904fa959' then raise exception 'ROLLBACK_DEFINITION_CHANGED watcher_claim_schedule_job';end if;
 if md5(pg_get_functiondef('public.qa_autonomy_coverage()'::regprocedure))<>'83559dd6dfa6c62c4794c1f6b2af7f5d' then raise exception 'ROLLBACK_DEFINITION_CHANGED qa_autonomy_coverage';end if;
end $guard$;
CREATE OR REPLACE FUNCTION public.qa_watcher_schedule_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;v jsonb;inserted_count integer:=0;missing_count integer:=0;start_at timestamptz;
begin
 perform pg_advisory_xact_lock(28301230);
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.paused or not public.qa_s28_read_agent_control('WATCHER') then
  v:=public.qa_watcher_chain_health()||jsonb_build_object('inserted',0,'aiCalls',0);
 else
  -- Keep the original two source windows. The cron checks catch-up every five minutes.
  select greatest(coalesce(min(window_utc),now()-interval '1 day'),now()-interval '31 days') into start_at from public.watcher_schedule_jobs;
  with slots as materialized (
   select (date_trunc('day',d at time zone 'UTC') at time zone 'UTC')+h*interval '1 hour' slot
   from generate_series(date_trunc('day',start_at),now(),interval '1 day') d cross join unnest(array[11,23]) h
  ), missing as materialized(select slot from slots where slot<=now() and not exists(
   select from public.watcher_schedule_jobs j where j.source_id='motor1-br-pilot' and j.window_utc=slot)),
  added as (insert into public.watcher_schedule_jobs(source_id,window_utc)
   select 'motor1-br-pilot',slot from missing order by slot limit 4 on conflict(source_id,window_utc) do nothing returning id)
  select (select count(*) from missing),(select count(*) from added) into missing_count,inserted_count;
  v:=public.qa_watcher_chain_health()||jsonb_build_object('status',case when missing_count>inserted_count then 'CATCHING_UP' else 'ADMITTED' end,
   'inserted',inserted_count,'remainingWindows',missing_count-inserted_count,'aiCalls',0,'coverage','CURRENT_FEED_ONLY');
 end if;
 insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt) values(p.version,v->>'status',v);
 return v;
end $function$;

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
end $function$;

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
 if not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=pr.mmv_id and status='CONFIRMED'
  and not public.qa_s28g_niro_variant_conflict(mmv_id,fipe_code))
  and not exists(select from public.catalog_mmv_model_years y join public.agent_findings f on f.id=y.source_finding_id
   join public.agent_runs r on r.id=f.run_id join public.agent_reviews rv on rv.finding_id=f.id and rv.decision='ACCEPT'
   where y.mmv_id=pr.mmv_id and y.model_year=pr.model_year and y.status='ACTIVE'
    and r.agent_type='PRODUCT_YEAR' and f.finding_type='NEW_PRODUCT_YEAR'
    and f.proposal->>'mmvId'=pr.mmv_id::text and f.proposal->>'modelYear'=pr.model_year::text
    and exists(select from public.agent_evidence ae where ae.finding_id=f.id and public.qa_commercial_url_allowed(pr.brand,ae.source_url))
    and not exists(select from public.agent_reviews newer where newer.finding_id=f.id and (newer.created_at,newer.id)>(rv.created_at,rv.id))) then
  return '{"state":"FIPE_REQUIRED","reason":"FIPE_REQUIRED","recovery":"CONFIRMED_MAPPING_OR_OFFICIAL_MY_EVIDENCE"}';end if;
 scope:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',pr.brand,jsonb_build_object('mmvId',pr.mmv_id,
  'productId',pr.id::text,'model',pr.model,'version',pr.version,'modelYear',pr.model_year),null);
 if scope->>'reason'='DEPENDENCY_OR_REVIEW_BLOCKED' then
  return '{"state":"AWAITING_REVIEW","reason":"SCOPED_IDENTITY_OR_SPEC_REVIEW","recovery":"HUMAN_REVIEW_OR_NEW_EVIDENCE"}';end if;
 panel:=public.qa_runtime_spec_panel(pr);
 if panel is null then return '{"state":"AWAITING_SOURCE","reason":"NO_VERIFIED_TRIM_MY_SNAPSHOT","recovery":"NEW_OFFICIAL_SOURCE_OR_SCHEDULED_SOURCE_REFRESH"}';end if;
 select * into state from public.qa_runtime_target_state where stage='SPEC_INTELLIGENCE' and product_id=pr.id;
 if state.details->>'inputVersion'=public.qa_runtime_spec_input(pr,panel) then return state.details||jsonb_build_object('state',state.state,'reason',state.reason,'recovery',state.recovery,'cached',true);end if;
 return jsonb_build_object('state','READY_SOURCE_INVESTIGATION','reason','VERIFIED_TRIM_MY_SOURCE','recovery','AUTOMATIC_WORKER_INVESTIGATION','panel',panel);
end $function$;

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
 if not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=pr.mmv_id and status='CONFIRMED'
    and not public.qa_s28g_niro_variant_conflict(mmv_id,fipe_code))
 and not exists(select from public.catalog_mmv_model_years y join public.agent_findings f on f.id=y.source_finding_id
    join public.agent_runs r on r.id=f.run_id join public.agent_reviews d on d.finding_id=f.id and d.decision='ACCEPT'
    where y.mmv_id=pr.mmv_id and y.status='ACTIVE' and y.model_year=pr.model_year and r.agent_type='PRODUCT_YEAR'
     and f.finding_type='NEW_PRODUCT_YEAR' and f.proposal->>'mmvId'=pr.mmv_id::text
     and f.proposal->>'modelYear'=pr.model_year::text and exists(select from public.agent_evidence e where e.finding_id=f.id and e.source_url like 'https://%')
     and not exists(select from public.agent_reviews newer where newer.finding_id=f.id and (newer.created_at,newer.id)>(d.created_at,d.id)))
 then return '{"state":"FIPE_REQUIRED"}';end if;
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
end $function$;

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
 'historicalCoverage','CURRENT_FEED_ONLY_HISTORICAL_GAPS_REQUIRE_ARCHIVED_SOURCE') from p cross join facts f;
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28e_checkpoint(p qa_execution_policy_revisions)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select md5(jsonb_build_array('28K.2',p.version,
  (select max(confirmed_at) from public.agent_source_change_events where confirmation_status='CONFIRMED'),
  (select max(created_at) from public.agent_dependency_events where event_type='DEPENDENCY_READY'),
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
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28l_replan_revision(p qa_execution_policy_revisions)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select md5(jsonb_build_array('28L.HOTFIX.1',p.version,
  (select max(confirmed_at) from public.agent_source_change_events where confirmation_status='CONFIRMED'),
  (select max(created_at) from public.agent_dependency_events where event_type='DEPENDENCY_READY'),
  (select max(scanned_at) from public.qa_s28e_windows),
  (select jsonb_build_array(count(*),max(completed_at)) from public.agent_jobs where status='COMPLETED'),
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
  (select jsonb_build_array(count(*),max(updated_at)) from public.product_public_prices),
  (select jsonb_build_array(count(*),max(observed_at)) from public.agent_price_observations),
  (select jsonb_build_array(count(*),max(id)) from public.agent_fipe_valuation_history),
  date_trunc('hour',now()))::text)
$function$;
drop trigger qa_autonomy_input_changed on public.catalog_models;
drop trigger qa_autonomy_input_changed on public.product_public_prices;
drop trigger qa_autonomy_input_changed on public.product_specs;
drop trigger qa_autonomy_input_changed on public.agent_source_snapshots;
drop function public.qa_autonomy_input_changed();
drop function public.qa_watcher_schedule_contract();
drop function public.qa_autonomy_coverage();
commit;
