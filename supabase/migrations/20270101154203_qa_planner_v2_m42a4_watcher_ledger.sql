-- Five bounded source-opportunity scopes; no new queue, Planner, Worker, or financial path.
set local lock_timeout='2s';set local statement_timeout='8s';
insert into bootsy_planner_v2.execution_contracts values('existing-watcher@WATCHER_FLIGHT_V1','PLANNER_EXECUTION_CONTRACT_V1',
 'WORKER','EXISTING_WATCHER_FLIGHT_V1','PREFLIGHT_REQUIRED','NEW_SOURCE_REVISION_OR_GLOBAL_BUDGET');

create function bootsy_planner_v2.watcher_scopes() returns table(id uuid,brand text,candidate jsonb)
language sql stable security definer set search_path='' as $f$
 with p as(select * from public.qa_execution_policy_revisions order by version desc limit 1),
 brands as(select key b from p cross join lateral jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true')
 select md5('WATCHER_FLIGHT_V1:'||b)::uuid,b,c.candidate from brands left join lateral(
  select public.qa_watcher_flight_candidate(r.id,b) candidate
  from (select r.* from public.watcher_article_revisions r join public.watcher_feed_items i on i.current_revision_id=r.id
    where i.source_id='motor1-br-pilot'
    and r.evidence_fingerprint=public.qa_watcher_payload_fingerprint(r.item_payload)
    and length(left(concat_ws(E'\n',r.item_payload->>'title',r.item_payload->>'excerpt'),1000))>=15
    and public.qa_watcher_brand_literal(b,left(concat_ws(E'\n',r.item_payload->>'title',r.item_payload->>'excerpt'),1000))
    -- One request covers all literal enabled brands; a stable owner prevents duplicate sends.
    and b=(select min(key) from p cross join lateral jsonb_each(p.profiles->'brandControls')
      where value->>'enabled'='true' and public.qa_watcher_brand_literal(key,left(concat_ws(E'\n',r.item_payload->>'title',r.item_payload->>'excerpt'),1000)))
    and not exists(select from public.watcher_ai_revision_jobs a where a.revision_id=r.id and a.state in('COMPLETED','FAILED'))
    and not exists(select from public.agent_jobs j where j.job_type='WATCHER' and j.input->>'watcherRevisionId'=r.id::text and j.status='COMPLETED')
    order by r.first_observed_at,r.id limit 1)r
 )c on true
$f$;
revoke all on function bootsy_planner_v2.watcher_scopes() from public,anon,authenticated,service_role;

create function bootsy_planner_v2.build_watcher_job(o bootsy_planner_v2.obligations,p public.qa_execution_policy_revisions) returns public.agent_jobs
language plpgsql security definer set search_path='' as $f$
declare j public.agent_jobs;c jsonb;begin
 if not bootsy_planner_v2.can_build_obligation(o,p) or o.goal<>'RESOLVE_IDENTITY' or o.entity_ref->>'kind'<>'SOURCE_OPPORTUNITY'
  or not public.qa_s28_read_agent_control('WATCHER') then raise exception 'V2_WATCHER_POLICY_OR_SCOPE_CHANGED';end if;
 if not public.qa_runtime_worker_ready('PLANNER_JOB_V2_M42A4') or not public.qa_runtime_worker_ready('WATCHER_FLIGHT_V1')
 then raise exception 'V2_WATCHER_EXECUTOR_VERSION_REQUIRED';end if;
 select s.candidate into c from bootsy_planner_v2.watcher_scopes()s where s.id::text=o.entity_ref->>'id' and s.brand=o.entity_ref->>'brand';
 if c is null or o.decision->>'evidenceRevision' is distinct from 'WATCHER:'||(c->>'sourceFingerprint')
  or c->>'hash' is distinct from encode(sha256(convert_to(c->>'wire','UTF8')),'hex') or (c->>'usd')::numeric not between 0.000001 and 0.005
 then raise exception 'V2_WATCHER_SOURCE_CHANGED';end if;
 if exists(select from public.agent_jobs old where old.job_type='WATCHER' and old.input->>'watcherRevisionId'=c->>'revisionId'
  and old.status in('QUEUED','RUNNING') and not exists(select from bootsy_planner_v2.job_bindings b join bootsy_authority.control control
   on control.singleton and b.epoch=control.epoch and control.authority='V2' where b.job_id=old.id and b.obligation_id=o.id
    and b.work_key=o.decision->>'workKey' and b.facts_revision=o.decision->>'factsRevision'))
 then raise exception 'V2_WATCHER_PREVIOUS_EXECUTION_RECONCILIATION_REQUIRED';end if;
 j.id:=gen_random_uuid();j.status:='QUEUED';j.market:='BR';j.brand:=o.entity_ref->>'brand';j.created_by:=p.actor_id;
 j.job_type:='WATCHER';j.created_at:=clock_timestamp();j.updated_at:=j.created_at;
 j.input:=jsonb_build_object('provider','flight-paid','revision',p.version,'executionContract','PLANNER_EXECUTION_CONTRACT_V1',
  'watcherRevisionId',c->>'revisionId','sourceFingerprint',c->>'sourceFingerprint','scope',c->>'scope','hash',c->>'hash','usd',c->'usd',
  'maximumProviderCalls',1,'origin','FLIGHT_CONTROL_WATCHER','s28Planner',jsonb_build_object('priority','P1',
   'scopeKey',md5(concat('WATCHER:',c->>'revisionId',':',p.version,':',o.decision->>'workKey'))));
 return j;
end $f$;
revoke all on function bootsy_planner_v2.build_watcher_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;

do $link$ declare d text;needle text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.build_execution_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)'::regprocedure);
 needle:='begin'||E'\n';
 if position(needle in d)=0 or position('existing-fipe@MANUAL_INTENT_V1' in d)=0 then raise exception 'M44_WATCHER_BUILDER_DRIFT';end if;
 d:=overlay(d placing needle||' if o.decision->>''capability''=''existing-watcher@WATCHER_FLIGHT_V1'' then return bootsy_planner_v2.build_watcher_job(o,p);end if;'||E'\n' from position(needle in d) for length(needle));execute d;
 d:=pg_get_functiondef('bootsy_planner_v2.inspect_one_execution_evidence()'::regprocedure);
 needle:='and a.decision->>''financialClass''=''PREFLIGHT_REQUIRED''';
 if position(needle in d)=0 then raise exception 'M44_WATCHER_INSPECTOR_DRIFT';end if;
 execute replace(d,needle,needle||' and r.capability<>''existing-watcher@WATCHER_FLIGHT_V1''');
 d:=pg_get_functiondef('public.qa_planner_v2_claim(timestamptz,text)'::regprocedure);
 needle:='where a.status=''QUEUED'' and v.epoch=e';
 if position(needle in d)=0 then raise exception 'M44_WATCHER_CLAIM_DRIFT';end if;
 execute replace(d,needle,needle||' and (v.capability<>''existing-watcher@WATCHER_FLIGHT_V1'' or exists(
  select from public.qa_runtime_worker_capabilities w where w.boot_at=p_boot and w.commit_sha=p_commit and w.disabled_at is null
   and w.last_seen_at>clock_timestamp()-interval ''2 minutes'' and w.capabilities ? ''WATCHER_FLIGHT_V1'' and w.capabilities ? ''PLANNER_JOB_V2_M42A4''))');
 d:=pg_get_functiondef('public.qa_planner_v2_materialize(uuid,bigint)'::regprocedure);
 needle:=' insert into public.agent_jobs select j.*;';
 if position(needle in d)=0 then raise exception 'M44_WATCHER_STATE_BINDING_DRIFT';end if;
 execute replace(d,needle,needle||E'\n'||' if j.job_type=''WATCHER'' then
  insert into public.qa_watcher_flight_state(revision_id,policy_version,brand,state,reason,recovery,job_id,details)
   values((j.input->>''watcherRevisionId'')::uuid,p.version,j.brand,''QUEUED'',''LEDGER_V2_ADMITTED'',''EXISTING_GLOBAL_FLIGHT_PREFLIGHT'',j.id,
    jsonb_build_object(''requestHash'',j.input->>''hash'',''maximumUsd'',j.input->''usd'',''attempts'',next_attempt,''workerCapability'',''WATCHER_FLIGHT_V1''))
  on conflict(revision_id) do update set policy_version=excluded.policy_version,brand=excluded.brand,state=excluded.state,
    reason=excluded.reason,recovery=excluded.recovery,job_id=excluded.job_id,details=excluded.details,checked_at=clock_timestamp();
 end if;');
end $link$;

alter function public.qa_planner_v2_m3_snapshot() rename to m44_before_watcher_snapshot;
revoke all on function public.m44_before_watcher_snapshot() from public,anon,authenticated,service_role;
create function public.qa_planner_v2_m3_snapshot() returns jsonb language sql stable security definer set search_path='' as $f$
 with base as(select public.m44_before_watcher_snapshot() b),scopes as materialized(select * from bootsy_planner_v2.watcher_scopes())
 select jsonb_set(b,'{snapshot,opportunities}',coalesce(b#>'{snapshot,opportunities}','[]')||coalesce((select jsonb_agg(jsonb_build_object(
  'id',id,'brand',brand,'market','BR','watcherScope',true,'revisionId',candidate->>'revisionId','sourceFingerprint',candidate->>'sourceFingerprint','requestHash',candidate->>'hash')) from scopes),'[]'))
 ||jsonb_build_object('m44watcher',jsonb_build_object('version','WATCHER_LEDGER_SOURCE_V1','complete',true,
  'enabled',public.qa_s28_read_agent_control('WATCHER'),'schedule',public.qa_watcher_schedule_contract(),
  'workerReady',public.qa_runtime_worker_ready('PLANNER_JOB_V2_M42A4') and public.qa_runtime_worker_ready('WATCHER_FLIGHT_V1'),
  'scopes',coalesce((select jsonb_agg(jsonb_build_object('id',id,'brand',brand,'revisionId',candidate->>'revisionId',
   'sourceFingerprint',candidate->>'sourceFingerprint','requestHash',candidate->>'hash','maximumUsd',candidate->'usd',
   'previousJobId',(select j.id from public.agent_jobs j where j.job_type='WATCHER' and j.input->>'watcherRevisionId'=candidate->>'revisionId'
    and not exists(select from bootsy_planner_v2.job_bindings x where x.job_id=j.id) order by j.created_at desc limit 1))) from scopes),'[]'))) from base
$f$;
revoke all on function public.qa_planner_v2_m3_snapshot() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_snapshot() to service_role;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure)) where signature in(
 'qa_planner_v2_materialize(uuid,bigint)','qa_planner_v2_claim(timestamp with time zone,text)');
notify pgrst,'reload schema';
