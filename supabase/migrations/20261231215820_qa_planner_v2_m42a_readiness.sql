-- M4.2A QA readiness ONLY. No authority/epoch/policy change, dispatcher or paid path.
set local lock_timeout='3s';
set local statement_timeout='30s';
create table bootsy_planner_v2.job_bindings (
 job_id uuid primary key references public.agent_jobs(id) deferrable initially deferred,
 obligation_id uuid not null references bootsy_planner_v2.obligations(id),
 obligation_revision bigint not null, work_key text not null,
 attempt integer not null check(attempt between 1 and 3),unique(work_key,attempt),
 epoch bigint not null, scope jsonb not null, capability text not null,
 contract text not null check(contract='PLANNER_JOB_V2_M42A'),
 facts_revision text not null, evidence_revision text not null,
 policy_version bigint not null, frozen_job jsonb not null,
 admission_receipt jsonb not null, created_at timestamptz not null default clock_timestamp()
);
create table bootsy_planner_v2.job_leases (
 job_id uuid primary key references bootsy_planner_v2.job_bindings(job_id),
 token uuid not null unique, worker_boot timestamptz not null, worker_commit text not null,
 epoch bigint not null, claimed_at timestamptz not null,
 expires_at timestamptz not null, state text not null check(state in
 ('RUNNING','COMPLETED','RECONCILIATION_REQUIRED','RETRY_WAIT')),
 receipt jsonb, retry_at timestamptz, check(expires_at>claimed_at)
);
create table bootsy_planner_v2.dispatch_receipts (
 id bigint generated always as identity primary key, job_id uuid not null,
 event text not null, receipt jsonb not null, created_at timestamptz not null default clock_timestamp()
);
do $rls$ declare t text;begin
 foreach t in array array['job_bindings','job_leases','dispatch_receipts'] loop
 execute format('alter table bootsy_planner_v2.%I enable row level security',t);
 execute format('revoke all on bootsy_planner_v2.%I from public,anon,authenticated,service_role',t);
 end loop;
end $rls$;

-- Deliberately no enable setting, service grant, or CAS capable of opening this gate.
-- A separately approved M4.2B migration must replace this function AND certify sinks.
create function bootsy_planner_v2.assert_operational() returns bigint
language plpgsql security definer set search_path='' as $fn$
begin raise exception 'M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN' using errcode='55000';end $fn$;

create function bootsy_planner_v2.frozen_job(j public.agent_jobs) returns jsonb
language sql immutable set search_path='' as $fn$
 select jsonb_build_array(j.id,j.job_type,j.market,j.brand,j.created_by,j.input-'entityResearchReceipt')
$fn$;
create function bootsy_planner_v2.immutable_binding() returns trigger
language plpgsql set search_path='' as $fn$
begin raise exception 'V2_JOB_BINDING_IMMUTABLE';end $fn$;
create trigger immutable_binding before update or delete on bootsy_planner_v2.job_bindings
for each row execute function bootsy_planner_v2.immutable_binding();

-- Builds only a certified bounded research request. Does not accept a caller's job payload.
-- Paid builders are explicitly unavailable until existing reserve/gate/send contracts certify V2.
create function bootsy_planner_v2.prepare_job(p_id uuid,p_revision bigint) returns public.agent_jobs
language plpgsql security definer set search_path='' as $fn$
declare o bootsy_planner_v2.obligations;p public.qa_execution_policy_revisions;j public.agent_jobs;
begin
 select * into strict o from bootsy_planner_v2.obligations where id=p_id;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if o.revision is distinct from p_revision or o.decision->>'state' is distinct from 'READY' or o.decision->>'isObligation' is distinct from 'true'
  or o.decision->>'workRequired' is distinct from 'true' or o.decision->>'policyVersion' is distinct from p.version::text
  or o.decision->'entity' is distinct from o.entity_ref
  or nullif(o.decision->>'workKey','') is null or nullif(o.decision->>'factsRevision','') is null
 then raise exception 'V2_OBLIGATION_STALE_OR_NOT_READY';end if;
 if o.decision->>'financialClass' is distinct from 'ZERO_PROVIDER'
  or o.decision->>'capability' is distinct from 'ENTITY_SOURCE_RESEARCH@V1'
 then raise exception 'V2_EXECUTION_CONTRACT_NOT_CERTIFIED';end if;
 if o.goal not in ('PRICE_RESEARCH','SPEC_RESEARCH','MM','RESOLVE_IDENTITY')
  or o.entity_ref->>'kind' not in ('MM','MMV','PRODUCT','SOURCE_OPPORTUNITY')
 then raise exception 'V2_EXECUTION_SCOPE_NOT_CERTIFIED';end if;
 -- A shadow frame may be old: never admit it just because it once said READY.
 if exists(select from bootsy_planner_v2.outbox e
  where e.occurred_at>o.snapshot_at
   and not (e.source_table='agent_jobs' and exists(select from bootsy_planner_v2.job_bindings b where b.job_id::text=e.source_key::jsonb->>'id'))
   and not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=e.event_id))
 then raise exception 'V2_FACT_FRONTIER_RECONCILIATION_REQUIRED';end if;
 j.id:=gen_random_uuid();j.status:='QUEUED';j.market:=o.entity_ref->>'market';j.brand:=o.entity_ref->>'brand';
 j.job_type:=case o.goal when 'PRICE_RESEARCH' then 'PRICE_INTELLIGENCE'
 when 'SPEC_RESEARCH' then 'SPEC_INTELLIGENCE' when 'MM' then 'BRAND_CONNECTOR' else 'MMV_DISCOVERY' end;
 j.created_by:=p.actor_id;j.created_at:=clock_timestamp();j.updated_at:=j.created_at;
 j.input:=jsonb_build_object('provider','entity-source-research','revision',p.version,
 'maximumProviderCalls',0,'maximumUsd',0,'evidenceRevision',o.decision->>'evidenceRevision',
 'entityResearch',jsonb_build_object('version','ENTITY_SOURCE_RESEARCH_V1','kind',o.entity_ref->>'kind',
 'id',o.entity_ref->>'id','goal',o.goal));
 if bootsy_authority.entity_research_scope(j) is null then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
 return j;
end $fn$;

create function public.qa_planner_v2_prepare_job(p_id uuid,p_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare j public.agent_jobs;p public.qa_execution_policy_revisions;c jsonb;
begin
 j:=bootsy_planner_v2.prepare_job(p_id,p_revision);
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 c:=public.qa_runtime_job_contract(p,j);
 return jsonb_build_object('version','PLANNER_JOB_V2_M42A','executionAuthorized',false,
 'admission',c,'operationalBlocker','M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN',
 'scope',j.input->'entityResearch','maximumUsd',0,'maximumProviderCalls',0);
end $fn$;

create function public.qa_planner_v2_materialize(p_id uuid,p_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare e bigint;o bootsy_planner_v2.obligations;b bootsy_planner_v2.job_bindings;
 j public.agent_jobs;p public.qa_execution_policy_revisions;c jsonb;next_attempt integer:=1;
begin
 e:=bootsy_planner_v2.assert_operational();
 -- Same global admission/claim lock as V1; no independent concurrency pool.
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into strict o from bootsy_planner_v2.obligations where id=p_id for update;
 if o.revision<>p_revision then raise exception 'V2_OBLIGATION_REVISION_CONFLICT' using errcode='40001';end if;
 select * into b from bootsy_planner_v2.job_bindings where work_key=o.decision->>'workKey' order by attempt desc limit 1;
 if found then
  if b.obligation_id<>o.id or b.facts_revision is distinct from o.decision->>'factsRevision'
   or b.epoch<>e then raise exception 'V2_WORK_KEY_RECONCILIATION_REQUIRED';end if;
  if exists(select from bootsy_planner_v2.job_leases where job_id=b.job_id and state='RETRY_WAIT' and retry_at<=clock_timestamp()) and b.attempt<3 then
   next_attempt:=b.attempt+1;
  else return b.admission_receipt||jsonb_build_object('replayed',true);end if;
 end if;
 j:=bootsy_planner_v2.prepare_job(p_id,p_revision);
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1 for share;
 c:=public.qa_runtime_job_contract(p,j);
 if c->>'allowed' is distinct from 'true' or c->>'workerClaimable' is distinct from 'true'
  or c->>'financialPreflightRequired' is distinct from 'false'
 then return jsonb_build_object('admitted',false,'admission',c,'recovery',c->>'recovery');end if;
 c:=jsonb_build_object('version','PLANNER_JOB_V2_M42A','admitted',true,'jobId',j.id,
 'obligationId',o.id,'obligationRevision',o.revision,'workKey',o.decision->>'workKey',
 'epoch',e,'scope',o.entity_ref,'capability',o.decision->>'capability','admission',c,
 'attempt',next_attempt,'maximumUsd',0,'providerCalls',0,'financialPreflight','ZERO_PROVIDER_NO_RESERVATION');
 insert into bootsy_planner_v2.job_bindings(job_id,obligation_id,obligation_revision,work_key,epoch,scope,
 capability,contract,facts_revision,evidence_revision,policy_version,frozen_job,admission_receipt,attempt)
 values(j.id,o.id,o.revision,o.decision->>'workKey',e,o.entity_ref,o.decision->>'capability','PLANNER_JOB_V2_M42A',
 o.decision->>'factsRevision',o.decision->>'evidenceRevision',p.version,bootsy_planner_v2.frozen_job(j),c,next_attempt);
 insert into public.agent_jobs select j.*;
 insert into bootsy_planner_v2.dispatch_receipts(job_id,event,receipt) values(j.id,'ADMITTED',c);
 return c;
end $fn$;

-- Claim scans admitted bindings only. NO call to claim_next_agent_job, poll, tick or plan.
create function public.qa_planner_v2_claim(p_boot timestamptz,p_commit text) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare e bigint;j public.agent_jobs;b bootsy_planner_v2.job_bindings;
 p public.qa_execution_policy_revisions;c jsonb;t uuid:=gen_random_uuid();until_at timestamptz;
begin
 e:=bootsy_planner_v2.assert_operational();
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return jsonb_build_object('reason','GLOBAL_CONCURRENCY_BUSY');end if;
 if not exists(select from public.qa_runtime_worker_capabilities where boot_at=p_boot and commit_sha=p_commit
  and capabilities ? 'ENTITY_SOURCE_RESEARCH_V1' and disabled_at is null and last_seen_at>clock_timestamp()-interval '2 minutes')
 then raise exception 'V2_WORKER_CAPABILITY_NOT_LIVE';end if;
 if exists(select from public.agent_jobs where status='RUNNING')
  or exists(select from public.watcher_schedule_jobs where status='RUNNING')
 then return jsonb_build_object('reason','GLOBAL_CONCURRENCY_BUSY');end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1 for share;
 for j in select a.* from public.agent_jobs a join bootsy_planner_v2.job_bindings v on v.job_id=a.id
 where a.status='QUEUED' and v.epoch=e
 -- Least recently admitted brand wins; stable FIFO within brand. Bounded before contracts.
 order by (select max(l.claimed_at) from bootsy_planner_v2.job_leases l join bootsy_planner_v2.job_bindings x on x.job_id=l.job_id
 where x.scope->>'brand'=v.scope->>'brand') nulls first,a.created_at,a.id limit 4 for update of a skip locked
 loop
  select * into strict b from bootsy_planner_v2.job_bindings where job_id=j.id;
  perform 1 from bootsy_planner_v2.obligations o where o.id=b.obligation_id and o.revision=b.obligation_revision
   and o.decision->>'state'='READY' and o.decision->>'factsRevision'=b.facts_revision for share;
  if not found or p.version<>b.policy_version then continue;end if;
  -- Re-evaluate canonical scope, source, window and all existing runtime guards at claim.
  perform bootsy_planner_v2.prepare_job(b.obligation_id,b.obligation_revision);
  c:=public.qa_runtime_job_contract(p,j);
  if c->>'allowed' is distinct from 'true' or c->>'workerClaimable' is distinct from 'true'
   or c->>'financialPreflightRequired' is distinct from 'false' then continue;end if;
  until_at:=clock_timestamp()+interval '90 seconds';
  j.claimed_at:=clock_timestamp();
  insert into bootsy_planner_v2.job_leases(job_id,token,worker_boot,worker_commit,epoch,claimed_at,expires_at,state)
   values(j.id,t,p_boot,p_commit,e,j.claimed_at,until_at,'RUNNING');
  update public.agent_jobs set status='RUNNING',claimed_at=j.claimed_at,updated_at=clock_timestamp()
   where id=j.id and status='QUEUED' returning * into strict j;
  c:=jsonb_build_object('job',to_jsonb(j),'leaseToken',t,'epoch',e,'expiresAt',until_at,
   'workKey',b.work_key,'scope',b.scope,'capability',b.capability,'contract',b.contract);
  insert into bootsy_planner_v2.dispatch_receipts(job_id,event,receipt) values(j.id,'CLAIMED',c);
  return c;
 end loop;
 return jsonb_build_object('reason','NO_ELIGIBLE_ADMITTED_WORK','recovery','RECONCILE_FACTS_POLICY_WINDOW_OR_CAPABILITY');
end $fn$;

create function public.qa_planner_v2_lease(p_job uuid,p_token uuid,p_boot timestamptz,p_commit text) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare e bigint;l bootsy_planner_v2.job_leases;b bootsy_planner_v2.job_bindings;
begin
 e:=bootsy_planner_v2.assert_operational();
 select * into strict l from bootsy_planner_v2.job_leases where job_id=p_job for update;
 select * into strict b from bootsy_planner_v2.job_bindings where job_id=p_job;
 if l.token<>p_token or l.worker_boot<>p_boot or l.worker_commit<>p_commit or l.epoch<>e or b.epoch<>e
  or l.state<>'RUNNING' or l.expires_at<=clock_timestamp()
  or not exists(select from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=l.claimed_at)
 then raise exception 'V2_EXACT_LEASE_REQUIRED' using errcode='55000';end if;
 update bootsy_planner_v2.job_leases set expires_at=clock_timestamp()+interval '90 seconds' where job_id=p_job returning * into l;
 return jsonb_build_object('jobId',p_job,'epoch',e,'expiresAt',l.expires_at,'leaseToken',l.token);
end $fn$;

create function public.qa_planner_v2_recover(p_job uuid) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare e bigint;l bootsy_planner_v2.job_leases;c jsonb;exposure boolean;
begin
 e:=bootsy_planner_v2.assert_operational();
 select * into strict l from bootsy_planner_v2.job_leases where job_id=p_job for update;
 if l.epoch<>e then raise exception 'V2_PREVIOUS_EPOCH_RECONCILIATION_REQUIRED';end if;
 if l.state<>'RUNNING' then return l.receipt;end if;
 if l.expires_at>clock_timestamp() then raise exception 'V2_LEASE_STILL_LIVE';end if;
 exposure:=exists(select from public.agent_spend_reservations where job_id=p_job)
  or exists(select from public.qa_execution_authorizations where job_id=p_job)
  or exists(select from public.qa_openai_send_decisions where job_id=p_job and result in ('ALLOWED','COUNT_ALLOWED'));
 c:=jsonb_build_object('jobId',p_job,'reason',case when exposure then 'FINANCIAL_RECONCILIATION_REQUIRED' else 'EXPIRED_ZERO_PROVIDER_LEASE' end,
 'state',case when exposure then 'RECONCILIATION_REQUIRED' else 'RETRY_WAIT' end,
 'recovery',case when exposure then 'VERIFY_EXISTING_RECEIPTS_NO_REPLAY' else 'BOUNDED_ZERO_PROVIDER_RETRY_OR_NEW_EVIDENCE_AFTER_THREE_ATTEMPTS' end,
 'satisfiesCoverage',false,'replayedSend',false);
 update bootsy_planner_v2.job_leases set state=c->>'state',receipt=c,
 retry_at=case when exposure then null else clock_timestamp()+interval '60 seconds' end where job_id=p_job;
 -- Keep immutable historic execution/claim; no resetting claim_at or reusing a send.
 update public.agent_jobs set status='FAILED',completed_at=clock_timestamp(),error=c where id=p_job and status='RUNNING' and claimed_at=l.claimed_at;
 insert into bootsy_planner_v2.dispatch_receipts(job_id,event,receipt) values(p_job,'RECOVERY_REQUIRED',c);
 return c;
end $fn$;

create function public.qa_planner_v2_finish(p_job uuid,p_token uuid,p_boot timestamptz,p_commit text) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare c jsonb;j public.agent_jobs;l bootsy_planner_v2.job_leases;e bigint;
begin
 e:=bootsy_planner_v2.assert_operational();
 select * into strict l from bootsy_planner_v2.job_leases where job_id=p_job for update;
 if l.state='COMPLETED' and l.token=p_token and l.worker_boot=p_boot and l.worker_commit=p_commit and l.epoch=e then return l.receipt;end if;
 perform public.qa_planner_v2_lease(p_job,p_token,p_boot,p_commit);
 select * into strict j from public.agent_jobs where id=p_job for update;
 c:=j.input->'entityResearchReceipt';
 -- Existing checkpoint validates provenance, scope and bound zero-provider result.
 if c is null then raise exception 'V2_VERIFIED_EXECUTOR_CHECKPOINT_REQUIRED';end if;
 perform public.qa_m41_entity_research_checkpoint(j.id,j.claimed_at,c);
 c:=jsonb_build_object('jobId',p_job,'outcome',c->>'outcome','satisfiesCoverage',false,
 'recovery','RECONCILE_EXECUTOR_OUTCOME_WITH_CURRENT_EVIDENCE','providerCalls',0,'costUsd',0);
 update public.agent_jobs set status='COMPLETED',completed_at=clock_timestamp() where id=p_job;
 update bootsy_planner_v2.job_leases set state='COMPLETED',receipt=c where job_id=p_job;
 insert into bootsy_planner_v2.dispatch_receipts(job_id,event,receipt) values(p_job,'EXECUTOR_COMPLETED_NOT_COVERAGE',c);
 return c;
end $fn$;

-- A bound V2 job must pass the readiness guard at the physical queue boundary too.
create function bootsy_planner_v2.guard_bound_job() returns trigger
language plpgsql security definer set search_path='' as $fn$
declare b bootsy_planner_v2.job_bindings;e bigint;
begin
 select * into b from bootsy_planner_v2.job_bindings where job_id=new.id;
 if not found then return new;end if;
 e:=bootsy_planner_v2.assert_operational();
 if b.epoch<>e or bootsy_planner_v2.frozen_job(new) is distinct from b.frozen_job
 then raise exception 'V2_FROZEN_JOB_MISMATCH';end if;
 if new.status='RUNNING' and not exists(select from bootsy_planner_v2.job_leases l
  where l.job_id=new.id and l.epoch=e and l.claimed_at=new.claimed_at and l.state='RUNNING' and l.expires_at>clock_timestamp())
 then raise exception 'V2_EXACT_LEASE_REQUIRED';end if;
 return new;
end $fn$;
create trigger qa_m42a_bound_job before insert or update on public.agent_jobs
for each row execute function bootsy_planner_v2.guard_bound_job();

-- Prepare the physical fence for bound jobs; V1-only producers stay V1-only.
-- The operational guard above still rejects every bound V2 execution in QA.
do $patch$ declare d text;begin
 select pg_get_functiondef('bootsy_authority.guard_execution()'::regprocedure) into d;
 if md5(d)<>'d983f05b4763af697bcba6f306babd55' then raise exception 'M42A_EXECUTION_FENCE_DRIFT';end if;
 execute replace(d,'if tg_op=''INSERT'' then',
 'if tg_table_name=''agent_jobs'' and exists(select from bootsy_planner_v2.job_bindings where job_id=new.id) then
   perform bootsy_planner_v2.assert_operational();return new;
  end if;
  if tg_op=''INSERT'' then');
 select pg_get_functiondef('bootsy_authority.assert_execution(text,uuid)'::regprocedure) into d;
 if md5(d)<>'d70e12500ca3957b2032dec4829d812a' then raise exception 'M42A_EXECUTION_ASSERTION_DRIFT';end if;
 execute replace(d,'e:=bootsy_authority.assert_current();',
 'if p_table=''agent_jobs'' and exists(select from bootsy_planner_v2.job_bindings where job_id=p_id) then
   e:=bootsy_planner_v2.assert_operational();
   if not exists(select from bootsy_planner_v2.job_leases l join bootsy_planner_v2.job_bindings b on b.job_id=l.job_id
     join public.agent_jobs j on j.id=l.job_id where l.job_id=p_id and l.epoch=e and b.epoch=e and l.state=''RUNNING''
     and j.status=''RUNNING'' and j.claimed_at=l.claimed_at and l.expires_at>clock_timestamp())
    then raise exception ''V2_EXACT_LEASE_REQUIRED'';end if;
   return;
  end if;
  e:=bootsy_authority.assert_current();');
 select pg_get_functiondef('public.qa_s28_guard_agent_job()'::regprocedure) into d;
 if md5(d)<>'814bd1cdd90f6007078f3dea50a31d34' then raise exception 'M42A_ADMISSION_GUARD_DRIFT';end if;
 execute replace(d,'if new.status not in',
 'if exists(select from bootsy_planner_v2.job_bindings where job_id=new.id) then
   perform bootsy_planner_v2.assert_operational();
   if new.status in (''QUEUED'',''RUNNING'') then
    perform 1 from public.qa_budget_policy where singleton for update nowait;
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if public.qa_runtime_job_contract(p,new)->>''allowed'' is distinct from ''true''
      or public.qa_runtime_job_contract(p,new)->>''financialPreflightRequired'' is distinct from ''false''
    then raise exception ''V2_RUNTIME_ADMISSION_CHANGED'';end if;
   end if;
   return new;
  end if;
  if new.status not in');
end $patch$;

-- No privileges on private helpers/tables. Only controlled service RPCs are exposed.
revoke all on function bootsy_planner_v2.assert_operational(),bootsy_planner_v2.frozen_job(public.agent_jobs),
 bootsy_planner_v2.immutable_binding(),bootsy_planner_v2.prepare_job(uuid,bigint),bootsy_planner_v2.guard_bound_job()
 from public,anon,authenticated,service_role;
revoke all on function public.qa_planner_v2_prepare_job(uuid,bigint),public.qa_planner_v2_materialize(uuid,bigint),
 public.qa_planner_v2_claim(timestamptz,text),public.qa_planner_v2_lease(uuid,uuid,timestamptz,text),public.qa_planner_v2_recover(uuid)
 ,public.qa_planner_v2_finish(uuid,uuid,timestamptz,text)
 from public,anon,authenticated;
grant execute on function public.qa_planner_v2_prepare_job(uuid,bigint),public.qa_planner_v2_materialize(uuid,bigint),
 public.qa_planner_v2_claim(timestamptz,text),public.qa_planner_v2_lease(uuid,uuid,timestamptz,text),public.qa_planner_v2_recover(uuid)
 ,public.qa_planner_v2_finish(uuid,uuid,timestamptz,text)
 to service_role;
