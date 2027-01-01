-- QA candidate. Metadata and compatibility only; never replaces assert_operational.
set local lock_timeout='2s';
set local statement_timeout='8s';

create table bootsy_planner_v2.admission_outcomes (
 id uuid primary key default gen_random_uuid(),
 obligation_id uuid not null references bootsy_planner_v2.obligations(id),
 epoch bigint not null check(epoch>0), work_key text not null,
 facts_revision text not null, evidence_revision text not null, policy_version bigint not null,
 reason text not null check(reason ~ '^[A-Z0-9_]{1,100}$'),
 state text not null check(state in('WAITING_BUDGET','RETRY_WAIT')),
 recovery text not null check(recovery in('BUDGET_AVAILABLE','RETRY_DEADLINE')),
 receipt jsonb not null, retry_at timestamptz not null,
 observed_at timestamptz not null default clock_timestamp(), resolved_at timestamptz,
 unique(obligation_id,epoch,work_key,facts_revision,evidence_revision,policy_version,reason)
);
create index planner_v2_admission_retry on bootsy_planner_v2.admission_outcomes(retry_at) where resolved_at is null;
alter table bootsy_planner_v2.admission_outcomes enable row level security;
revoke all on bootsy_planner_v2.admission_outcomes from public,anon,authenticated,service_role;

-- Progress through the physical queue rather than inspecting the same first four forever.
create table bootsy_planner_v2.admission_recovery_cursor(
 epoch bigint primary key, last_created_at timestamptz, last_job_id uuid,
 check((last_created_at is null)=(last_job_id is null)));
alter table bootsy_planner_v2.admission_recovery_cursor enable row level security;
revoke all on bootsy_planner_v2.admission_recovery_cursor from public,anon,authenticated,service_role;
do $guard$ begin
 if position('order by j.created_at,j.id limit p_limit' in pg_get_functiondef('bootsy_planner_v2.reconcile_admitted(integer)'::regprocedure))=0
 then raise exception 'M44_RECOVERY_CURSOR_DRIFT';end if;
end $guard$;
create or replace function bootsy_planner_v2.reconcile_admitted(p_limit integer default 4) returns integer
language plpgsql security definer set search_path='' as $f$
declare e bigint;r record;receipt jsonb;n integer:=0;scanned integer:=0;cursor_row bootsy_planner_v2.admission_recovery_cursor;
begin
 e:=bootsy_planner_v2.assert_operational();
 if p_limit is null or p_limit not between 1 and 4 then raise exception 'V2_RECOVERY_BOUND_REQUIRED';end if;
 insert into bootsy_planner_v2.admission_recovery_cursor(epoch) values(e) on conflict do nothing;
 select * into strict cursor_row from bootsy_planner_v2.admission_recovery_cursor where epoch=e for update;
 for r in select j.id,j.created_at,b.work_key,b.facts_revision,b.evidence_revision,b.capability,b.policy_version,
  o.decision from public.agent_jobs j join bootsy_planner_v2.job_bindings b on b.job_id=j.id
  join bootsy_planner_v2.obligations o on o.id=b.obligation_id
  where j.status='QUEUED' and b.epoch=e and (cursor_row.last_job_id is null or (j.created_at,j.id)>(cursor_row.last_created_at,cursor_row.last_job_id))
  order by j.created_at,j.id limit p_limit for update of j skip locked
 loop
  scanned:=scanned+1;
  update bootsy_planner_v2.admission_recovery_cursor set last_created_at=r.created_at,last_job_id=r.id where epoch=e;
  if (r.decision->>'factsRevision' is distinct from r.facts_revision
   or r.decision->>'evidenceRevision' is distinct from r.evidence_revision
   or r.decision->>'workKey' is distinct from r.work_key
   or r.decision->>'capability' is distinct from r.capability
   or r.decision->>'state' in('SATISFIED','WAITING_HUMAN')
   or r.policy_version<>(select max(version) from public.qa_execution_policy_revisions))
   and not exists(select from bootsy_planner_v2.job_leases l where l.job_id=r.id)
   and not exists(select from public.agent_spend_reservations s where s.job_id=r.id)
   and not exists(select from public.qa_execution_authorizations a where a.job_id=r.id)
   and not exists(select from public.qa_openai_send_decisions d where d.job_id=r.id)
  then
   receipt:=jsonb_build_object('code','V2_ADMISSION_SUPERSEDED','jobId',r.id,'workKey',r.work_key,
    'epoch',e,'transactionId',pg_current_xact_id()::text,'providerCalls',0,'satisfiesCoverage',false);
   insert into bootsy_planner_v2.dispatch_receipts(job_id,event,receipt) values(r.id,'ADMISSION_CANCELLED_BEFORE_EXECUTION',receipt);
   update public.agent_jobs set status='FAILED',error=receipt,completed_at=clock_timestamp(),updated_at=clock_timestamp() where id=r.id and status='QUEUED';
   n:=n+1;
  end if;
 end loop;
 if scanned=0 then update bootsy_planner_v2.admission_recovery_cursor set last_created_at=null,last_job_id=null where epoch=e;end if;
 return n;
end $f$;
revoke all on function bootsy_planner_v2.reconcile_admitted(integer) from public,anon,authenticated,service_role;

-- Exactly the same retry predicate in READY selection and materialization.
do $inspection$ declare d text;needle text;begin
 if to_regprocedure('bootsy_planner_v2.inspect_one_execution_evidence()') is null then raise exception 'M44_EVIDENCE_INSPECTOR_REQUIRED';end if;
 d:=pg_get_functiondef('public.qa_planner_v2_shadow_acquire(timestamptz,text)'::regprocedure);
 needle:='n bigint;';
 if position(needle in d)=0 or position('evidence_changed' in d)>0 then raise exception 'M44_EVIDENCE_ACQUIRE_DRIFT';end if;
 d:=replace(d,needle,'n bigint;evidence_changed boolean:=false;');
 needle:='  if c.phase=''COMPLETE'' and c.next_at>clock_timestamp()';
 if position(needle in d)=0 then raise exception 'M44_EVIDENCE_WAKE_DRIFT';end if;
 d:=replace(d,needle,'  evidence_changed:=bootsy_planner_v2.inspect_one_execution_evidence();'||E'\n'||
  '  if c.phase=''COMPLETE'' and not evidence_changed and c.next_at>clock_timestamp()');execute d;
 -- Active PENDING exposure is not UNKNOWN; the financial preflight still counts both unchanged.
 d:=pg_get_functiondef('public.qa_planner_v2_m3_snapshot()'::regprocedure);
 needle:='r.status in (''PENDING'',''UNKNOWN'')';
 if position(needle in d)=0 then needle:='r.status in (''PENDING'', ''UNKNOWN'')';end if;
 if position(needle in d)=0 then raise exception 'M44_PENDING_EXPOSURE_READ_DRIFT';end if;
 d:=replace(d,needle,'(r.status=''UNKNOWN'' or (r.status=''PENDING'' and not exists(
  select from bootsy_planner_v2.job_leases live join bootsy_authority.control control on control.singleton and control.authority=''V2'' and control.epoch=live.epoch
  join public.agent_jobs active on active.id=live.job_id where live.job_id=b.job_id and live.state=''RUNNING''
   and live.expires_at>statement_timestamp() and active.status=''RUNNING'' and active.claimed_at=live.claimed_at)))');execute d;
 d:=pg_get_functiondef('bootsy_authority.entity_research_scope(public.agent_jobs)'::regprocedure);
 needle:='from public.products where id=i::bigint and is_active;';
 if position(needle in d)=0 then raise exception 'M44_PRODUCT_ACTIVE_CONTRACT_REQUIRED';end if;
end $inspection$;

create function bootsy_planner_v2.can_build_obligation(o bootsy_planner_v2.obligations,p public.qa_execution_policy_revisions) returns boolean
language sql stable security definer set search_path='' as $f$
 select coalesce(o.decision->>'isObligation'='true' and o.decision->>'workRequired'='true'
  and o.decision->>'policyVersion'=p.version::text and o.entity_ref=o.decision->'entity'
  and nullif(o.decision->>'factsRevision','') is not null and nullif(o.decision->>'workKey','') is not null
  and (o.decision->>'state'='READY' or (o.decision->>'state'='DISPATCHED' and exists(
   select from bootsy_planner_v2.job_bindings b join public.agent_jobs j on j.id=b.job_id
   join bootsy_authority.control c on c.singleton and c.authority='V2' and c.epoch=b.epoch
   where b.obligation_id=o.id and j.status='QUEUED' and b.scope=o.entity_ref and b.policy_version=p.version
    and b.work_key=o.decision->>'workKey' and b.facts_revision=o.decision->>'factsRevision'
    and b.evidence_revision=o.decision->>'evidenceRevision' and b.capability=o.decision->>'capability'))),false)
$f$;
revoke all on function bootsy_planner_v2.can_build_obligation(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
do $builder$ declare d text;needle text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.build_execution_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)'::regprocedure);
 needle:='if o.decision->>''state'' is distinct from ''READY'' or o.decision->>''isObligation'' is distinct from ''true''
  or o.entity_ref is distinct from o.decision->''entity'' or o.decision->>''policyVersion'' is distinct from p.version::text
  or nullif(o.decision->>''factsRevision'','''') is null';
 if position(needle in d)=0 then raise exception 'M44_DISPATCHED_BUILDER_DRIFT';end if;
 execute replace(d,needle,'if not bootsy_planner_v2.can_build_obligation(o,p)');
end $builder$;

create function bootsy_planner_v2.can_retry_admission(p_job uuid) returns boolean
language sql stable security definer set search_path='' as $f$
 select exists(select from bootsy_planner_v2.job_bindings b
 join bootsy_authority.control c on c.singleton and c.authority='V2' and c.epoch=b.epoch
 where b.job_id=p_job and not exists(
  select from bootsy_planner_v2.job_bindings newer where newer.work_key=b.work_key and newer.attempt>b.attempt)
 and (bootsy_planner_v2.was_cancelled_admission(b.job_id) or (
  exists(select from bootsy_planner_v2.job_leases l where l.job_id=b.job_id and l.state='RETRY_WAIT' and l.retry_at<=statement_timestamp())
  and (select count(*) from bootsy_planner_v2.job_bindings x join bootsy_planner_v2.job_leases l on l.job_id=x.job_id where x.work_key=b.work_key)<3))
 and not exists(select from bootsy_planner_v2.job_bindings x where x.work_key=b.work_key and (
  exists(select from public.agent_spend_reservations r where r.job_id=x.job_id)
  or exists(select from public.qa_execution_authorizations a where a.job_id=x.job_id)
  or exists(select from public.qa_openai_send_decisions d where d.job_id=x.job_id and d.result in('ALLOWED','COUNT_ALLOWED')))))
$f$;
revoke all on function bootsy_planner_v2.can_retry_admission(uuid) from public,anon,authenticated,service_role;

create function bootsy_planner_v2.record_admission_denial(p_id uuid,p_receipt jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare o bootsy_planner_v2.obligations; e bigint; p bigint; r text; budget boolean; outcome bootsy_planner_v2.admission_outcomes;
begin
 e:=bootsy_planner_v2.assert_operational();
 select * into strict o from bootsy_planner_v2.obligations where id=p_id;
 select version into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 r:=p_receipt#>>'{admission,reason}';
 if r is null or r !~ '^[A-Z0-9_]{1,100}$' then r:='ADMISSION_NOT_ALLOWED';end if;
 if p_receipt->>'admitted' is distinct from 'false' then raise exception 'V2_ADMISSION_DENIAL_REQUIRED';end if;
 budget:=r ~ '(BUDGET|DAY_LIMIT|MONTH_LIMIT|USD|EXPOSURE|RESERVATION)';
 insert into bootsy_planner_v2.admission_outcomes(obligation_id,epoch,work_key,facts_revision,evidence_revision,
  policy_version,reason,state,recovery,receipt,retry_at)
 values(o.id,e,o.decision->>'workKey',o.decision->>'factsRevision',o.decision->>'evidenceRevision',p,r,
  case when budget then 'WAITING_BUDGET' else 'RETRY_WAIT' end,
  case when budget then 'BUDGET_AVAILABLE' else 'RETRY_DEADLINE' end,p_receipt,clock_timestamp()+interval '5 minutes')
 on conflict(obligation_id,epoch,work_key,facts_revision,evidence_revision,policy_version,reason)
 do update set receipt=excluded.receipt,retry_at=excluded.retry_at,observed_at=excluded.observed_at,resolved_at=null
 returning * into outcome;
 return p_receipt||jsonb_build_object('admissionOutcomeId',outcome.id,'state',outcome.state,
  'reason',case when budget then 'BLOCKED_BUDGET' else r end,'retryAt',outcome.retry_at,'recovery',outcome.recovery);
end $f$;
revoke all on function bootsy_planner_v2.record_admission_denial(uuid,jsonb) from public,anon,authenticated,service_role;

create or replace function public.qa_planner_v2_next_ready() returns jsonb
language plpgsql security definer set search_path='' as $f$
declare e bigint;r jsonb;
begin
 e:=bootsy_planner_v2.assert_operational();
 if exists(select from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.ledger_event_receipts x where x.event_id=o.event_id))
 then return jsonb_build_object('targets','[]'::jsonb,'reason','RECONCILIATION_REQUIRED');end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'revision',revision)),'[]') into r from (
  select o.id,o.revision from bootsy_planner_v2.obligations o
  join bootsy_planner_v2.ledger_frames f on f.id=o.frame_id and f.status='COMPLETE'
  join bootsy_planner_v2.shadow_cycle c on c.id=f.id and c.phase='COMPLETE' and c.authority='V2' and c.epoch=e
  left join lateral(select b.job_id from bootsy_planner_v2.job_bindings b
   where b.work_key=o.decision->>'workKey' order by b.attempt desc limit 1)b on true
  where o.decision->>'state'='READY' and o.decision->>'isObligation'='true'
   and not exists(select from bootsy_planner_v2.ledger_scope_exemptions x where x.frame_id=f.id and x.goal_key=o.goal_key)
   and (b.job_id is null or bootsy_planner_v2.can_retry_admission(b.job_id))
   and not exists(select from bootsy_planner_v2.admission_outcomes a where a.obligation_id=o.id and a.epoch=e
    and a.work_key=o.decision->>'workKey' and a.facts_revision=o.decision->>'factsRevision'
    and a.evidence_revision=o.decision->>'evidenceRevision' and a.policy_version=(f.metadata->>'policyVersion')::bigint
    and a.resolved_at is null and a.retry_at>clock_timestamp())
  order by o.snapshot_at,o.goal_key collate "C" limit 1
 )x;
 return jsonb_build_object('targets',r,'epoch',e);
end $f$;
revoke all on function public.qa_planner_v2_next_ready() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_next_ready() to service_role;

do $edit$ declare d text; needle text;begin
 d:=pg_get_functiondef('public.qa_planner_v2_materialize(uuid,bigint)'::regprocedure);
 needle:='if bootsy_planner_v2.was_cancelled_admission(b.job_id) or (exists(select from bootsy_planner_v2.job_leases where job_id=b.job_id and state=''RETRY_WAIT'' and retry_at<=clock_timestamp())
  and (select count(*) from bootsy_planner_v2.job_bindings x join bootsy_planner_v2.job_leases l on l.job_id=x.job_id where x.work_key=b.work_key)<3) then';
 if position(needle in d)=0 then raise exception 'M44_RETRY_CONTRACT_DRIFT';end if;
 d:=replace(d,needle,'if bootsy_planner_v2.can_retry_admission(b.job_id) then');
 needle:='then return jsonb_build_object(''admitted'',false,''admission'',c,''recovery'',c->>''recovery'');end if;';
 if position(needle in d)=0 then raise exception 'M44_DENIAL_CONTRACT_DRIFT';end if;
 d:=replace(d,needle,'then return bootsy_planner_v2.record_admission_denial(o.id,jsonb_build_object(''admitted'',false,''admission'',c,''recovery'',c->>''recovery''));end if;');
 needle:=' c:=public.qa_runtime_job_contract(p,j);';
 if position(needle in d)=0 then raise exception 'M44_PREFLIGHT_CONTRACT_DRIFT';end if;
 d:=replace(d,needle,' select a.receipt||jsonb_build_object(''admissionOutcomeId'',a.id,''state'',a.state,''retryAt'',a.retry_at,''recovery'',a.recovery,''replayed'',true) into c
  from bootsy_planner_v2.admission_outcomes a where a.obligation_id=o.id and a.epoch=e
   and a.work_key=o.decision->>''workKey'' and a.facts_revision=o.decision->>''factsRevision''
   and a.evidence_revision=o.decision->>''evidenceRevision'' and a.policy_version=p.version
   and a.resolved_at is null and a.retry_at>clock_timestamp() order by a.observed_at desc,a.id limit 1;
 if found then return c;end if;'||E'\n'||needle);
 needle:=' insert into public.agent_jobs select j.*;';
 if position(needle in d)=0 then raise exception 'M44_ADMISSION_COMMIT_DRIFT';end if;
 d:=replace(d,needle,' update bootsy_planner_v2.admission_outcomes set resolved_at=clock_timestamp() where obligation_id=o.id and epoch=e and resolved_at is null;'||E'\n'||needle);
 execute d;
 d:=pg_get_functiondef('public.qa_planner_v2_claim(timestamptz,text)'::regprocedure);
 needle:='where a.status=''QUEUED'' and v.epoch=e';
 if position(needle in d)=0 then raise exception 'M44_CLAIM_SCAN_DRIFT';end if;
 d:=replace(d,needle,needle||' and exists(select from bootsy_planner_v2.obligations eligible where eligible.id=v.obligation_id
  and eligible.decision->>''state'' in(''READY'',''DISPATCHED'') and eligible.decision->>''factsRevision''=v.facts_revision
  and eligible.decision->>''evidenceRevision''=v.evidence_revision and eligible.decision->>''workKey''=v.work_key)
 and not exists(select from bootsy_planner_v2.admission_outcomes denied
  where denied.obligation_id=v.obligation_id and denied.epoch=e and denied.work_key=v.work_key
  and denied.facts_revision=v.facts_revision and denied.evidence_revision=v.evidence_revision
  and denied.policy_version=v.policy_version and denied.resolved_at is null and denied.retry_at>clock_timestamp())');
 needle:='then continue;end if;';
 if position('or (c->>''financialPreflightRequired'' is distinct from ''false'' and not bootsy_planner_v2.certified_paid_envelope(j)) then continue;end if;' in d)=0
 then raise exception 'M44_CLAIM_DENIAL_DRIFT';end if;
 d:=replace(d,'or (c->>''financialPreflightRequired'' is distinct from ''false'' and not bootsy_planner_v2.certified_paid_envelope(j)) then continue;end if;',
 'or (c->>''financialPreflightRequired'' is distinct from ''false'' and not bootsy_planner_v2.certified_paid_envelope(j)) then
  perform bootsy_planner_v2.record_admission_denial(b.obligation_id,jsonb_build_object(''admitted'',false,''admission'',c,''recovery'',c->>''recovery''));continue;end if;');
 needle:='  until_at:=clock_timestamp()+interval ''90 seconds'';';
 if position(needle in d)=0 then raise exception 'M44_CLAIM_LEASE_DRIFT';end if;
 d:=replace(d,needle,'  update bootsy_planner_v2.admission_outcomes set resolved_at=clock_timestamp() where obligation_id=b.obligation_id and epoch=e and resolved_at is null;'||E'\n'||needle);
 execute d;
end $edit$;

alter function public.qa_planner_v2_m3_snapshot() rename to m44_previous_snapshot;
revoke all on function public.m44_previous_snapshot() from public,anon,authenticated,service_role;
create function public.qa_planner_v2_m3_snapshot() returns jsonb
language sql stable security definer set search_path='' as $f$
 with recent as(select a.*,o.goal_key from bootsy_planner_v2.admission_outcomes a
 join bootsy_planner_v2.obligations o on o.id=a.obligation_id
 join bootsy_authority.control c on c.singleton and c.epoch=a.epoch
 where a.resolved_at is null order by a.observed_at desc,a.id limit 2001)
 select public.m44_previous_snapshot()||jsonb_build_object('m44',jsonb_build_object(
  'version','PLANNER_V2_ADMISSION_READ_V1','complete',(select count(*)<=2000 from recent),
  'outcomes',coalesce((select jsonb_agg(jsonb_build_object('id',id,'goalKey',goal_key,'epoch',epoch,
   'factsRevision',facts_revision,'evidenceRevision',evidence_revision,'policyVersion',policy_version,
   'state',state,'reason',reason,'recovery',recovery,'retryAt',retry_at) order by observed_at,id) from recent),'[]')))
$f$;
revoke all on function public.qa_planner_v2_m3_snapshot() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_snapshot() to service_role;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
 where signature in('qa_planner_v2_materialize(uuid,bigint)','qa_planner_v2_claim(timestamp with time zone,text)');
notify pgrst,'reload schema';
