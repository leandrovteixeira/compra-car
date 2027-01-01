-- QA ONLY, M3 metadata shadow. No operational authority switch or dispatch entrypoint.
set local lock_timeout='3s';
set local statement_timeout='30s';
do $guard$ begin
 if not exists(select from public.qa_execution_policy_revisions where version=701 and mode='SUPERVISED')
 or to_regclass('bootsy_planner_v2.outbox') is null then raise exception 'M3_QA_M2_REQUIRED';end if;
end $guard$;

create table bootsy_planner_v2.ledger_control(
 singleton boolean primary key default true check(singleton),
 mode text not null default 'SHADOW' check(mode='SHADOW'),
 authority text not null default 'V1' check(authority='V1'),
 execution_authorized boolean not null default false check(not execution_authorized),
 paused boolean not null default false
);
insert into bootsy_planner_v2.ledger_control default values;
create table bootsy_planner_v2.ledger_frames(
 id uuid primary key,metadata jsonb not null,
 captured_at timestamptz not null,expected_count integer not null check(expected_count>0 and expected_count<=50000),
 digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 status text not null default 'STAGING' check(status in('STAGING','SEALED','COMPLETE')),
 cursor text not null default '',processed integer not null default 0,
 created_at timestamptz not null default clock_timestamp(),completed_at timestamptz,
 check(metadata->>'version'='PLANNER_V2_M3_FRAME_V1' and metadata->>'mode'='SHADOW'
 and metadata->>'authority'='V1' and metadata->>'executionAuthorized'='false')
);
create table bootsy_planner_v2.ledger_stage(
 frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 item_key text collate "C" not null,kind text not null check(kind in('PROJECTION','HISTORY')),
 payload jsonb not null,payload_digest text not null,
 primary key(frame_id,item_key)
);
create table bootsy_planner_v2.obligations(
 id uuid not null unique default gen_random_uuid(),goal_key text primary key,
 entity_ref jsonb not null,goal text not null,
 decision jsonb not null,frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 snapshot_at timestamptz not null,revision bigint not null default 1,
 mode text not null default 'SHADOW' check(mode='SHADOW'),
 execution_authorized boolean not null default false check(not execution_authorized)
);
create table bootsy_planner_v2.ledger_evaluations(
 frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 projection_key text not null,goal_key text not null references bootsy_planner_v2.obligations(goal_key),
 payload jsonb not null,primary key(frame_id,projection_key)
);
create table bootsy_planner_v2.ledger_projections(
 projection_key text primary key,goal_key text not null references bootsy_planner_v2.obligations(goal_key),
 frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 snapshot_at timestamptz not null,decision jsonb not null
);
create table bootsy_planner_v2.ledger_history(
 frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 reference text not null,payload jsonb not null,
 primary key(frame_id,reference)
);
create table bootsy_planner_v2.ledger_event_receipts(
 event_id uuid primary key references bootsy_planner_v2.outbox(event_id),
 entity_key text not null,entity_revision bigint not null,
 frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 consumed_at timestamptz not null default clock_timestamp(),unique(entity_key,entity_revision)
);
create table bootsy_planner_v2.ledger_scope_exemptions(
 frame_id uuid not null references bootsy_planner_v2.ledger_frames(id),
 goal_key text not null references bootsy_planner_v2.obligations(goal_key),
 basis text not null check(basis='OUTSIDE_CURRENT_FRAME_UNIVERSE_NOT_SATISFACTION'),
 primary key(frame_id,goal_key)
);
create index planner_v2_ledger_state on bootsy_planner_v2.obligations((decision->>'state'));
create index planner_v2_ledger_history_reference on bootsy_planner_v2.ledger_history(reference);
do $rls$ declare t text;begin
 foreach t in array array['ledger_control','ledger_frames','ledger_stage','obligations','ledger_evaluations','ledger_projections','ledger_history','ledger_event_receipts','ledger_scope_exemptions'] loop
 execute format('alter table bootsy_planner_v2.%I enable row level security',t);
 execute format('revoke all on bootsy_planner_v2.%I from public,anon,authenticated,service_role',t);
 end loop;
end $rls$;

create function bootsy_planner_v2.m3_check_enabled() returns void language plpgsql set search_path='' as $f$
begin
 if not exists(select from bootsy_planner_v2.ledger_control where not paused and mode='SHADOW' and authority='V1' and not execution_authorized)
 then raise exception 'M3_SHADOW_PAUSED';end if;
end $f$;
create function bootsy_planner_v2.m3_validate_decision(d jsonb,owner_required boolean) returns void language plpgsql set search_path='' as $f$
begin
 if d is null or coalesce(d->>'version','') not in('PLANNER_V2_M1','PLANNER_V2_M3_COMPATIBILITY_V1') or d->>'mode' is distinct from 'SHADOW'
 or d->>'authority' is distinct from 'V1' or d->>'executionAuthorized' is distinct from 'false'
 or nullif(d->>'goalKey','') is null or nullif(d->>'projectionKey','') is null
 or (owner_required and (d->>'isObligation' is distinct from 'true' or d->>'goalKey' is distinct from d->>'projectionKey'))
 or jsonb_typeof(d->'recovery') is distinct from 'array' or jsonb_typeof(d->'coverage') is distinct from 'object'
 then raise exception 'M3_DECISION_INVALID';end if;
 if d->>'state'='SATISFIED' then
  if d#>>'{satisfaction,predicateVersion}' is distinct from 'COVERAGE_V1'
   or d#>>'{satisfaction,factsRevision}' is distinct from d->>'factsRevision'
   or jsonb_array_length(coalesce(d#>'{satisfaction,proofReferences}','[]'))=0
   or d#>>'{coverage,state}' not in('VERIFIED','NOT_APPLICABLE')
   or jsonb_array_length(coalesce(d#>'{coverage,proofs}','[]'))=0
  then raise exception 'M3_SATISFACTION_PROOF_REQUIRED';end if;
 elsif jsonb_array_length(d->'recovery')=0 then raise exception 'M3_RECOVERY_REQUIRED';end if;
 if d#>>'{coverage,state}'='NOT_APPLICABLE' and nullif(d#>>'{coverage,notApplicableBasis}','') is null
 then raise exception 'M3_EXEMPTION_BASIS_REQUIRED';end if;
end $f$;

create function public.qa_planner_v2_m3_begin(p_id uuid,p_metadata jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r bootsy_planner_v2.ledger_frames;v jsonb;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 if p_metadata->>'version' is distinct from 'PLANNER_V2_M3_FRAME_V1'
 or p_metadata->>'authority' is distinct from 'V1' or p_metadata->>'mode' is distinct from 'SHADOW'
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

create function public.qa_planner_v2_m3_stage(p_id uuid,p_items jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r bootsy_planner_v2.ledger_frames;x jsonb;d jsonb;o jsonb;h text;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 100
 or octet_length(p_items::text)>1500000 then raise exception 'M3_STAGE_BOUND_REQUIRED';end if;
 select * into strict r from bootsy_planner_v2.ledger_frames where id=p_id for update;
 for x in select value from jsonb_array_elements(p_items) loop
  if nullif(x->>'key','') is null or x->>'kind' not in('PROJECTION','HISTORY') then raise exception 'M3_STAGE_ITEM_INVALID';end if;
  h=encode(sha256(convert_to(bootsy_planner_v2.canonical_json(x),'UTF8')),'hex');
  if exists(select from bootsy_planner_v2.ledger_stage where frame_id=p_id and item_key=x->>'key' and payload_digest=h) then continue;end if;
  if r.status<>'STAGING' then raise exception 'M3_FRAME_IMMUTABLE';end if;
  if x->>'kind'='PROJECTION' then
   d=x#>'{data,decision}';o=x#>'{data,ownerDecision}';
   perform bootsy_planner_v2.m3_validate_decision(d,false);
   perform bootsy_planner_v2.m3_validate_decision(o,true);
   if d->>'goalKey' is distinct from o->>'goalKey' or x->>'key' is distinct from '0:'||(d->>'projectionKey')
   or d->>'evaluatedAt' is distinct from r.metadata->>'capturedAt'
   then raise exception 'M3_OWNER_OR_FRAME_INVALID';end if;
  elsif x->>'key' is distinct from '1:'||(x#>>'{data,reference}')
   or x#>>'{data,satisfactionProof}' is distinct from 'false'
   or jsonb_typeof(x#>'{data,goalKeys}') is distinct from 'array'
   then raise exception 'M3_HISTORY_INVALID';
  end if;
  if exists(select from bootsy_planner_v2.ledger_stage where frame_id=p_id and item_key=x->>'key') then raise exception 'M3_STAGE_IDEMPOTENCY_CONFLICT';end if;
  insert into bootsy_planner_v2.ledger_stage values(p_id,x->>'key',x->>'kind',x,h);
 end loop;
 if (select count(*) from bootsy_planner_v2.ledger_stage where frame_id=p_id)>r.expected_count then raise exception 'M3_MANIFEST_OVERFLOW';end if;
 return jsonb_build_object('staged',(select count(*) from bootsy_planner_v2.ledger_stage where frame_id=p_id),'expected',r.expected_count);
end $f$;

create function public.qa_planner_v2_m3_seal(p_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r bootsy_planner_v2.ledger_frames;n bigint;h text;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 select * into strict r from bootsy_planner_v2.ledger_frames where id=p_id for update;
 select count(*),encode(sha256(convert_to(coalesce(string_agg(payload_digest,'' order by item_key collate "C"),''),'UTF8')),'hex') into n,h from bootsy_planner_v2.ledger_stage where frame_id=p_id;
 if n<>r.expected_count or h<>r.digest then raise exception 'M3_MANIFEST_INCOMPLETE_OR_ADULTERATED';end if;
 -- Every projection must have an independently evaluated canonical owner in this frame.
 if exists(select from bootsy_planner_v2.ledger_stage s where s.frame_id=p_id and s.kind='PROJECTION'
  and not exists(select from bootsy_planner_v2.ledger_stage o where o.frame_id=p_id and o.item_key='0:'||(s.payload#>>'{data,decision,goalKey}')
   and o.payload#>>'{data,decision,isObligation}'='true'
   and o.payload#>'{data,decision}'=s.payload#>'{data,ownerDecision}'))
 then raise exception 'M3_ORPHAN_OR_CONFLICTING_OWNER';end if;
 if exists(select from bootsy_planner_v2.ledger_stage s cross join lateral jsonb_array_elements_text(s.payload#>'{data,goalKeys}') k
  where s.frame_id=p_id and s.kind='HISTORY' and not exists(select from bootsy_planner_v2.ledger_stage o where o.frame_id=p_id and o.item_key='0:'||k))
 then raise exception 'M3_HISTORY_ORPHAN';end if;
 update bootsy_planner_v2.ledger_frames set status=case when status='STAGING' then 'SEALED' else status end where id=p_id;
 return jsonb_build_object('id',p_id,'sealed',true,'count',n);
end $f$;

create function public.qa_planner_v2_m3_step(p_id uuid,p_after text,p_limit integer default 50) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r bootsy_planner_v2.ledger_frames;s record;d jsonb;o jsonb;n integer:=0;c text;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 if p_limit is null or p_limit not between 1 and 100 then raise exception 'M3_STEP_BOUND_REQUIRED';end if;
 select * into strict r from bootsy_planner_v2.ledger_frames where id=p_id for update;
 if r.status='STAGING' then raise exception 'M3_SEAL_REQUIRED';end if;
 if p_after is distinct from r.cursor then
  if p_after collate "C"<r.cursor collate "C" then return jsonb_build_object('status','REPLAY','cursor',r.cursor,'processed',r.processed);end if;
  raise exception 'M3_CURSOR_CONFLICT';
 end if;
 if r.status='COMPLETE' then return jsonb_build_object('status','COMPLETE','cursor',r.cursor,'processed',r.processed);end if;
 c=r.cursor;
 for s in select * from bootsy_planner_v2.ledger_stage where frame_id=p_id and item_key>r.cursor collate "C" order by item_key collate "C" limit p_limit loop
  if s.kind='PROJECTION' then
   d=s.payload#>'{data,decision}';o=s.payload#>'{data,ownerDecision}';
   insert into bootsy_planner_v2.obligations(goal_key,entity_ref,goal,decision,frame_id,snapshot_at)
    values(o->>'goalKey',o->'entity',o->>'goal',o,p_id,r.captured_at)
   on conflict(goal_key) do update set decision=excluded.decision,frame_id=excluded.frame_id,snapshot_at=excluded.snapshot_at,revision=bootsy_planner_v2.obligations.revision+1
   where bootsy_planner_v2.obligations.snapshot_at<excluded.snapshot_at;
   insert into bootsy_planner_v2.ledger_evaluations values(p_id,d->>'projectionKey',d->>'goalKey',s.payload->'data') on conflict do nothing;
   insert into bootsy_planner_v2.ledger_projections values(d->>'projectionKey',d->>'goalKey',p_id,r.captured_at,d)
   on conflict(projection_key) do update set goal_key=excluded.goal_key,frame_id=excluded.frame_id,snapshot_at=excluded.snapshot_at,decision=excluded.decision
   where bootsy_planner_v2.ledger_projections.snapshot_at<excluded.snapshot_at;
  else
   insert into bootsy_planner_v2.ledger_history values(p_id,s.payload#>>'{data,reference}',s.payload->'data') on conflict do nothing;
  end if;
  n=n+1;c=s.item_key;
 end loop;
 update bootsy_planner_v2.ledger_frames set cursor=c,processed=processed+n,status=case when processed+n=expected_count then 'COMPLETE' else 'SEALED' end,
 completed_at=case when processed+n=expected_count then clock_timestamp() else null end where id=p_id returning * into r;
 if r.status='COMPLETE' then
  insert into bootsy_planner_v2.ledger_scope_exemptions(frame_id,goal_key,basis)
  select p_id,o.goal_key,'OUTSIDE_CURRENT_FRAME_UNIVERSE_NOT_SATISFACTION'
  from bootsy_planner_v2.obligations o where o.snapshot_at<=r.captured_at
  and not exists(select from bootsy_planner_v2.ledger_stage staged where staged.frame_id=p_id and staged.item_key='0:'||o.goal_key)
  on conflict do nothing;
 end if;
 return jsonb_build_object('id',p_id,'status',r.status,'cursor',r.cursor,'processed',r.processed,'batch',n);
end $f$;

create function public.qa_planner_v2_m3_consume(p_id uuid,p_limit integer default 100) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r bootsy_planner_v2.ledger_frames;e record;n integer:=0;
begin
 perform bootsy_planner_v2.m3_check_enabled();
 if p_limit is null or p_limit not between 1 and 100 then raise exception 'M3_EVENT_BOUND_REQUIRED';end if;
 -- Metadata-only lock. No lock on source transactions, finance, jobs or V1.
 perform pg_advisory_xact_lock(hashtextextended('PLANNER_V2_M3_SHADOW_CONSUMER',0));
 select * into strict r from bootsy_planner_v2.ledger_frames where id=p_id;
 if r.status<>'COMPLETE' then raise exception 'M3_BACKFILL_INCOMPLETE';end if;
 for e in select o.* from bootsy_planner_v2.outbox o
 join jsonb_array_elements(r.metadata->'frontier') f on f->>'key'=o.entity_key and (f->>'revision')::bigint>=o.entity_revision
 where not exists(select from bootsy_planner_v2.ledger_event_receipts x where x.event_id=o.event_id)
 order by o.entity_key collate "C",o.entity_revision limit p_limit loop
  insert into bootsy_planner_v2.ledger_event_receipts values(e.event_id,e.entity_key,e.entity_revision,p_id,clock_timestamp()) on conflict do nothing;
  n=n+1;
 end loop;
 return jsonb_build_object('consumed',n,'pending',(select count(*) from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.ledger_event_receipts x where x.event_id=o.event_id)),
 'frontierPending',(select count(*) from bootsy_planner_v2.outbox o join jsonb_array_elements(r.metadata->'frontier') f on f->>'key'=o.entity_key and (f->>'revision')::bigint>=o.entity_revision where not exists(select from bootsy_planner_v2.ledger_event_receipts x where x.event_id=o.event_id)));
end $f$;
create function public.qa_planner_v2_m3_pause(p_paused boolean) returns void
language sql security definer set search_path='' as $f$
 update bootsy_planner_v2.ledger_control set paused=p_paused
$f$;
do $grants$ declare r record;begin
 for r in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where (n.nspname='public' and p.proname like 'qa_planner_v2_m3_%') or (n.nspname='bootsy_planner_v2' and p.proname like 'm3_%') loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',r.sig);
 if r.sig::text like 'qa_planner_v2_m3_%' then execute format('grant execute on function %s to service_role',r.sig);end if;
 end loop;
end $grants$;

