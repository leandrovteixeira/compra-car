-- Disposable fixture only. No external transport.
alter table public.agent_runs add column schema_version text,add column started_at timestamptz,
  add column completed_at timestamptz,add column input jsonb;
alter table public.agent_findings add column title text,add column summary text,add column confidence numeric,
  add column proposal jsonb,add column payload jsonb;
alter table public.agent_fipe_mapping_candidates
  add column id uuid default gen_random_uuid(),add column fipe_code text,add column fipe_model_label text,
  add column match_confidence numeric,add column source_url text,add column provider text,
  add column created_at timestamptz default now();
alter table public.agent_fipe_model_year_candidates
  add column id uuid default gen_random_uuid(),add column fipe_code text,add column created_at timestamptz default now();
create table public.agent_evidence(id uuid,finding_id uuid,source_type text,source_url text,source_domain text,
  title text,excerpt text,evidence_fingerprint text,metadata jsonb,captured_at timestamptz);
insert into catalog_mmvs(id,brand,market,model,official_version_label) values
 ('00000000-0000-0000-0000-000000000101','Ford','BR','Ranger','XL AT'),
 ('00000000-0000-0000-0000-000000000102','Jeep','BR','Compass','Longitude'),
 ('00000000-0000-0000-0000-000000000103','Ford','BR','Ranger','XL MT'),
 ('00000000-0000-0000-0000-000000000104','Kia','BR','Sportage','EX');
create function public.fixture_fipe_batch_entries(p_max int) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('mmvId',m.id,'evidenceVersion',qa_s28b_fipe_proposal(m.id)->>'evidenceVersion')
    order by m.id)
  from (select id from catalog_mmvs order by id limit p_max) m
$$;
create function public.fixture_fipe_batch_setup() returns bigint language plpgsql as $$
declare admin uuid:='10000000-0000-4000-8000-000000000001'; v bigint;
begin
  v:=qa_s28_edit_flight_policy(1,admin,'Fixture soft launch envelope',
    '{"monthUsd":10,"dayUsd":1,"agentDayUsd":0.5,"globalSlots":1}');
  return qa_s28b_record_planner_policy(v,
    '{"maxBatchSize":1,"agePromotionMs":86400000,"enabledStages":["FIPE_DISCOVERY"],
      "priorityByStage":{"WATCHER":"P3","BRAND_CONNECTOR":"P2","MMV_DISCOVERY":"P2","FIPE_DISCOVERY":"P1","PRODUCT_YEAR":"P1","PRICE_INTELLIGENCE":"P1","SPEC_INTELLIGENCE":"P3"},
      "limitsByStage":{"FIPE_DISCOVERY":{"maxAttempts":1,"retryDelayMs":60000,"maximumExposureUsd":0,"maxInputTokens":0,"maxOutputTokens":0}}}',
    admin,'Fixture FIPE planner profile');
end $$;

begin;
do $test$
declare
  actor uuid:='10000000-0000-4000-8000-000000000001';
  approval uuid:='00000000-0000-0000-0000-000000000121';
  first_mmv uuid:='00000000-0000-0000-0000-000000000101';
  second_mmv uuid:='00000000-0000-0000-0000-000000000102';
  third_mmv uuid:='00000000-0000-0000-0000-000000000103';
  v bigint; job public.agent_jobs; receipt uuid; closure public.qa_execution_policy_revisions;
  entries jsonb:=fixture_fipe_batch_entries(3);
begin
  v:=fixture_fipe_batch_setup();
  if exists(select from claim_next_agent_job()) then raise exception 'SHADOW materialized a job'; end if;
  begin
    perform qa_s28_authorize_fipe_batch(v,actor,approval,(select jsonb_agg(entries->0) from generate_series(1,12)),
      'Reject oversize fixture');
    raise exception 'oversize batch accepted';
  exception when raise_exception then
    if sqlerrm<>'FIPE_BATCH_INVALID' then raise; end if;
  end;
  begin
    perform qa_s28_authorize_fipe_batch(v,actor,approval,fixture_fipe_batch_entries(4),'Reject unrelated brand fixture');
    raise exception 'unrelated brand accepted';
  exception when raise_exception then
    if sqlerrm<>'FIPE_BATCH_STALE_SCOPE' then raise; end if;
  end;
  v:=qa_s28_authorize_fipe_batch(v,actor,approval,entries,'Authorize three deterministic fixture targets');
  begin
    insert into agent_jobs(job_type,status,market,brand) values('PRICE_INTELLIGENCE','QUEUED','BR','Ford');
    raise exception 'paid work admitted in deterministic batch';
  exception when raise_exception then
    if sqlerrm<>'AGENT_ADMISSION_DISABLED' then raise; end if;
  end;
  select * into strict job from claim_next_agent_job();
  if job.input->>'mmvId' is distinct from first_mmv::text or job.input->>'allowMyFallback' is distinct from 'false'
    or not qa_s28b_can_start_fipe(job.id) or exists(select from claim_next_agent_job())
    or qa_s28_gate_openai_send('FIPE_DISCOVERY',job.id,'batch-fixture',null)<>'OFF'
  then raise exception 'first claim, isolation or gate failed'; end if;
  v:=qa_s28_edit_flight_policy(v,actor,'Pause while deterministic work is running','{"mode":"DISABLED","paused":true}');
  if exists(select from claim_next_agent_job()) then raise exception 'pause allowed new claim'; end if;
  insert into agent_fipe_mapping_candidates(mmv_id,decision,fipe_code,fipe_model_label,
    match_confidence,source_url,provider) values
    (first_mmv,'PENDING','038001-0','Ford Ranger XL',.8,'https://fixture.invalid/fipe','fixture'),
    (third_mmv,'PENDING','038002-0','Another Ford Ranger',.8,'https://fixture.invalid/fipe','fixture');
  receipt:=qa_stage_fipe_review_findings('Ford');
  if receipt is null or (select count(*) from agent_findings where run_id=receipt)<>1 or
    not exists(select from agent_findings where run_id=receipt and subject->>'mmvId'=first_mmv::text and requires_review)
  then raise exception 'staging crossed the running MMV'; end if;
  update agent_jobs set status='COMPLETED',completed_at=now(),run_id=receipt where id=job.id;
  v:=qa_s28_edit_agent_control(v,actor,'Disable FIPE with batch outstanding','FIPE_DISCOVERY',false);
  v:=qa_s28_edit_flight_policy(v,actor,'Unpause with FIPE still disabled','{"mode":"DISABLED","paused":false}');
  if exists(select from claim_next_agent_job()) then raise exception 'FIPE switch allowed claim while off'; end if;
  v:=qa_s28_edit_agent_control(v,actor,'Restore FIPE and resume the same authorization','FIPE_DISCOVERY',true);
  insert into agent_findings(id,fingerprint,subject,subject_key,requires_review)
    values(gen_random_uuid(),'new mandatory finding',jsonb_build_object('mmvId',third_mmv),third_mmv::text,true);
  select * into strict job from claim_next_agent_job();
  if job.input->>'mmvId' is distinct from second_mmv::text or not qa_s28b_can_start_fipe(job.id)
    or exists(select from claim_next_agent_job()) then raise exception 'batch did not resume sequentially'; end if;
  update agent_jobs set status='FAILED',completed_at=now(),error='{"code":"FIPE_FIXTURE_FAILURE"}' where id=job.id;
  if exists(select from claim_next_agent_job()) or exists(select from claim_next_agent_job())
  then raise exception 'completed or failed job was duplicated'; end if;
  select * into strict closure from qa_execution_policy_revisions order by version desc limit 1;
  if closure.profiles#>>'{fipePilot,status}' is distinct from 'CLOSED' or not closure.paused
    or closure.mode<>'DISABLED' or (select count(*) from agent_jobs)<>2
    or closure.profiles#>>'{fipePilot,outcomes,0,outcome}' is distinct from 'COMPLETED'
    or closure.profiles#>>'{fipePilot,outcomes,1,outcome}' is distinct from 'FAILED'
    or closure.profiles#>>'{fipePilot,outcomes,2,outcome}' is distinct from 'REVIEW_BLOCKED'
    or exists(select from agent_spend_reservations)
    or exists(select from qa_openai_send_decisions where result='ALLOWED')
  then raise exception 'batch closure, audit or safety mismatch: %',closure.profiles->'fipePilot'; end if;
end $test$;
rollback;
select 'Batch limits, scoped findings, pause, switch, replan, failure, closure and zero spend passed';

-- Local setup for the separate two-connection claim check.
select qa_s28_authorize_fipe_batch(fixture_fipe_batch_setup(),
  '10000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000000122',
  fixture_fipe_batch_entries(2),'Two-session deterministic batch fixture');
