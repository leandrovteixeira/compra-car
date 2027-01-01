-- QA continuous metadata reconciliation in the existing Worker. Never dispatches work.
set local lock_timeout='2s';set local statement_timeout='8s';
create table bootsy_planner_v2.shadow_cycle (
 singleton boolean primary key default true check(singleton),
 id uuid not null unique,token uuid not null,worker_boot timestamptz not null,worker_commit text not null,
 lease_until timestamptz not null,snapshot jsonb not null,
 phase text not null check(phase in ('NEW','STAGING','APPLYING','CONSUMING','COMPLETE','FAILED')),
 next_at timestamptz not null default clock_timestamp(),started_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),error_code text
);
create table bootsy_planner_v2.shadow_cycle_receipts (
 id uuid primary key,started_at timestamptz not null,completed_at timestamptz not null,
 worker_boot timestamptz not null,worker_commit text not null,summary jsonb not null
);
alter table bootsy_planner_v2.shadow_cycle enable row level security;
alter table bootsy_planner_v2.shadow_cycle_receipts enable row level security;
revoke all on bootsy_planner_v2.shadow_cycle,bootsy_planner_v2.shadow_cycle_receipts from public,anon,authenticated,service_role;

create function public.qa_planner_v2_shadow_acquire(p_boot timestamptz,p_commit text) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare c bootsy_planner_v2.shadow_cycle;f bootsy_planner_v2.ledger_frames;s jsonb;i uuid:=gen_random_uuid();t uuid:=gen_random_uuid();n bigint;
begin
 if public.qa_planner_assert_v1()<>1 then raise exception 'SHADOW_V1_EPOCH_REQUIRED';end if;
 perform bootsy_planner_v2.m3_check_enabled();
 if not exists(select from public.qa_runtime_worker_capabilities where boot_at=p_boot and commit_sha=p_commit
  and disabled_at is null and last_seen_at>clock_timestamp()-interval '3 minutes') then raise exception 'SHADOW_REGISTERED_WORKER_REQUIRED';end if;
 if not pg_try_advisory_xact_lock(hashtextextended('PLANNER_V2_CONTINUOUS_SHADOW',0)) then return jsonb_build_object('phase','BUSY');end if;
 select * into c from bootsy_planner_v2.shadow_cycle where singleton for update;
 if found and c.phase not in ('COMPLETE','FAILED') then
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
  insert into bootsy_planner_v2.shadow_cycle(singleton,id,token,worker_boot,worker_commit,lease_until,snapshot,phase)
   values(true,i,t,p_boot,p_commit,clock_timestamp()+interval '90 seconds',s,'NEW')
  on conflict(singleton) do update set id=excluded.id,token=excluded.token,worker_boot=excluded.worker_boot,
   worker_commit=excluded.worker_commit,lease_until=excluded.lease_until,snapshot=excluded.snapshot,
   phase='NEW',started_at=clock_timestamp(),updated_at=clock_timestamp(),next_at=clock_timestamp(),error_code=null returning * into c;
 end if;
 select * into f from bootsy_planner_v2.ledger_frames where id=c.id;
 select count(*) into n from bootsy_planner_v2.ledger_stage where frame_id=c.id;
 return jsonb_build_object('id',c.id,'token',c.token,'phase',c.phase,'snapshot',c.snapshot,
  'frameStatus',f.status,'cursor',f.cursor,'staged',n,'expected',f.expected_count,'executionAuthorized',false);
end $f$;

create function public.qa_planner_v2_shadow_step(p_id uuid,p_token uuid,p_operation text,p_payload jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare c bootsy_planner_v2.shadow_cycle;r jsonb;f bootsy_planner_v2.ledger_frames;n bigint;
begin
 if public.qa_planner_assert_v1()<>1 then raise exception 'SHADOW_V1_EPOCH_REQUIRED';end if;
 perform bootsy_planner_v2.m3_check_enabled();
 select * into strict c from bootsy_planner_v2.shadow_cycle where singleton and id=p_id for update;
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
    'executionAuthorized',false,'authority','V1','epoch',1,'snapshotAt',c.snapshot#>>'{m3,capturedAt}')) on conflict do nothing;
  end if;
 else raise exception 'SHADOW_PHASE_OPERATION_INVALID';end if;
 update bootsy_planner_v2.shadow_cycle set phase=c.phase,lease_until=clock_timestamp()+interval '90 seconds',
  updated_at=clock_timestamp(),next_at=case when c.phase='COMPLETE' then clock_timestamp()+interval '5 minutes' else next_at end where singleton;
 select count(*) into n from bootsy_planner_v2.ledger_stage where frame_id=c.id;
 return jsonb_build_object('id',c.id,'phase',c.phase,'staged',n,'receipt',r,'executionAuthorized',false);
end $f$;

create function public.qa_planner_v2_shadow_failure(p_id uuid,p_token uuid,p_code text default 'SHADOW_STEP_FAILED') returns void
language plpgsql security definer set search_path='' as $f$
begin
 perform public.qa_planner_assert_v1();
 if p_code !~ '^(SHADOW|M3|M41)_[A-Z0-9_]{3,100}$' then raise exception 'SHADOW_FAILURE_CODE_INVALID';end if;
 -- Retain failed frame/stage and existing decisions; a later cycle captures fresh facts.
 insert into bootsy_planner_v2.shadow_cycle_receipts(id,started_at,completed_at,worker_boot,worker_commit,summary)
 select id,started_at,clock_timestamp(),worker_boot,worker_commit,jsonb_build_object('phase','FAILED','reason',p_code,'executionAuthorized',false)
 from bootsy_planner_v2.shadow_cycle where singleton and id=p_id and token=p_token and lease_until>clock_timestamp() on conflict do nothing;
 update bootsy_planner_v2.shadow_cycle set phase='FAILED',error_code=p_code,
 next_at=clock_timestamp()+interval '1 minute',updated_at=clock_timestamp()
 where singleton and id=p_id and token=p_token and lease_until>clock_timestamp();
end $f$;
revoke all on function public.qa_planner_v2_shadow_acquire(timestamptz,text),public.qa_planner_v2_shadow_step(uuid,uuid,text,jsonb),public.qa_planner_v2_shadow_failure(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.qa_planner_v2_shadow_acquire(timestamptz,text),public.qa_planner_v2_shadow_step(uuid,uuid,text,jsonb),public.qa_planner_v2_shadow_failure(uuid,uuid,text) to service_role;
