-- Dormant QA preparation. The operational guard remains physically closed.
set local lock_timeout='2s';set local statement_timeout='8s';
-- This column is an immutable admission ordinal. Execution retry limits stay three.
alter table bootsy_planner_v2.job_bindings drop constraint job_bindings_attempt_check;
alter table bootsy_planner_v2.job_bindings add constraint job_bindings_attempt_check check(attempt>=1);
create function bootsy_planner_v2.was_cancelled_admission(p_job uuid) returns boolean
language sql stable security definer set search_path='' as $f$
 select exists(select from public.agent_jobs j where j.id=p_job and j.status='FAILED' and j.claimed_at is null
 and j.error->>'code'='V2_ADMISSION_SUPERSEDED'
 and exists(select from bootsy_planner_v2.dispatch_receipts d where d.job_id=j.id
  and d.event='ADMISSION_CANCELLED_BEFORE_EXECUTION' and d.receipt=j.error)
 and not exists(select from bootsy_planner_v2.job_leases l where l.job_id=j.id)
 and not exists(select from public.agent_spend_reservations r where r.job_id=j.id)
 and not exists(select from public.qa_execution_authorizations a where a.job_id=j.id)
 and not exists(select from public.qa_openai_send_decisions d where d.job_id=j.id))
$f$;
revoke all on function bootsy_planner_v2.was_cancelled_admission(uuid) from public,anon,authenticated,service_role;
create function bootsy_planner_v2.cancelled_admission(old_job public.agent_jobs,new_job public.agent_jobs)
returns boolean language sql stable security definer set search_path='' as $f$
 select old_job.status='QUEUED' and new_job.status='FAILED' and old_job.claimed_at is null and new_job.claimed_at is null
 and old_job.id=new_job.id and bootsy_planner_v2.frozen_job(old_job)=bootsy_planner_v2.frozen_job(new_job)
 and old_job.input=new_job.input and new_job.error->>'code'='V2_ADMISSION_SUPERSEDED'
 and not exists(select from bootsy_planner_v2.job_leases l where l.job_id=old_job.id)
 and not exists(select from public.agent_spend_reservations r where r.job_id=old_job.id)
 and not exists(select from public.qa_execution_authorizations a where a.job_id=old_job.id)
 and not exists(select from public.qa_openai_send_decisions d where d.job_id=old_job.id)
 and exists(select from bootsy_planner_v2.dispatch_receipts d where d.job_id=old_job.id
  and d.event='ADMISSION_CANCELLED_BEFORE_EXECUTION' and d.receipt=new_job.error
  and d.receipt->>'transactionId'=pg_current_xact_id()::text)
$f$;
revoke all on function bootsy_planner_v2.cancelled_admission(public.agent_jobs,public.agent_jobs) from public,anon,authenticated,service_role;

create function bootsy_planner_v2.reconcile_admitted(p_limit integer default 4) returns integer
language plpgsql security definer set search_path='' as $f$
declare e bigint;r record;receipt jsonb;n integer:=0;begin
 e:=bootsy_planner_v2.assert_operational();
 if p_limit is null or p_limit not between 1 and 4 then raise exception 'V2_RECOVERY_BOUND_REQUIRED';end if;
 for r in with bounded as materialized(select j.id from public.agent_jobs j
   join bootsy_planner_v2.job_bindings b on b.job_id=j.id where j.status='QUEUED' and b.epoch=e
   order by j.created_at,j.id limit p_limit for update of j skip locked)
 select j.id,b.work_key from bounded x join public.agent_jobs j on j.id=x.id
 join bootsy_planner_v2.job_bindings b on b.job_id=j.id join bootsy_planner_v2.obligations o on o.id=b.obligation_id
 where (o.decision->>'factsRevision' is distinct from b.facts_revision
  or o.decision->>'evidenceRevision' is distinct from b.evidence_revision
  or o.decision->>'workKey' is distinct from b.work_key
  or o.decision->>'capability' is distinct from b.capability
  or o.decision->>'state' in ('SATISFIED','WAITING_HUMAN')
  or b.policy_version<>(select max(version) from public.qa_execution_policy_revisions))
 and not exists(select from bootsy_planner_v2.job_leases l where l.job_id=j.id)
 and not exists(select from public.agent_spend_reservations s where s.job_id=j.id)
 and not exists(select from public.qa_execution_authorizations a where a.job_id=j.id)
 and not exists(select from public.qa_openai_send_decisions d where d.job_id=j.id)
 loop
  receipt:=jsonb_build_object('code','V2_ADMISSION_SUPERSEDED','jobId',r.id,'workKey',r.work_key,
   'epoch',e,'transactionId',pg_current_xact_id()::text,'providerCalls',0,'satisfiesCoverage',false);
  insert into bootsy_planner_v2.dispatch_receipts(job_id,event,receipt)
   values(r.id,'ADMISSION_CANCELLED_BEFORE_EXECUTION',receipt);
  update public.agent_jobs set status='FAILED',error=receipt,completed_at=clock_timestamp(),updated_at=clock_timestamp()
   where id=r.id and status='QUEUED';n:=n+1;
 end loop;
 return n;
end $f$;
revoke all on function bootsy_planner_v2.reconcile_admitted(integer) from public,anon,authenticated,service_role;

-- Exact context checks reject parallel changes instead of silently replacing another release.
do $edit$ declare d text;needle text;replacement text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.guard_bound_job()'::regprocedure);
 needle:=' if new.status in (''RUNNING'',''COMPLETED'',''FAILED'') and not exists';
 if position(needle in d)=0 then raise exception 'M43_BOUND_GUARD_DRIFT';end if;
 d:=replace(d,needle,' if tg_op=''UPDATE'' and bootsy_planner_v2.cancelled_admission(old,new) then return new;end if;'||E'\n'||needle);
 execute d;
 d:=pg_get_functiondef('bootsy_planner_v2.prepare_job(uuid,bigint)'::regprocedure);
 needle:='o.decision->>''state'' is distinct from ''READY''';
 if position(needle in d)=0 then raise exception 'M43_PREPARE_CONTRACT_DRIFT';end if;
 replacement:='(o.decision->>''state'' is distinct from ''READY'' and not (o.decision->>''state''=''DISPATCHED'' and exists(
  select from bootsy_planner_v2.job_bindings b join public.agent_jobs admitted_job on admitted_job.id=b.job_id
  join bootsy_authority.control c on c.singleton and c.authority=''V2'' and c.epoch=b.epoch
  where b.obligation_id=o.id and admitted_job.status=''QUEUED'' and b.scope=o.entity_ref
  and b.work_key=o.decision->>''workKey'' and b.facts_revision=o.decision->>''factsRevision''
  and b.evidence_revision=o.decision->>''evidenceRevision'' and b.capability=o.decision->>''capability''
  and b.policy_version=p.version)))';
 execute replace(d,needle,replacement);
 d:=pg_get_functiondef('public.qa_planner_v2_claim(timestamptz,text)'::regprocedure);
 if position('declare e bigint;j public.agent_jobs;b bootsy_planner_v2.job_bindings;' in d)=0
  or position('o.revision=b.obligation_revision' in d)=0 or position('prepare_job(b.obligation_id,b.obligation_revision)' in d)=0
 then raise exception 'M43_CLAIM_CONTRACT_DRIFT';end if;
 d:=replace(d,'declare e bigint;j public.agent_jobs;b bootsy_planner_v2.job_bindings;',
  'declare current_revision bigint;e bigint;j public.agent_jobs;b bootsy_planner_v2.job_bindings;');
 needle:=' select a.* into j from public.agent_jobs a join bootsy_planner_v2.job_leases l on l.job_id=a.id';
 if position(needle in d)=0 then raise exception 'M43_CLAIM_RECOVERY_DRIFT';end if;
 d:=replace(d,needle,' perform bootsy_planner_v2.reconcile_admitted(4);'||E'\n'||needle);
 d:=replace(d,'perform 1 from bootsy_planner_v2.obligations o where o.id=b.obligation_id and o.revision=b.obligation_revision',
  'select o.revision into current_revision from bootsy_planner_v2.obligations o where o.id=b.obligation_id');
 needle:='and o.decision->>''state''=''READY'' and o.decision->>''factsRevision''=b.facts_revision for share;';
 if position(needle in d)=0 then raise exception 'M43_CLAIM_BINDING_DRIFT';end if;
 d:=replace(d,needle,'and o.decision->>''state'' in (''READY'',''DISPATCHED'') and o.entity_ref=b.scope
  and o.decision->>''factsRevision''=b.facts_revision and o.decision->>''evidenceRevision''=b.evidence_revision
  and o.decision->>''workKey''=b.work_key and o.decision->>''capability''=b.capability for share;');
 d:=replace(d,'prepare_job(b.obligation_id,b.obligation_revision)','prepare_job(b.obligation_id,current_revision)');execute d;
 d:=pg_get_functiondef('public.qa_planner_v2_materialize(uuid,bigint)'::regprocedure);
 needle:='if b.obligation_id<>o.id or b.facts_revision is distinct from o.decision->>''factsRevision''';
 if position(needle in d)=0 or position('b.attempt<3' in d)=0 then raise exception 'M43_MATERIALIZE_DRIFT';end if;
 d:=replace(d,needle,'if b.obligation_id<>o.id or (not bootsy_planner_v2.was_cancelled_admission(b.job_id) and (b.facts_revision is distinct from o.decision->>''factsRevision''');
 d:=replace(d,'or b.epoch<>e then raise exception ''V2_WORK_KEY_RECONCILIATION_REQUIRED'';',
  'or b.epoch<>e)) then raise exception ''V2_WORK_KEY_RECONCILIATION_REQUIRED'';');
 needle:='if exists(select from bootsy_planner_v2.job_leases where job_id=b.job_id and state=''RETRY_WAIT'' and retry_at<=clock_timestamp()) and b.attempt<3 then';
 if position(needle in d)=0 then raise exception 'M43_EXECUTION_RETRY_DRIFT';end if;
 d:=replace(d,needle,'if bootsy_planner_v2.was_cancelled_admission(b.job_id) or (exists(select from bootsy_planner_v2.job_leases where job_id=b.job_id and state=''RETRY_WAIT'' and retry_at<=clock_timestamp())
  and (select count(*) from bootsy_planner_v2.job_bindings x join bootsy_planner_v2.job_leases l on l.job_id=x.job_id where x.work_key=b.work_key)<3) then');
 execute d;
end $edit$;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
 where signature in ('qa_planner_v2_claim(timestamp with time zone,text)','qa_planner_v2_materialize(uuid,bigint)');
notify pgrst,'reload schema';
