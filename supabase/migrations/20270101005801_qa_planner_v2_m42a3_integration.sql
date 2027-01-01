-- QA preparation only. Operational guard, authority, policy and financial history are unchanged.
set local lock_timeout='2s'; set local statement_timeout='8s';
create function bootsy_planner_v2.assert_metadata() returns bigint
language plpgsql security definer set search_path='' as $f$
declare c bootsy_authority.control;h jsonb; a text;e text;
begin
 if current_setting('transaction_read_only')='on' then
  select * into strict c from bootsy_authority.control where singleton;
 else
  select * into strict c from bootsy_authority.control where singleton for share;
 end if;
 h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 if not(h ?| array['x-bootsy-protocol','x-bootsy-authority','x-bootsy-epoch']) then
  h:='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}';
 end if;
 a:=h->>'x-bootsy-authority';e:=h->>'x-bootsy-epoch';
 if h->>'x-bootsy-protocol' is distinct from c.protocol or coalesce(a,'') not in('V1','V2')
  or e is null or e !~ '^[1-9][0-9]{0,15}$' then raise exception 'SHADOW_AUTHORITY_TOKEN_INVALID';end if;
 if c.authority is distinct from a or c.epoch::numeric is distinct from e::numeric
  then raise exception 'SHADOW_AUTHORITY_STALE';end if;
 return c.epoch;
end $f$;
revoke all on function bootsy_planner_v2.assert_metadata() from public,anon,authenticated,service_role;
create or replace function bootsy_planner_v2.m3_check_enabled() returns void language plpgsql set search_path='' as $f$
begin
 perform bootsy_planner_v2.assert_metadata();
 if not exists(select from bootsy_planner_v2.ledger_control where not paused and mode='SHADOW' and authority='V1' and not execution_authorized)
 then raise exception 'M3_SHADOW_PAUSED';end if;
end $f$;

do $f$ declare n text; begin
 select conname into strict n from pg_constraint where conrelid='bootsy_planner_v2.ledger_frames'::regclass
 and contype='c' and pg_get_constraintdef(oid) like '%metadata%';
 execute format('alter table bootsy_planner_v2.ledger_frames drop constraint %I',n);
end $f$;
alter table bootsy_planner_v2.ledger_frames add constraint planner_frame_versioned_authority check(
 metadata->>'version'='PLANNER_V2_M3_FRAME_V1' and metadata->>'mode'='SHADOW'
 and metadata->>'authority' in('V1','V2') and metadata->>'executionAuthorized'='false'
 and (metadata->>'authority'='V1' or (metadata->>'epoch')::bigint>0));
create or replace function public.qa_planner_v2_m3_begin(p_id uuid,p_metadata jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r bootsy_planner_v2.ledger_frames;v jsonb;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 if p_metadata->>'version' is distinct from 'PLANNER_V2_M3_FRAME_V1'
 or p_metadata->>'authority' is distinct from (select authority from bootsy_authority.control where singleton)
 or coalesce((p_metadata->>'epoch')::bigint,1) is distinct from bootsy_planner_v2.assert_metadata() or p_metadata->>'mode' is distinct from 'SHADOW'
 or p_metadata->>'executionAuthorized' is distinct from 'false'
 or (p_metadata->>'capturedAt')::timestamptz>clock_timestamp()
 or jsonb_typeof(p_metadata->'frontier') is distinct from 'array'
 or p_metadata->>'policyHash' is distinct from (select md5(row_to_json(p)::text) from public.qa_execution_policy_revisions p order by version desc limit 1)
 then raise exception 'M3_FRAME_INVALID';end if;
 for v in select value from jsonb_array_elements(p_metadata->'frontier') loop
  if not exists(select from bootsy_planner_v2.entity_clock c where c.entity_key=v->>'key' and c.revision >= (v->>'revision')::bigint)
  or ((v->>'revision')::bigint>0 and not exists(select from bootsy_planner_v2.outbox o where o.entity_key=v->>'key' and o.entity_revision=(v->>'revision')::bigint and o.new_fact_version=v->>'factsVersion'))
  then raise exception 'M3_FRONTIER_INVALID';end if;
 end loop;
 insert into bootsy_planner_v2.ledger_frames(id,metadata,captured_at,expected_count,digest)
 values(p_id,p_metadata,(p_metadata->>'capturedAt')::timestamptz,(p_metadata->>'count')::integer,p_metadata->>'digest') on conflict do nothing;
 select * into strict r from bootsy_planner_v2.ledger_frames where id=p_id;
 if r.metadata is distinct from p_metadata then raise exception 'M3_FRAME_IDEMPOTENCY_CONFLICT';end if;
 return jsonb_build_object('id',r.id,'status',r.status,'cursor',r.cursor,'processed',r.processed);
end $f$;

alter table bootsy_planner_v2.shadow_cycle add column authority text not null default 'V1', add column epoch bigint not null default 1;
alter table bootsy_planner_v2.shadow_cycle add constraint shadow_epoch_positive check(epoch>0 and authority in('V1','V2'));
create or replace function public.qa_planner_v2_shadow_acquire(p_boot timestamptz,p_commit text) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare c bootsy_planner_v2.shadow_cycle;f bootsy_planner_v2.ledger_frames;s jsonb;i uuid:=gen_random_uuid();t uuid:=gen_random_uuid();n bigint;
begin
 perform bootsy_planner_v2.assert_metadata();
 perform bootsy_planner_v2.m3_check_enabled();
 if not exists(select from public.qa_runtime_worker_capabilities where boot_at=p_boot and commit_sha=p_commit
  and disabled_at is null and last_seen_at>clock_timestamp()-interval '3 minutes') then raise exception 'SHADOW_REGISTERED_WORKER_REQUIRED';end if;
 if not pg_try_advisory_xact_lock(hashtextextended('PLANNER_V2_CONTINUOUS_SHADOW',0)) then return jsonb_build_object('phase','BUSY');end if;
 select * into c from bootsy_planner_v2.shadow_cycle where singleton for update;
 if found and (c.epoch<>(select epoch from bootsy_authority.control where singleton)
   or c.authority<>(select authority from bootsy_authority.control where singleton)) then
   insert into bootsy_planner_v2.shadow_cycle_receipts(id,started_at,completed_at,worker_boot,worker_commit,summary)
    values(c.id,c.started_at,clock_timestamp(),c.worker_boot,c.worker_commit,jsonb_build_object(
     'phase','FAILED','reason','SHADOW_AUTHORITY_STALE','authority',c.authority,'epoch',c.epoch,'executionAuthorized',false))
    on conflict do nothing;
   update bootsy_planner_v2.shadow_cycle set phase='FAILED',next_at=clock_timestamp(),error_code='SHADOW_AUTHORITY_STALE' where singleton;
   c.phase:='FAILED';c.next_at:=clock_timestamp();
  end if;
  if c.id is not null and c.phase not in ('COMPLETE','FAILED') then
  if c.lease_until>clock_timestamp() and (c.worker_boot<>p_boot or c.worker_commit<>p_commit) then return jsonb_build_object('phase','BUSY');end if;
  update bootsy_planner_v2.shadow_cycle set token=t,worker_boot=p_boot,worker_commit=p_commit,
   lease_until=clock_timestamp()+interval '90 seconds',updated_at=clock_timestamp() where singleton returning * into c;
 else
  if c.phase='FAILED' and c.next_at>clock_timestamp() then return jsonb_build_object('phase','RETRY_WAIT','nextAt',c.next_at);end if;
  if c.phase='COMPLETE' and c.next_at>clock_timestamp()
   and not exists(select from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=o.event_id))
   and not exists(select from bootsy_planner_v2.obligations where decision->>'state' in ('RETRY_WAIT','WAITING_SCHEDULE','WAITING_BUDGET')
    and (decision->>'nextAssessmentAt')::timestamptz>c.started_at and (decision->>'nextAssessmentAt')::timestamptz<=clock_timestamp())
  then return jsonb_build_object('phase','IDLE','nextAt',c.next_at);end if;
  s:=public.qa_planner_v2_m3_snapshot();
  insert into bootsy_planner_v2.shadow_cycle(singleton,id,token,worker_boot,worker_commit,lease_until,snapshot,phase,authority,epoch)
   values(true,i,t,p_boot,p_commit,clock_timestamp()+interval '90 seconds',s,'NEW',(select authority from bootsy_authority.control where singleton),bootsy_planner_v2.assert_metadata())
  on conflict(singleton) do update set id=excluded.id,token=excluded.token,worker_boot=excluded.worker_boot,
   worker_commit=excluded.worker_commit,lease_until=excluded.lease_until,snapshot=excluded.snapshot,
   authority=excluded.authority,epoch=excluded.epoch,phase='NEW',started_at=clock_timestamp(),updated_at=clock_timestamp(),next_at=clock_timestamp(),error_code=null returning * into c;
 end if;
 select * into f from bootsy_planner_v2.ledger_frames where id=c.id;
 select count(*) into n from bootsy_planner_v2.ledger_stage where frame_id=c.id;
 return jsonb_build_object('id',c.id,'token',c.token,'phase',c.phase,'snapshot',c.snapshot,
  'frameStatus',f.status,'cursor',f.cursor,'staged',n,'expected',f.expected_count,'executionAuthorized',false);
end $f$;

create or replace function public.qa_planner_v2_shadow_step(p_id uuid,p_token uuid,p_operation text,p_payload jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare c bootsy_planner_v2.shadow_cycle;r jsonb;f bootsy_planner_v2.ledger_frames;n bigint;
begin
 perform bootsy_planner_v2.assert_metadata();
 perform bootsy_planner_v2.m3_check_enabled();
 select * into strict c from bootsy_planner_v2.shadow_cycle where singleton and id=p_id for update;
 if c.epoch<>bootsy_planner_v2.assert_metadata() or c.authority<>(select authority from bootsy_authority.control where singleton)
   then raise exception 'SHADOW_AUTHORITY_STALE';end if;
  if c.token is distinct from p_token or c.lease_until<=clock_timestamp() then raise exception 'SHADOW_EXACT_LEASE_REQUIRED';end if;
 if p_operation='BEGIN' and c.phase='NEW' then
  if p_payload->>'capturedAt' is distinct from c.snapshot#>>'{m3,capturedAt}' then raise exception 'SHADOW_SNAPSHOT_MISMATCH';end if;
  r:=public.qa_planner_v2_m3_begin(c.id,p_payload);c.phase:='STAGING';
 elsif p_operation='STAGE' and c.phase='STAGING' then
  r:=public.qa_planner_v2_m3_stage(c.id,p_payload->'items');
 elsif p_operation='SEAL' and c.phase='STAGING' then
  r:=public.qa_planner_v2_m3_seal(c.id);c.phase:='APPLYING';
 elsif p_operation='APPLY' and c.phase='APPLYING' then
  select * into strict f from bootsy_planner_v2.ledger_frames where id=c.id;
  r:=public.qa_planner_v2_m3_step(c.id,f.cursor,100);
  if r->>'status'='COMPLETE' then c.phase:='CONSUMING';end if;
 elsif p_operation='CONSUME' and c.phase='CONSUMING' then
  r:=public.qa_planner_v2_m3_consume(c.id,100);
  if r->>'frontierPending'='0' then
   c.phase:='COMPLETE';
   insert into bootsy_planner_v2.shadow_cycle_receipts(id,started_at,completed_at,worker_boot,worker_commit,summary)
   values(c.id,c.started_at,clock_timestamp(),c.worker_boot,c.worker_commit,r||jsonb_build_object(
    'executionAuthorized',false,'authority',c.authority,'epoch',c.epoch,'snapshotAt',c.snapshot#>>'{m3,capturedAt}')) on conflict do nothing;
  end if;
 else raise exception 'SHADOW_PHASE_OPERATION_INVALID';end if;
 update bootsy_planner_v2.shadow_cycle set phase=c.phase,lease_until=clock_timestamp()+interval '90 seconds',
  updated_at=clock_timestamp(),next_at=case when c.phase='COMPLETE' then clock_timestamp()+interval '5 minutes' else next_at end where singleton;
 select count(*) into n from bootsy_planner_v2.ledger_stage where frame_id=c.id;
 return jsonb_build_object('id',c.id,'phase',c.phase,'staged',n,'receipt',r,'executionAuthorized',false);
end $f$;

create or replace function public.qa_planner_v2_shadow_failure(p_id uuid,p_token uuid,p_code text default 'SHADOW_STEP_FAILED') returns void
language plpgsql security definer set search_path='' as $f$
begin
 perform bootsy_planner_v2.assert_metadata();
 if p_code !~ '^(SHADOW|M3|M41)_[A-Z0-9_]{3,100}$' then raise exception 'SHADOW_FAILURE_CODE_INVALID';end if;
 -- Retain failed frame/stage and existing decisions; a later cycle captures fresh facts.
 insert into bootsy_planner_v2.shadow_cycle_receipts(id,started_at,completed_at,worker_boot,worker_commit,summary)
 select id,started_at,clock_timestamp(),worker_boot,worker_commit,jsonb_build_object('phase','FAILED','reason',p_code,'executionAuthorized',false)
 from bootsy_planner_v2.shadow_cycle where singleton and id=p_id and token=p_token and lease_until>clock_timestamp() on conflict do nothing;
 update bootsy_planner_v2.shadow_cycle set phase='FAILED',error_code=p_code,
 next_at=clock_timestamp()+interval '1 minute',updated_at=clock_timestamp()
 where singleton and id=p_id and token=p_token and lease_until>clock_timestamp();
end $f$;

alter function public.qa_planner_v2_m3_snapshot() rename to m42a3_previous_snapshot;
revoke all on function public.m42a3_previous_snapshot() from public,anon,authenticated,service_role;
create function public.qa_planner_v2_m3_snapshot() returns jsonb language sql stable security definer set search_path='' as $f$
 with bound as (select b.*,j.status,j.input,l.expires_at,l.state lease_state,l.retry_at,l.receipt
 from (select * from bootsy_planner_v2.job_bindings order by created_at desc,job_id limit 2001) b
 join public.agent_jobs j on j.id=b.job_id left join bootsy_planner_v2.job_leases l on l.job_id=b.job_id)
 select jsonb_set(jsonb_set(s,'{m41,version}',to_jsonb(case when c.authority='V1' and c.epoch=1
 then 'PLANNER_V2_M41_READ_V1' else 'PLANNER_V2_M43_READ_V1' end::text)), '{m3,authority}',to_jsonb(c.authority))
 ||jsonb_build_object('m43',jsonb_build_object('version','PLANNER_V2_EXECUTION_READ_V1',
 'complete',(select count(*)<=2000 from bound),'attempts',coalesce((select jsonb_agg(jsonb_build_object(
 'id',b.job_id,'goalKey',o.goal_key,'epoch',b.epoch,'factsRevision',b.facts_revision,'evidenceRevision',b.evidence_revision,'status',b.status,
 'leaseUntil',case when b.lease_state='RUNNING' then b.expires_at end,'retryAt',b.retry_at,
 'outcome',coalesce(b.receipt->>'outcome',b.input#>>'{entityResearchReceipt,outcome}',b.input#>>'{runtimeFailure,class}'),
 'paidSendRecorded',exists(select from public.qa_openai_send_decisions d where d.job_id=b.job_id and d.result='ALLOWED'),
 'admissionCancelled',b.status='FAILED' and b.input is not null and exists(select from public.agent_jobs j
  where j.id=b.job_id and j.claimed_at is null and j.error->>'code'='V2_ADMISSION_SUPERSEDED'
  and exists(select from bootsy_planner_v2.dispatch_receipts d where d.job_id=j.id and d.event='ADMISSION_CANCELLED_BEFORE_EXECUTION' and d.receipt=j.error)
  and not exists(select from bootsy_planner_v2.job_leases l where l.job_id=j.id)
  and not exists(select from public.agent_spend_reservations r where r.job_id=j.id)
  and not exists(select from public.qa_execution_authorizations a where a.job_id=j.id)
  and not exists(select from public.qa_openai_send_decisions d where d.job_id=j.id)),
 'unknownReservation',exists(select from public.agent_spend_reservations r where r.job_id=b.job_id and r.status in ('PENDING','UNKNOWN')))
 order by b.job_id) from bound b join bootsy_planner_v2.obligations o on o.id=b.obligation_id),'[]')))
 from public.m42a3_previous_snapshot() s cross join bootsy_authority.control c where c.singleton
$f$;
revoke all on function public.qa_planner_v2_m3_snapshot() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_snapshot() to service_role;
create function public.qa_planner_v2_next_ready() returns jsonb language plpgsql security definer set search_path='' as $f$
declare e bigint;r jsonb;
begin
 e:=bootsy_planner_v2.assert_operational();
 if exists(select from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=o.event_id))
 then return jsonb_build_object('targets','[]'::jsonb,'reason','RECONCILIATION_REQUIRED');end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'revision',revision)),'[]') into r from (
  select o.id,o.revision from bootsy_planner_v2.obligations o join bootsy_planner_v2.ledger_frames f on f.id=o.frame_id
  join bootsy_planner_v2.shadow_cycle c on c.id=f.id and c.phase='COMPLETE' and c.authority='V2' and c.epoch=e
  where f.status='COMPLETE' and o.decision->>'state'='READY' and o.decision->>'isObligation'='true'
   and not exists(select from bootsy_planner_v2.ledger_scope_exemptions x where x.frame_id=f.id and x.goal_key=o.goal_key)
   and not exists(select from bootsy_planner_v2.job_bindings b where b.work_key=o.decision->>'workKey'
     and not exists(select from bootsy_planner_v2.job_leases l where l.job_id=b.job_id and l.state='RETRY_WAIT' and l.retry_at<=clock_timestamp() and b.attempt<3))
  order by o.snapshot_at,o.goal_key collate "C" limit 1
 ) x;
 return jsonb_build_object('targets',r,'epoch',e);
end $f$;
revoke all on function public.qa_planner_v2_next_ready() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_next_ready() to service_role;
create function bootsy_planner_v2.assert_frame(p_id uuid) returns void
language plpgsql security definer set search_path='' as $f$
declare f bootsy_planner_v2.ledger_frames;e bigint;
begin
 e:=bootsy_planner_v2.assert_metadata();
 select * into strict f from bootsy_planner_v2.ledger_frames where id=p_id;
 if f.metadata->>'authority' is distinct from (select authority from bootsy_authority.control where singleton)
  or coalesce((f.metadata->>'epoch')::bigint,1)<>e then raise exception 'M3_FRAME_AUTHORITY_STALE';end if;
end $f$;
revoke all on function bootsy_planner_v2.assert_frame(uuid) from public,anon,authenticated,service_role;
do $f$ declare n text;d text;begin
 foreach n in array array['qa_planner_v2_m3_stage(uuid,jsonb)','qa_planner_v2_m3_seal(uuid)',
 'qa_planner_v2_m3_step(uuid,text,integer)','qa_planner_v2_m3_consume(uuid,integer)'] loop
  d:=pg_get_functiondef(('public.'||n)::regprocedure);
  if strpos(d,'perform bootsy_planner_v2.m3_check_enabled();')=0 then raise exception 'M43_FRAME_ROOT_DRIFT';end if;
  d:=replace(d,'perform bootsy_planner_v2.m3_check_enabled();',
   'perform bootsy_planner_v2.m3_check_enabled(); perform bootsy_planner_v2.assert_frame(p_id);');
  execute d;
 end loop;
end $f$;
create or replace function public.qa_planner_api_pre_request() returns void
language plpgsql security definer set search_path='' as $f$
declare h jsonb:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 path text:=current_setting('request.path',true);method text:=current_setting('request.method',true);
 role_name text:=current_setting('role',true);e bigint;
begin
 if method in ('GET','HEAD','OPTIONS') then return;end if;
 if role_name='service_role' and path in (
  '/rpc/qa_s28_flight_checkpoint','/rpc/qa_s28_flight_finish',
  '/rpc/qa_agent_spend_close_job','/rpc/qa_agent_spend_settle_with_evidence') then return;end if;
 -- Exact metadata-only roots. This branch cannot claim/admit/reserve/send or alter domain facts.
 if role_name='service_role' and path in (
  '/rpc/qa_planner_v2_shadow_acquire','/rpc/qa_planner_v2_shadow_step',
  '/rpc/qa_planner_v2_shadow_failure','/rpc/qa_planner_v2_m3_snapshot') then
  perform bootsy_planner_v2.assert_metadata(); return;
 end if;
 if h->>'x-bootsy-authority'='V2' then e:=bootsy_planner_v2.assert_operational();
 else e:=public.qa_planner_assert_v1();end if;
 if h ?| array['x-bootsy-job','x-bootsy-lease','x-bootsy-worker-boot','x-bootsy-worker-commit'] then
  if role_name<>'service_role' or coalesce(h->>'x-bootsy-job','') !~ '^[a-f0-9-]{36}$'
   then raise exception 'V2_SERVICE_EXECUTION_CONTEXT_REQUIRED';end if;
  perform bootsy_planner_v2.assert_api_lease((h->>'x-bootsy-job')::uuid);
 end if;
end $f$;
-- No replacement of assert_operational, finance, claim, reservation or send guards.
notify pgrst,'reload schema';
