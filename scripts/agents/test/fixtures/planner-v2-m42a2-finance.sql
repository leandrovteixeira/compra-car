-- Isolated certification fixture. Real QA financial function bodies; NO provider or QA connection.
-- Source data are fixtures. Unexercised legacy/provider paths raise, never authorize.
create table if not exists public.agent_ai_usage_events ("id" uuid,"job_id" uuid,"run_id" uuid,"agent_type" text,"market" text,"brand" text,"provider" text,"model" text,"input_tokens" bigint,"output_tokens" bigint,"total_tokens" bigint,"web_search_count" integer,"estimated_cost_usd" numeric(14,6),"reason" text,"created_at" timestamp with time zone,"intended_run_id" uuid);
alter table public.agent_ai_usage_events add column if not exists "id" uuid;
alter table public.agent_ai_usage_events alter column "id" set default gen_random_uuid();
alter table public.agent_ai_usage_events add column if not exists "job_id" uuid;
alter table public.agent_ai_usage_events add column if not exists "run_id" uuid;
alter table public.agent_ai_usage_events add column if not exists "agent_type" text;
alter table public.agent_ai_usage_events add column if not exists "market" text;
alter table public.agent_ai_usage_events add column if not exists "brand" text;
alter table public.agent_ai_usage_events add column if not exists "provider" text;
alter table public.agent_ai_usage_events alter column "provider" set default 'openai'::text;
alter table public.agent_ai_usage_events add column if not exists "model" text;
alter table public.agent_ai_usage_events add column if not exists "input_tokens" bigint;
alter table public.agent_ai_usage_events alter column "input_tokens" set default 0;
alter table public.agent_ai_usage_events add column if not exists "output_tokens" bigint;
alter table public.agent_ai_usage_events alter column "output_tokens" set default 0;
alter table public.agent_ai_usage_events add column if not exists "total_tokens" bigint;
alter table public.agent_ai_usage_events alter column "total_tokens" set default 0;
alter table public.agent_ai_usage_events add column if not exists "web_search_count" integer;
alter table public.agent_ai_usage_events alter column "web_search_count" set default 0;
alter table public.agent_ai_usage_events add column if not exists "estimated_cost_usd" numeric(14,6);
alter table public.agent_ai_usage_events alter column "estimated_cost_usd" set default 0;
alter table public.agent_ai_usage_events add column if not exists "reason" text;
alter table public.agent_ai_usage_events add column if not exists "created_at" timestamp with time zone;
alter table public.agent_ai_usage_events alter column "created_at" set default now();
alter table public.agent_ai_usage_events add column if not exists "intended_run_id" uuid;
create table if not exists public.agent_spend_budgets ("budget_key" text,"cap_usd" numeric(12,6),"reserved_usd" numeric(12,6),"created_at" timestamp with time zone);
alter table public.agent_spend_budgets add column if not exists "budget_key" text;
alter table public.agent_spend_budgets add column if not exists "cap_usd" numeric(12,6);
alter table public.agent_spend_budgets add column if not exists "reserved_usd" numeric(12,6);
alter table public.agent_spend_budgets alter column "reserved_usd" set default 0;
alter table public.agent_spend_budgets add column if not exists "created_at" timestamp with time zone;
alter table public.agent_spend_budgets alter column "created_at" set default now();
create table if not exists public.agent_spend_reservations ("id" uuid,"budget_key" text,"model" text,"amount_usd" numeric(12,6),"status" text,"created_at" timestamp with time zone,"completed_at" timestamp with time zone,"actual_cost_usd" numeric(12,6),"reconciliation_source" text,"reconciled_at" timestamp with time zone,"job_id" uuid);
alter table public.agent_spend_reservations add column if not exists "id" uuid;
alter table public.agent_spend_reservations alter column "id" set default gen_random_uuid();
alter table public.agent_spend_reservations add column if not exists "budget_key" text;
alter table public.agent_spend_reservations add column if not exists "model" text;
alter table public.agent_spend_reservations add column if not exists "amount_usd" numeric(12,6);
alter table public.agent_spend_reservations add column if not exists "status" text;
alter table public.agent_spend_reservations alter column "status" set default 'PENDING'::text;
alter table public.agent_spend_reservations add column if not exists "created_at" timestamp with time zone;
alter table public.agent_spend_reservations alter column "created_at" set default now();
alter table public.agent_spend_reservations add column if not exists "completed_at" timestamp with time zone;
alter table public.agent_spend_reservations add column if not exists "actual_cost_usd" numeric(12,6);
alter table public.agent_spend_reservations add column if not exists "reconciliation_source" text;
alter table public.agent_spend_reservations add column if not exists "reconciled_at" timestamp with time zone;
alter table public.agent_spend_reservations add column if not exists "job_id" uuid;
create table if not exists public.qa_agent_spend_evidence ("id" uuid,"reservation_id" uuid,"evidence_kind" text,"external_reference" text,"evidence_uri" text,"attested_by" uuid,"confirmed_cost_usd" numeric(18,6),"recorded_at" timestamp with time zone);
alter table public.qa_agent_spend_evidence add column if not exists "id" uuid;
alter table public.qa_agent_spend_evidence alter column "id" set default gen_random_uuid();
alter table public.qa_agent_spend_evidence add column if not exists "reservation_id" uuid;
alter table public.qa_agent_spend_evidence add column if not exists "evidence_kind" text;
alter table public.qa_agent_spend_evidence add column if not exists "external_reference" text;
alter table public.qa_agent_spend_evidence add column if not exists "evidence_uri" text;
alter table public.qa_agent_spend_evidence add column if not exists "attested_by" uuid;
alter table public.qa_agent_spend_evidence add column if not exists "confirmed_cost_usd" numeric(18,6);
alter table public.qa_agent_spend_evidence add column if not exists "recorded_at" timestamp with time zone;
alter table public.qa_agent_spend_evidence alter column "recorded_at" set default now();
create table if not exists public.qa_budget_admission_events ("id" bigint,"job_id" uuid,"reservation_id" uuid,"reason" text,"created_at" timestamp with time zone);
alter table public.qa_budget_admission_events add column if not exists "id" bigint;
alter table public.qa_budget_admission_events add column if not exists "job_id" uuid;
alter table public.qa_budget_admission_events add column if not exists "reservation_id" uuid;
alter table public.qa_budget_admission_events add column if not exists "reason" text;
alter table public.qa_budget_admission_events add column if not exists "created_at" timestamp with time zone;
alter table public.qa_budget_admission_events alter column "created_at" set default now();
create table if not exists public.qa_budget_overage_evidence ("reservation_id" uuid,"confirmed_usd" numeric(12,6),"external_reference" text,"attested_by" uuid,"created_at" timestamp with time zone);
alter table public.qa_budget_overage_evidence add column if not exists "reservation_id" uuid;
alter table public.qa_budget_overage_evidence add column if not exists "confirmed_usd" numeric(12,6);
alter table public.qa_budget_overage_evidence add column if not exists "external_reference" text;
alter table public.qa_budget_overage_evidence add column if not exists "attested_by" uuid;
alter table public.qa_budget_overage_evidence add column if not exists "created_at" timestamp with time zone;
alter table public.qa_budget_overage_evidence alter column "created_at" set default now();
create table if not exists public.qa_budget_policy ("singleton" boolean,"pilot_brand" text,"enabled" boolean);
alter table public.qa_budget_policy add column if not exists "singleton" boolean;
alter table public.qa_budget_policy alter column "singleton" set default true;
alter table public.qa_budget_policy add column if not exists "pilot_brand" text;
alter table public.qa_budget_policy add column if not exists "enabled" boolean;
alter table public.qa_budget_policy alter column "enabled" set default false;
create table if not exists public.qa_execution_authorizations ("job_id" uuid,"reservation_id" uuid,"policy_version" bigint,"request_hash" text,"maximum_usd" numeric(12,6),"attempted_at" timestamp with time zone);
alter table public.qa_execution_authorizations add column if not exists "job_id" uuid;
alter table public.qa_execution_authorizations add column if not exists "reservation_id" uuid;
alter table public.qa_execution_authorizations add column if not exists "policy_version" bigint;
alter table public.qa_execution_authorizations add column if not exists "request_hash" text;
alter table public.qa_execution_authorizations add column if not exists "maximum_usd" numeric(12,6);
alter table public.qa_execution_authorizations add column if not exists "attempted_at" timestamp with time zone;
alter table public.qa_execution_authorizations alter column "attempted_at" set default now();
create table if not exists public.qa_financial_baseline ("singleton" boolean,"cut_key" uuid,"cutoff_at" timestamp with time zone,"actor_id" uuid,"policy_version" bigint,"reason" text,"preflight" jsonb,"legacy_reservations" jsonb);
alter table public.qa_financial_baseline add column if not exists "singleton" boolean;
alter table public.qa_financial_baseline alter column "singleton" set default true;
alter table public.qa_financial_baseline add column if not exists "cut_key" uuid;
alter table public.qa_financial_baseline add column if not exists "cutoff_at" timestamp with time zone;
alter table public.qa_financial_baseline add column if not exists "actor_id" uuid;
alter table public.qa_financial_baseline add column if not exists "policy_version" bigint;
alter table public.qa_financial_baseline add column if not exists "reason" text;
alter table public.qa_financial_baseline add column if not exists "preflight" jsonb;
alter table public.qa_financial_baseline add column if not exists "legacy_reservations" jsonb;
create table if not exists public.qa_openai_send_decisions ("id" bigint,"agent" text,"job_id" uuid,"policy_version" bigint,"scope" text,"result" text,"created_at" timestamp with time zone);
alter table public.qa_openai_send_decisions add column if not exists "id" bigint;
alter table public.qa_openai_send_decisions add column if not exists "agent" text;
alter table public.qa_openai_send_decisions add column if not exists "job_id" uuid;
alter table public.qa_openai_send_decisions add column if not exists "policy_version" bigint;
alter table public.qa_openai_send_decisions add column if not exists "scope" text;
alter table public.qa_openai_send_decisions add column if not exists "result" text;
alter table public.qa_openai_send_decisions add column if not exists "created_at" timestamp with time zone;
alter table public.qa_openai_send_decisions alter column "created_at" set default now();
create or replace function public.agent_spend_reserve_remaining(p_budget_key text, p_model text, p_max_amount_usd numeric) returns jsonb language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_AGENT_SPEND_RESERVE_REMAINING';end $fixture$;
create or replace function public.qa_commercial_source_allowed(p qa_execution_policy_revisions, j agent_jobs) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_COMMERCIAL_SOURCE_ALLOWED';end $fixture$;
create or replace function public.qa_operator_fipe_allowed(p qa_execution_policy_revisions, j agent_jobs) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_OPERATOR_FIPE_ALLOWED';end $fixture$;
create or replace function public.qa_s28_fipe_batch_contains(p qa_execution_policy_revisions, p_mmv text, p_evidence text) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28_FIPE_BATCH_CONTAINS';end $fixture$;
create or replace function public.qa_s28_fipe_batch_open(p qa_execution_policy_revisions) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28_FIPE_BATCH_OPEN';end $fixture$;
create or replace function public.qa_s28_fipe_batch_ready(p qa_execution_policy_revisions) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28_FIPE_BATCH_READY';end $fixture$;
create or replace function public.qa_s28_fipe_pilot_current(p qa_execution_policy_revisions) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28_FIPE_PILOT_CURRENT';end $fixture$;
create or replace function public.qa_s28_price_batch_job_allowed(p qa_execution_policy_revisions, j agent_jobs, require_permit boolean DEFAULT true) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28_PRICE_BATCH_JOB_ALLOWED';end $fixture$;
create or replace function public.qa_s28b_fipe_proposal(p_mmv uuid) returns jsonb language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28B_FIPE_PROPOSAL';end $fixture$;
create or replace function public.qa_s28b_spec_source_entry_valid(e jsonb, approved boolean DEFAULT true) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28B_SPEC_SOURCE_ENTRY_VALID';end $fixture$;
create or replace function public.qa_s28b_stage_proposal(p_agent text, p_brand text, p_target jsonb, p_handoff uuid DEFAULT NULL::uuid) returns jsonb language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28B_STAGE_PROPOSAL';end $fixture$;
create or replace function public.qa_s28f_allowed(p qa_execution_policy_revisions, j agent_jobs) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28F_ALLOWED';end $fixture$;
create or replace function public.qa_s28g_job_allowed(p qa_execution_policy_revisions, j agent_jobs) returns boolean language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28G_JOB_ALLOWED';end $fixture$;
create or replace function public.qa_s28j_result(j agent_jobs, rid uuid, answer text) returns jsonb language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28J_RESULT';end $fixture$;
create or replace function public.qa_s28k_fipe_years() returns TABLE(candidate uuid, mid uuid, yr integer, brand text, event_key text, history_id bigint) language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_S28K_FIPE_YEARS';end $fixture$;
create or replace function public.qa_watcher_apply_flight(j agent_jobs, rid uuid, assessment text, i integer, o integer, cost numeric) returns jsonb language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_WATCHER_APPLY_FLIGHT';end $fixture$;
create or replace function public.qa_watcher_schedule_contract() returns jsonb language plpgsql as $fixture$begin raise exception 'UNEXERCISED_LEGACY_PATH_QA_WATCHER_SCHEDULE_CONTRACT';end $fixture$;
set check_function_bodies=false;
CREATE OR REPLACE FUNCTION public.qa_agent_spend_admit_job(p_job_id uuid, p_budget_key text, p_model text, p_max_amount_usd numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_financial_job(p_job_id) is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs; existing public.agent_spend_reservations; admission jsonb; reservation_id uuid;p public.qa_execution_policy_revisions;why text;
begin
  -- All callers, including compatibility clients, take the existing global financial lock.
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into j from public.agent_jobs where id=p_job_id for update;
  if not found or j.status<>'RUNNING' or p_model is distinct from j.job_type
    or p_budget_key is distinct from concat('qa:',upper(j.market),':',
      regexp_replace(upper(btrim(j.brand)),'\s+',' ','g'),':',j.job_type)
  then raise exception 'COST_INVALID_SCOPE'; end if;
  select * into existing from public.agent_spend_reservations where job_id=p_job_id;
  if found then
    -- A worker replay cannot prove the original attempt never reached the provider.
    raise exception 'COST_JOB_ALREADY_ADMITTED';
  end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if j.input->>'provider'='flight-paid' then
    if p_max_amount_usd is distinct from (j.input->>'usd')::numeric or not public.qa_s28_flight_match(p,j,false)
      then raise exception 'COST_FINANCIAL_PREFLIGHT_REQUIRED';end if;
  else
    admission:=public.qa_runtime_job_contract(p,j);
    why:=public.qa_s28i_finance(p,j.brand,p_max_amount_usd,false,j.job_type,0);
    if admission->>'allowed' is distinct from 'true' or admission->>'financialPreflightRequired' is distinct from 'true'
      or why is distinct from 'ELIGIBLE' then raise exception 'COST_FINANCIAL_PREFLIGHT_REQUIRED';end if;
  end if;
  if exists(select 1 from public.qa_financial_baseline where singleton) then
    if p_max_amount_usd is null or p_max_amount_usd<=0 or p_max_amount_usd>2
      or p_max_amount_usd<>round(p_max_amount_usd,6)
    then raise exception 'COST_INVALID_RESERVATION'; end if;
    perform 1 from public.agent_spend_budgets where budget_key=p_budget_key for update;
    if not found then raise exception 'COST_BUDGET_NOT_CONFIGURED'; end if;
    if public.qa_s28_key_available(p_budget_key)<p_max_amount_usd
      then raise exception 'COST_BUDGET_EXHAUSTED'; end if;

    update public.agent_spend_budgets set reserved_usd=reserved_usd+p_max_amount_usd
      where budget_key=p_budget_key;
    insert into public.agent_spend_reservations(budget_key,model,amount_usd,job_id,created_at)
      values(p_budget_key,p_model,p_max_amount_usd,p_job_id,clock_timestamp())
      returning id into reservation_id;
    return jsonb_build_object('id',reservation_id,'reservedUsd',p_max_amount_usd);
  end if;

  admission:=public.agent_spend_reserve_remaining(p_budget_key,p_model,p_max_amount_usd);
  update public.agent_spend_reservations set job_id=p_job_id where id=(admission->>'id')::uuid;
  return admission;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.qa_agent_spend_close_job(p_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare entry public.agent_spend_reservations;
begin
  select * into entry from public.agent_spend_reservations where id=p_id and job_id is not null
    and budget_key like 'qa:%' for update;
  if not found then raise exception 'COST_RESERVATION_NOT_FOUND'; end if;
  if entry.status='PENDING' then
    perform public.agent_spend_complete(p_id,false);
    return 'UNKNOWN';
  end if;
  return entry.status;
end $function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_authorize_request(p_job uuid, p_version bigint, p_hash text, p_usd numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_financial_job(p_job) is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare p public.qa_execution_policy_revisions; r public.agent_spend_reservations;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') or p.version<>p_version
    then raise exception 'COST_POLICY_NOT_ACTIVE'; end if;
  select * into strict r from public.agent_spend_reservations
    where job_id=p_job and status='PENDING' and budget_key like 'qa:%' for update;
  if p_usd is null or p_usd<=0 or p_usd>least(r.amount_usd,p.agent_day_usd)
    then raise exception 'COST_ENVELOPE_NOT_RESERVED'; end if;
  insert into public.qa_execution_authorizations values(p_job,r.id,p_version,p_hash,p_usd,now())
    on conflict(job_id) do nothing;
  if not found then raise exception 'COST_REQUEST_ALREADY_ATTEMPTED'; end if;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_checkpoint(p_job uuid, p_claimed timestamp with time zone, p_outcome jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs;
begin
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed
 and job_type in ('MMV_DISCOVERY','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE','BRAND_CONNECTOR','PRODUCT_YEAR','WATCHER') and market='BR' and input->>'provider'='flight-paid' for update;
 if p_outcome#>>'{diagnostic,clientRequestId}' is distinct from j.id::text
 or jsonb_typeof(p_outcome->'diagnostic') is distinct from 'object'
 or not (p_outcome ? 'receipt') or octet_length(p_outcome::text)>32768 then raise exception 'INVALID_FLIGHT_OUTCOME';end if;
 if j.input ? 'mmvFlight' then
  if j.input->'mmvFlight' is distinct from p_outcome then raise exception 'FLIGHT_OUTCOME_CONFLICT';end if;
  return;
 end if;
 if j.status<>'RUNNING' then raise exception 'FLIGHT_CLAIM_CLOSED';end if;
 update public.agent_jobs set input=input||jsonb_build_object('mmvFlight',p_outcome),updated_at=now() where id=p_job;
end $function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_finish(p_job uuid, p_claimed timestamp with time zone, p_receipt jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs;r public.agent_spend_reservations;sent boolean;rid uuid:=gen_random_uuid();
 i int;o int;cached int;cost numeric;ref text;ok boolean;proposed jsonb;outcome jsonb;diag jsonb;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed and input->>'provider'='flight-paid' for update;
 if j.status<>'RUNNING' then return j.run_id;end if;
 -- A previously committed checkpoint wins over a lost response or a timeout sweep.
 if j.input ? 'mmvFlight' or p_receipt ? 'diagnostic' then
  outcome:=coalesce(j.input->'mmvFlight',p_receipt);
  if outcome#>>'{diagnostic,clientRequestId}' is distinct from j.id::text then raise exception 'FLIGHT_SCOPE_INVALID';end if;
  diag:=outcome->'diagnostic';
  p_receipt:=nullif(outcome->'receipt','null'::jsonb);
 end if;
 select * into r from public.agent_spend_reservations where job_id=j.id;
 select exists(select from public.qa_openai_send_decisions where job_id=j.id and result='ALLOWED') into sent;
 if r.id is not null then perform public.qa_agent_spend_close_job(r.id);end if;
 if not sent and r.id is not null then
  perform public.qa_agent_spend_settle_with_evidence(r.id,0,'PROVEN_NOT_SENT','gate-denied-'||j.id);
 end if;
 if p_receipt is null then
  update public.agent_jobs set status='FAILED',completed_at=now(),updated_at=now(),
    error=jsonb_build_object('code',case when sent then 'OPENAI_USAGE_UNKNOWN' else 'FLIGHT_NOT_SENT' end,
    'technical',coalesce(diag,jsonb_build_object('code','INTERRUPTED_WITHOUT_RECEIPT')))
    where id=j.id;
  if j.job_type='WATCHER' then
   update public.watcher_ai_revision_jobs set state='FAILED',finished_at=now(),
    failure_code=case when sent then 'OPENAI_USAGE_UNKNOWN' else 'FLIGHT_NOT_SENT' end
    where worker_job_id=j.id and state='RUNNING';
   update public.qa_watcher_flight_state set state=case when sent then 'UNKNOWN' else 'INVESTIGATING' end,
    reason=case when sent then 'OPENAI_USAGE_UNKNOWN' else 'FLIGHT_NOT_SENT' end,
    recovery=case when sent then 'FINANCIAL_RECONCILIATION_NO_PAID_REPLAY' else 'BOUNDED_UNSENT_CONFIGURATION_RECOVERY' end,
    checked_at=now(),retry_at=case when not sent then now()+interval '5 minutes' end where job_id=j.id;
  end if;
  return null;
 end if;
 i:=(p_receipt->>'input')::int;o:=(p_receipt->>'output')::int;cached:=(p_receipt->>'cached')::int;ref:=p_receipt->>'id';
 if not sent or r.id is null or coalesce(ref,'')!~'^resp_[a-zA-Z0-9_-]{5,200}$'
  or i is null or o is null or cached is null or i<=0 or o<0 or cached not between 0 and i
  or p_receipt->>'model' is distinct from 'gpt-4.1-mini-2025-04-14'
 then raise exception 'INVALID_OPENAI_USAGE';end if;
 cost:=ceil((i-cached)*0.4+cached*0.1+o*1.6)/1000000::numeric;
 perform public.qa_agent_spend_settle_with_evidence(r.id,cost,'PROVIDER_USAGE',ref,'https://api.openai.com/v1/responses/'||ref);
 ok:=length(trim(coalesce(p_receipt->>'assessment','')))>0;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,started_at,completed_at,input,summary,created_by)
 values(rid,j.job_type,case when ok then 'COMPLETED' else 'FAILED' end,j.market,j.brand,'openai',j.claimed_at,clock_timestamp(),j.input-'mmvFlight',
 jsonb_build_object('assessment',left(p_receipt->>'assessment',5000),'responseId',ref,'cachedTokens',cached,'reviewOnly',true,'technical',diag),j.created_by);
 insert into public.agent_ai_usage_events(job_id,run_id,agent_type,market,brand,model,input_tokens,output_tokens,total_tokens,estimated_cost_usd,reason)
 values(j.id,rid,j.job_type,j.market,j.brand,p_receipt->>'model',i,o,i+o,cost,case when j.job_type='MMV_DISCOVERY' then 'MMV_CONFLICT_REVIEW' else 'EVIDENCE_REVIEW' end);
 update public.agent_jobs set status=case when ok then 'COMPLETED' else 'FAILED' end,completed_at=clock_timestamp(),updated_at=now(),run_id=rid,
 error=case when not ok then jsonb_build_object('code','NO_ASSESSMENT') end where id=j.id;
 if ok and j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE','BRAND_CONNECTOR','PRODUCT_YEAR') then
  begin
   proposed:=public.qa_s28j_result(j,rid,trim(p_receipt->>'assessment'));
  exception when others then proposed:=jsonb_build_object('state','REVIEW_ERROR','sqlstate',sqlstate);
  end;
  update public.agent_runs set summary=summary||proposed where id=rid;
 end if;
 if j.job_type='WATCHER' then
  begin
   proposed:=public.qa_watcher_apply_flight(j,rid,trim(p_receipt->>'assessment'),i,o,cost);
  exception when others then
   proposed:=jsonb_build_object('state','INVESTIGATING','reason','WATCHER_EVIDENCE_INVALID','sqlstate',sqlstate);
   update public.watcher_ai_revision_jobs set state='FAILED',finished_at=now(),failure_code='WATCHER_EVIDENCE_INVALID',
    input_tokens=i,output_tokens=o,estimated_cost_usd=cost where worker_job_id=j.id and state='RUNNING';
   update public.agent_jobs set status='FAILED',error='{"code":"WATCHER_EVIDENCE_INVALID"}' where id=j.id;
   update public.agent_runs set status='FAILED' where id=rid;
   update public.qa_watcher_flight_state set state='INVESTIGATING',reason='WATCHER_EVIDENCE_INVALID',
    recovery='NEW_EVIDENCE_NO_UNCHANGED_PAID_REPLAY',retry_at=null,checked_at=now(),details=details||proposed where job_id=j.id;
  end;
  update public.agent_runs set summary=summary||proposed where id=rid;
 end if;
 return rid;
end $function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_match(p qa_execution_policy_revisions, j agent_jobs, held boolean)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(j.job_type in ('MMV_DISCOVERY','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE','BRAND_CONNECTOR','PRODUCT_YEAR','WATCHER') and j.market='BR' and j.input->>'provider'='flight-paid'
 and j.input->>'revision'=p.version::text and j.input->>'scope'=c->>'scope' and j.input->>'hash'=c->>'hash'
 and (case when j.job_type='MMV_DISCOVERY' then j.input->>'finding'=c->>'finding'
 else (j.job_type in ('BRAND_CONNECTOR','PRODUCT_YEAR','WATCHER') or
   (j.input->>'mmvId'=c->>'mmvId' and j.input->>'productId'=c->>'productId'))
 and not exists(select from public.agent_jobs z join public.qa_openai_send_decisions t on t.job_id=z.id
 where z.input->>'scope'=c->>'scope' and t.result='ALLOWED') end) and (j.input->>'usd')::numeric=(c->>'usd')::numeric
 and (j.job_type<>'WATCHER' or (j.created_by=p.actor_id
  and j.input->>'watcherRevisionId'=c->>'revisionId' and j.input->>'sourceFingerprint'=c->>'sourceFingerprint'
  and public.qa_runtime_worker_ready('WATCHER_FLIGHT_V1')
  and public.qa_watcher_schedule_contract()->>'allowed'='true'
  and not exists(select from public.watcher_ai_revision_jobs a where a.revision_id=(j.input->>'watcherRevisionId')::uuid
   and (a.worker_job_id is distinct from j.id or a.state<>'RUNNING'))))
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')
 and public.qa_s28i_finance(p,j.brand,(c->>'usd')::numeric,held,j.job_type,octet_length(c->>'wire'))='ELIGIBLE'
 and not exists(select from public.agent_jobs x where x.status='RUNNING' and x.id<>j.id),false)
 from (select public.qa_s28j_resolve(j) c) q
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_flight_reserve(p_job uuid, p_claimed timestamp with time zone)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_financial_job(p_job) is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs;p public.qa_execution_policy_revisions;k text;receipt jsonb;c jsonb;usd numeric;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed for update;
 if not public.qa_s28_flight_match(p,j,false) then raise exception 'COST_JOB_NOT_PERMITTED';end if;
 c:=public.qa_s28j_resolve(j);
 if c->>'hash' is distinct from j.input->>'hash' then raise exception 'STALE_EVIDENCE';end if;
 usd:=(c->>'usd')::numeric;
 k:=concat('qa:BR:',j.brand,':',j.job_type);
 insert into public.agent_spend_budgets(budget_key,cap_usd,reserved_usd) values(k,p.month_usd,0)
 on conflict(budget_key) do nothing;
 -- The singleton is held and flight_match has checked all rolling limits and the slot.
 receipt:=public.qa_agent_spend_admit_job(j.id,k,j.job_type,usd);
 insert into public.qa_budget_admission_events(job_id,reservation_id,reason)
 values(j.id,(receipt->>'id')::uuid,'ADMITTED');
 if receipt->>'id' is null then raise exception 'COST_ADMISSION_FAILED';end if;
 perform public.qa_s28_authorize_request(j.id,p.version,c->>'hash',usd);
 if j.job_type='WATCHER' then
  insert into public.watcher_ai_revision_jobs(revision_id,source_id,model,worker_job_id)
   values((j.input->>'watcherRevisionId')::uuid,'motor1-br-pilot','gpt-4.1-mini-2025-04-14',j.id);
  update public.qa_watcher_flight_state set state='RUNNING',reason='GLOBAL_FINANCIAL_PREFLIGHT_ADMITTED',checked_at=now(),
   details=details||jsonb_build_object('reservationId',receipt->>'id','maximumUsd',usd,'requestHash',c->>'hash')
   where revision_id=(j.input->>'watcherRevisionId')::uuid;
 end if;
 return c->>'wire';
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_gate_openai_send(p_agent text, p_job uuid, p_scope text, p_hash text, p_count boolean DEFAULT false)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_financial_job(p_job) is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare p public.qa_execution_policy_revisions; decision text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p_agent='WATCHER' then p:=public.qa_watcher_execution_policy(p);end if;
  decision:=case
    when p.version is null then 'POLICY_UNAVAILABLE'
    when p.paused or p.mode='DISABLED' then 'OFF'
    when p.mode='SHADOW' then 'SHADOW'
    when not public.qa_s28_agent_enabled(p.profiles,p_agent) then 'AGENT_DISABLED'
    when p.mode<>'SUPERVISED' then 'DISPATCHER_UNAVAILABLE'
    when p.profiles ? 'jobUsd' or exists(select from public.agent_jobs where id=p_job and input->>'provider'='flight-paid')
    then case
    when p_job is null then 'AUTHORIZATION_REQUIRED'
    when not exists(select from public.qa_budget_policy where singleton and enabled) then 'OFF'
    when p.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' then 'AUTHORIZATION_REQUIRED'
    when exists(select from public.qa_openai_send_decisions where job_id=p_job and result='ALLOWED') then 'ALREADY_ATTEMPTED'
    when not exists(select from public.agent_jobs j where j.id=p_job and j.status='RUNNING' and j.job_type=p_agent
      and public.qa_s28_brand_policy_reason(p,j.brand,p_agent,true)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and (p.profiles->>'jobUsd')::numeric>0 and (p.profiles#>>array['brandPlanner','limitsByStage',p_agent,'maximumExposureUsd'])::numeric>0)
      then 'AUTHORIZATION_REQUIRED'
    when not p_count and exists(
      select from public.qa_execution_authorizations a join public.agent_jobs j on j.id=a.job_id
      join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
      where j.id=p_job and j.input->>'provider'='flight-paid' and p_scope=j.market||':'||j.brand
      and public.qa_s28_flight_match(p,j,true) and a.policy_version=p.version
      and a.request_hash=p_hash and j.input->>'hash'=p_hash and r.status='PENDING'
      and r.amount_usd=a.maximum_usd and r.amount_usd=(j.input->>'usd')::numeric
    ) then 'ALLOWED'
    else 'AUTHORIZATION_REQUIRED' end
    when p_job is not null and not exists(select from public.qa_budget_policy where singleton and enabled) then 'OFF'
    when p.profiles#>>'{priceBatch,status}'='OPEN' and not exists(
      select from public.agent_jobs j where j.id=p_job and j.status='RUNNING'
        and j.job_type=p_agent and public.qa_s28_price_batch_job_allowed(p,j)
    ) then 'AUTHORIZATION_REQUIRED'
    when p_count and p.profiles#>>'{priceBatch,status}'='OPEN' and not exists(
      select from public.agent_jobs j where j.id=p_job and j.input->>'priceCountHash'=p_hash
    ) then 'AUTHORIZATION_REQUIRED'
    when p_count and p.profiles#>>'{priceBatch,status}'='OPEN' and exists(
      select from public.qa_openai_send_decisions where job_id=p_job and result='COUNT_ALLOWED'
    ) then 'ALREADY_ATTEMPTED'
    when not p_count and p.profiles#>>'{priceBatch,status}'='OPEN' and not exists(
      select from public.qa_openai_send_decisions where job_id=p_job and result='COUNT_ALLOWED'
        and policy_version=p.version
    ) then 'AUTHORIZATION_REQUIRED'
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
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.agent_spend_complete(p_id uuid, p_usage_known boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  update public.agent_spend_reservations
    set status = case when p_usage_known then 'COMPLETED' else 'UNKNOWN' end,
        completed_at = now()
  where id = p_id and status = 'PENDING';
  if not found then raise exception 'COST_RESERVATION_NOT_PENDING'; end if;
  -- Full reserve is intentionally retained, even if actual usage is lower.
end $function$

;
CREATE OR REPLACE FUNCTION public.qa_agent_spend_settle_with_evidence(p_reservation_id uuid, p_cost_usd numeric, p_evidence_kind text, p_external_reference text, p_evidence_uri text DEFAULT NULL::text, p_attested_by uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r public.agent_spend_reservations;
  evidence public.qa_agent_spend_evidence;
  settlement_source text;
  remaining numeric;
begin
  if p_reservation_id is null
    or p_cost_usd is null or p_cost_usd < 0
    or p_evidence_kind not in ('PROVIDER_USAGE','OPERATOR_CONFIRMED_OPENAI_USAGE','PROVIDER_NO_CHARGE','PROVEN_NOT_SENT')
    or length(btrim(coalesce(p_external_reference,''))) not between 8 and 512
    or (p_evidence_kind in ('PROVIDER_USAGE','PROVIDER_NO_CHARGE')
        and length(btrim(coalesce(p_evidence_uri,''))) < 12)
    or (p_evidence_kind='OPERATOR_CONFIRMED_OPENAI_USAGE' and p_attested_by is null)
    or (p_evidence_kind in ('PROVIDER_NO_CHARGE','PROVEN_NOT_SENT') and p_cost_usd<>0)
  then raise exception 'COST_EVIDENCE_INVALID'; end if;

  -- Lock order matches reconciliation: budget first, reservation second.
  select * into r from public.agent_spend_reservations where id=p_reservation_id;
  if not found or r.budget_key not like 'qa:%' then
    raise exception 'COST_RECONCILIATION_SCOPE_DENIED'; end if;
  perform 1 from public.agent_spend_budgets where budget_key=r.budget_key for update;
  select * into r from public.agent_spend_reservations where id=p_reservation_id for update;

  select * into evidence from public.qa_agent_spend_evidence
    where reservation_id=p_reservation_id;
  if found then
    if evidence.evidence_kind=p_evidence_kind
      and evidence.external_reference=p_external_reference
      and evidence.confirmed_cost_usd=p_cost_usd
      and evidence.evidence_uri is not distinct from p_evidence_uri
      and evidence.attested_by is not distinct from p_attested_by
    then
      return jsonb_build_object('evidenceId',evidence.id,'status','COMPLETED',
        'idempotent',true,'confirmedCostUsd',evidence.confirmed_cost_usd);
    end if;
    raise exception 'COST_ALREADY_RECONCILED'; end if;
  if r.status <> 'UNKNOWN' then raise exception 'COST_RECONCILIATION_INVALID_STATE'; end if;
  if p_cost_usd > r.amount_usd then raise exception 'COST_RECONCILIATION_OVERAGE_REVIEW'; end if;

  settlement_source := case when p_evidence_kind='OPERATOR_CONFIRMED_OPENAI_USAGE'
    then 'OPERATOR_CONFIRMED_OPENAI_USAGE' else 'PROVIDER_USAGE' end;

  -- Under the same transaction, update retained balance and seal evidence.
  remaining := public.agent_spend_reconcile(p_reservation_id,p_cost_usd,settlement_source);
  insert into public.qa_agent_spend_evidence(
    reservation_id,evidence_kind,external_reference,evidence_uri,
    attested_by,confirmed_cost_usd
  ) values (
    p_reservation_id,p_evidence_kind,p_external_reference,p_evidence_uri,
    p_attested_by,p_cost_usd
  ) returning * into evidence;
  return jsonb_build_object('evidenceId',evidence.id,'status','COMPLETED',
    'idempotent',false,'confirmedCostUsd',p_cost_usd,'committedUsd',remaining);
end;
$function$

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
CREATE OR REPLACE FUNCTION public.qa_s28_key_available(p_budget_key text)
 RETURNS numeric
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select greatest(0,b.cap_usd-case when baseline.cutoff_at is null then b.reserved_usd
    else coalesce((
      select sum(greatest(o.confirmed_usd,case when r.status='COMPLETED'
        then coalesce(r.actual_cost_usd,r.amount_usd) else r.amount_usd end))
      from public.agent_spend_reservations r
      left join public.qa_budget_overage_evidence o on o.reservation_id=r.id
      where r.budget_key=b.budget_key and r.created_at>=baseline.cutoff_at
        and (r.status<>'COMPLETED' or r.actual_cost_usd is null or
          r.created_at>=date_trunc('month',statement_timestamp(),'UTC'))
    ),0) end)
  from public.agent_spend_budgets b
  left join public.qa_financial_baseline baseline on baseline.singleton
  where b.budget_key=p_budget_key and b.budget_key like 'qa:%';
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28i_finance(p qa_execution_policy_revisions, b text, usd numeric, held boolean, a text, bytes integer)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare why text;k text;begin
 if a='WATCHER' then p:=public.qa_watcher_execution_policy(p);end if;
 why:=public.qa_price_prev_qa_s28i_finance(p,b,usd,held,a,bytes);
 if why<>'ELIGIBLE' or a not in('PRICE_INTELLIGENCE','WATCHER') or held then return why;end if;
 k:=concat('qa:BR:',b,':',a);
 if exists(select from public.agent_spend_budgets where budget_key=k)
  and public.qa_s28_key_available(k)<usd then return 'AGENT_BUDGET_LIMIT';end if;
 return why;
end $function$

;
CREATE OR REPLACE FUNCTION public.agent_spend_reconcile(p_reservation_id uuid, p_actual_usd numeric, p_source text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_budget_key text;
  v_cap numeric;
  v_reserved numeric;
  v_status text;
  v_original numeric;
  v_actual numeric;
  v_source text;
begin
  if p_reservation_id is null or p_actual_usd is null or
     p_actual_usd<0 or p_source not in
       ('OPERATOR_CONFIRMED_OPENAI_USAGE','PROVIDER_USAGE') then
    raise exception 'COST_RECONCILIATION_INVALID';
  end if;

  select budget_key into v_budget_key
  from public.agent_spend_reservations where id=p_reservation_id;
  if not found or v_budget_key not like 'qa:%' then
    raise exception 'COST_RECONCILIATION_SCOPE_DENIED';
  end if;

  -- Always lock budget first, consistent with reservation admission.
  select cap_usd,reserved_usd into v_cap,v_reserved
  from public.agent_spend_budgets where budget_key=v_budget_key for update;
  if not found then raise exception 'COST_BUDGET_NOT_CONFIGURED'; end if;

  select status,amount_usd,actual_cost_usd,reconciliation_source
    into v_status,v_original,v_actual,v_source
  from public.agent_spend_reservations
  where id=p_reservation_id and budget_key=v_budget_key for update;
  if not found then raise exception 'COST_RESERVATION_NOT_FOUND'; end if;

  if v_status='COMPLETED' and v_actual is not null then
    if v_actual=p_actual_usd and v_source=p_source then
      return v_reserved; -- exact idempotent replay
    end if;
    raise exception 'COST_ALREADY_RECONCILED';
  end if;
  if v_status<>'UNKNOWN' or p_actual_usd>v_original or
     v_reserved < v_original-p_actual_usd then
    raise exception 'COST_RECONCILIATION_INVALID_STATE';
  end if;

  update public.agent_spend_budgets
    set reserved_usd=reserved_usd-(v_original-p_actual_usd)
  where budget_key=v_budget_key;
  update public.agent_spend_reservations
    set status='COMPLETED', actual_cost_usd=p_actual_usd,
        reconciliation_source=p_source,reconciled_at=now()
  where id=p_reservation_id;
  return v_reserved-v_original+p_actual_usd;
end $function$

;
CREATE OR REPLACE FUNCTION public.qa_price_prev_qa_s28i_finance(p qa_execution_policy_revisions, b text, usd numeric, held boolean, a text, bytes integer)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare u record; reason text; limits jsonb:=p.profiles#>array['brandPlanner','limitsByStage',a]; j public.agent_jobs;
begin
 reason:=public.qa_s28_brand_policy_reason(p,b,a,true);
 if reason is distinct from 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then return coalesce(reason,'UNAVAILABLE');end if;
 if p.mode<>'SUPERVISED' then return 'SUPERVISED_REQUIRED';end if;
 if not exists(select from public.qa_budget_policy where singleton and enabled) then return 'GATE_OFF';end if;
 if p.profiles#>>'{operationalChange,after,aiGate}' is distinct from 'true' then return 'UX_GATE_REQUIRED';end if;
 if usd is null or usd<=0 then return 'NO_NEW_EVIDENCE';end if;
 if a<>'MMV_DISCOVERY' and (coalesce((limits->>'maxInputTokens')::int,0)<bytes+1024
 or coalesce((limits->>'maxOutputTokens')::int,0)<800 or coalesce((limits->>'maxAttempts')::int,0)<1)
 then return 'TOKEN_LIMIT';end if;
 if usd>coalesce((p.profiles->>'jobUsd')::numeric,0)
 or usd>coalesce((limits->>'maximumExposureUsd')::numeric,0)
 then return 'JOB_LIMIT';end if;
 select * into u from public.qa_s28_window_usage(a);
 if held then usd:=0;end if;
 if u.day_used+usd>p.day_usd then return 'DAY_LIMIT';end if;
 if u.month_used+usd>p.month_usd then return 'MONTH_LIMIT';end if;
 if u.agent_used+usd>p.agent_day_usd then return 'AGENT_LIMIT';end if;
 if not held and (select count(*) from public.agent_spend_reservations where status='PENDING' and budget_key like 'qa:%')>=p.global_slots then return 'SLOT_BUSY';end if;
 j.job_type:=a;j.brand:=b;
 if public.qa_s28e_open(p,j) is not true then return 'SCHEDULE_WAIT';end if;
 return 'ELIGIBLE';
end $function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_controlled_agent(p_type text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_type='MODEL_YEAR' then 'PRODUCT_YEAR'
    when p_type in ('WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER',
      'FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE') then p_type
  end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28f_key(b text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE STRICT
 SET search_path TO ''
AS $function$
 select case upper(btrim(b)) when 'VW' then 'VOLKSWAGEN' else upper(btrim(b)) end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_runtime_worker_ready(capability text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select from public.qa_runtime_worker_capabilities where disabled_at is null
  and last_seen_at>now()-interval '3 minutes' and capabilities ? capability)
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28_window_usage(p_model text)
 RETURNS TABLE(day_used numeric, month_used numeric, agent_used numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with bounds as (
    select date_trunc('day',statement_timestamp(),'UTC') day_start,
      date_trunc('month',statement_timestamp(),'UTC') month_start
  ), exposure as (
    select r.*,greatest(o.confirmed_usd,case when r.status='COMPLETED' and r.actual_cost_usd is not null
      then r.actual_cost_usd else r.amount_usd end) charge,
      r.status<>'COMPLETED' or r.actual_cost_usd is null unresolved
    from public.agent_spend_reservations r left join public.qa_budget_overage_evidence o on o.reservation_id=r.id
    where r.budget_key like 'qa:%'
      and r.created_at>=coalesce((select cutoff_at from public.qa_financial_baseline where singleton),'-infinity'::timestamptz)
  )
  select coalesce(sum(charge) filter(where unresolved or created_at>=bounds.day_start),0),
    coalesce(sum(charge) filter(where unresolved or created_at>=bounds.month_start),0),
    coalesce(sum(charge) filter(where model=p_model and (unresolved or created_at>=bounds.day_start)),0)
  from exposure cross join bounds;
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when j.job_type='SOURCE_MONITOR' and j.input->>'provider'='commercial-source' then
 coalesce(p.profiles#>>'{agentSchedules,PRICE_INTELLIGENCE,autoRun}'='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent='PRICE_INTELLIGENCE'
  and w.brand=public.qa_s28f_key(j.brand) and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 else public.qa_commercial_previous_qa_s28e_open(p,j) end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_commercial_previous_qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select (j.input->>'provider'='operator-fipe' and public.qa_operator_fipe_allowed(p,j)) or coalesce(p.profiles#>>array['agentSchedules',a,'autoRun']='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent=a and w.brand=public.qa_s28f_key(j.brand)
    and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 from (select case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end a) s
$function$

;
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
  elsif j.input->>'provider'='entity-source-research' then
   ok:=bootsy_authority.entity_research_scope(j) is not null
     and public.qa_runtime_worker_ready('ENTITY_SOURCE_RESEARCH_V1')
     and j.created_by=p.actor_id and j.input->>'revision'=p.version::text;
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
CREATE OR REPLACE FUNCTION public.qa_runtime_job_scope(j agent_jobs)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_array(j.job_type,j.market,j.brand,j.created_by,j.claimed_at,
  ((case when j.input->>'provider'='entity-source-research' then j.input-'entityResearchReceipt' else j.input end)-array['runtimeSpecRunId','commercialRunId','runtimeFailure','sourceMonitorReceipt','sourceReceipt','sourceReceipts',
   'executionDiagnostic','priceRecoveryBundle','agentRecoveryBundle','priceExecutionReceipt','priceDirectProbeResult',
   'semanticBundle','brandHandoffBundle','mmvHandoffBundle','mmvHandoffRunId','canonicalProposal','classifiedSources',
   'automaticCanonicalReceipt','mmvCanonicalReceipt','mmvFlight','s28Planner']),
  (j.input->'s28Planner')-array['replanCheckpoint','replanCheckedAt','replanInputRevision','replanHistory',
   'reviewReplanError','replanRetryAt','preflightRecovery','recoveryHistory'])
$function$

;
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
 when j.input->>'provider' in ('entity-source-research','flight-paid','commercial-source','runtime-spec-source','semantic-evidence',
  'canonical-cached-evidence','legacy-product-reconciliation','fipe-reference','reused-evidence','official-panel',
  'deterministic-expansion','operator-fipe')
  or (j.input->>'provider' is null and j.job_type in ('SOURCE_MONITOR','FIPE_DISCOVERY')) then 'NORMAL'
 else 'UNSUPPORTED_CAPABILITY' end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_runtime_planning_policy(p qa_execution_policy_revisions)
 RETURNS qa_execution_policy_revisions
 LANGUAGE plpgsql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin p.profiles:=p.profiles-array['priceBatch','fipePilot'];return public.qa_watcher_execution_policy(p);end $function$

;
CREATE OR REPLACE FUNCTION public.qa_runtime_prev_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when j.input->>'provider'='commercial-source' then public.qa_commercial_source_allowed(p,j)
 else public.qa_commercial_previous_qa_s28_job_start_allowed(p,j) end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28g_previous_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select case when j.input->>'provider'='flight-paid'
    then public.qa_s28_flight_match(p,j,false) when j.input->>'provider'='vw-catalog-evidence'
     then public.qa_s28f_allowed(p,j) else (select coalesce((not exists(select from public.agent_jobs running where running.status='RUNNING' and running.id<>j.id)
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
    else true end),false)) end
$function$

;
CREATE OR REPLACE FUNCTION public.qa_commercial_previous_qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when j.input->>'provider'='operator-fipe' then public.qa_operator_fipe_allowed(p,j) when j.input->>'provider' in ('official-panel','fipe-reference','legacy-product-reconciliation') then coalesce(
   current_user=pg_get_userbyid((select proowner from pg_proc where oid='public.claim_next_agent_job()'::regprocedure))
   and j.market='BR' and ((j.input->>'provider'='official-panel' and j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'))
    or (j.input->>'provider'='legacy-product-reconciliation' and j.job_type in('MMV_DISCOVERY','PRODUCT_YEAR')
      and exists(select from public.products lp where lp.id::text=j.input->>'productId' and lp.is_active
       and lp.mmv_id is null and lp.brand=j.brand)
      and exists(select from public.qa_budget_policy where singleton and enabled)
      and exists(select from public.qa_s28e_windows w where w.agent='MMV_DISCOVERY'
       and w.brand=public.qa_s28f_key(j.brand) and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour'))
    or (j.input->>'provider'='fipe-reference' and j.job_type='PRODUCT_YEAR'
      and exists(select from public.qa_s28k_fipe_years() q where q.mid::text=j.input->>'mmvId' and q.brand=j.brand
       and q.candidate::text=j.input->>'candidateId' and q.yr::text=j.input->>'modelYear'
       and q.history_id::text=j.input->>'historyId')))
   and j.created_by=p.actor_id and j.input#>>'{s28Planner,policyRevision}'=p.version::text
   and j.input#>>'{s28Planner,maximumProviderCalls}'='0' and j.input#>>'{s28Planner,maximumUsd}'='0'
   and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and public.qa_s28e_open(p,j) and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
   and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
   and not exists(select from public.agent_jobs where status='RUNNING')
   and not exists(select from public.watcher_schedule_jobs where status='RUNNING'),false)
 when j.input->>'provider'='semantic-evidence' then public.qa_s28g_job_allowed(p,j)
 else public.qa_s28g_previous_job_start_allowed(p,j) end
$function$

;
set check_function_bodies=true;

