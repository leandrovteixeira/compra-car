-- Authorized manual input is a fact; only the active ledger may materialize V2 work.
-- No authority switch, handoff activation, financial permission, or application validator change.
set local lock_timeout='2s';set local statement_timeout='8s';
do $guard$ declare r record;begin
 for r in select * from (values
 ('public.qa_request_fipe_investigation(bigint,text,uuid)','3280eb689e49b5eb72fe50450110a464'),
 ('public.qa_request_fipe_with_reference(bigint,text,uuid,text)','9a48dc9c731160b3730d83f7ae0f53b9'),
 ('public.qa_read_fipe_investigation(uuid,uuid)','6b7156d5ae098dd7b03425921b7eeb58'),
 ('public.qa_request_watcher_version_sources(uuid,jsonb,uuid)','1271c7c1b9df76d842e4e25668e75810'))v(signature,hash)
 loop if md5(pg_get_functiondef(r.signature::regprocedure))<>r.hash then raise exception 'M44_MANUAL_ROOT_DRIFT: %',r.signature;end if;end loop;
end $guard$;
create table bootsy_planner_v2.manual_intents(
 id uuid primary key default gen_random_uuid(), kind text not null check(kind in('FIPE','WATCHER_SOURCES')),
 semantic_key text not null, brand text not null, payload jsonb not null,
 created_by uuid not null, created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 bound_job_id uuid references public.agent_jobs(id), execution_links jsonb not null default '[]',
 bound_payload_digest text,
 compatibility_attempts integer not null default 0, compatibility_retry_at timestamptz not null default clock_timestamp(), compatibility_reason text,
 unique(kind,semantic_key));
alter table bootsy_planner_v2.manual_intents enable row level security;
revoke all on bootsy_planner_v2.manual_intents from public,anon,authenticated,service_role;

create function bootsy_planner_v2.store_manual_intent(k text,sk text,b text,input jsonb,actor uuid) returns uuid
language plpgsql security definer set search_path='' as $f$
declare old_row bootsy_planner_v2.manual_intents; result bootsy_planner_v2.manual_intents;ref jsonb;new_input jsonb;
begin
 perform public.qa_planner_fact_context();
 if not exists(select from public.profiles where id=actor and role='admin' and status='active') then raise exception 'MANUAL_ADMIN_REQUIRED';end if;
 perform pg_advisory_xact_lock(hashtextextended('m44-manual:'||k||':'||sk,0));
 select * into old_row from bootsy_planner_v2.manual_intents where kind=k and semantic_key=sk for update;
 new_input:=input;
 if old_row.id is not null and k='FIPE' then
  new_input:=input||jsonb_build_object('originalCode',old_row.payload->'originalCode','operatorOfficialReferences',
   (select coalesce(jsonb_agg(distinct v order by v),'[]') from jsonb_array_elements(
    coalesce(old_row.payload->'operatorOfficialReferences','[]')||coalesce(input->'operatorOfficialReferences','[]'))a(v)));
 end if;
 insert into bootsy_planner_v2.manual_intents(kind,semantic_key,brand,payload,created_by)
 values(k,sk,b,new_input,actor) on conflict(kind,semantic_key) do update set payload=excluded.payload,
  updated_at=case when manual_intents.payload is distinct from excluded.payload then clock_timestamp() else manual_intents.updated_at end,
  compatibility_attempts=case when manual_intents.payload is distinct from excluded.payload then 0 else manual_intents.compatibility_attempts end,
  compatibility_retry_at=case when manual_intents.payload is distinct from excluded.payload then clock_timestamp() else manual_intents.compatibility_retry_at end
 returning * into result;
 if old_row.id is null or old_row.payload is distinct from result.payload then
  ref:=jsonb_build_object('market','BR','brand',public.qa_s28f_key(b),'kind','SOURCE_OPPORTUNITY','id',result.id);
  perform bootsy_planner_v2.append_event(ref,'manual_intents',jsonb_build_object('id',result.id)::text,case when old_row.id is null then 'INSERT' else 'UPDATE' end,
   array['EVIDENCE'],old_row.payload,result.payload,encode(sha256(convert_to(result.payload::text,'UTF8')),'hex'),actor::text);
 end if;
 return result.id;
end $f$;
revoke all on function bootsy_planner_v2.store_manual_intent(text,text,text,jsonb,uuid) from public,anon,authenticated,service_role;

alter function public.qa_request_fipe_investigation(bigint,text,uuid) rename to m44_v1_request_fipe;
alter function public.qa_request_fipe_with_reference(bigint,text,uuid,text) rename to m44_v1_request_fipe_reference;
alter function public.qa_read_fipe_investigation(uuid,uuid) rename to m44_v1_read_fipe;
alter function public.qa_request_watcher_version_sources(uuid,jsonb,uuid) rename to m44_v1_request_watcher_sources;
revoke all on function public.m44_v1_request_fipe(bigint,text,uuid),public.m44_v1_request_fipe_reference(bigint,text,uuid,text),
 public.m44_v1_read_fipe(uuid,uuid),public.m44_v1_request_watcher_sources(uuid,jsonb,uuid) from public,anon,authenticated,service_role;

create function bootsy_planner_v2.request_manual_fipe(p_product bigint,p_code text,p_actor uuid,p_reference text) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare m public.catalog_mmvs;code text;v_intent_id uuid;input jsonb;r jsonb;
begin
 perform public.qa_planner_fact_context();
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active') then raise exception 'FIPE_ADMIN_REQUIRED';end if;
 if p_code is null or length(p_code)>32 or btrim(p_code)!~'^[0-9]{5,6}-[0-9]$' then raise exception 'FIPE_CODE_INVALID';end if;
 if p_reference is not null and length(btrim(p_reference)) not between 1 and 2000 then raise exception 'FIPE_REFERENCE_INVALID';end if;
 code:=lpad(split_part(btrim(p_code),'-',1),6,'0')||'-'||split_part(btrim(p_code),'-',2);
 select c.* into strict m from public.products p join public.catalog_mmvs c on c.id=p.mmv_id
  where p.id=p_product and p.is_active and c.market='BR' and c.status='ACTIVE';
 input:=jsonb_build_object('productId',p_product,'mmvId',m.id,'model',m.model,'version',m.official_version_label,
  'originalCode',p_code,'code',code,'operatorId',p_actor,'operatorOfficialReferences',case when p_reference is null then '[]'::jsonb else
   jsonb_build_array(jsonb_build_object('text',btrim(p_reference),'operatorId',p_actor,'sourceKind','OPERATOR_OFFICIAL_REFERENCE','verifiedByWorker',false)) end);
 v_intent_id:=bootsy_planner_v2.store_manual_intent('FIPE',m.id::text||':'||code,m.brand,input,p_actor);
 if (select authority from bootsy_authority.control where singleton for share)='V1' then
 begin
  if p_reference is null then r:=public.m44_v1_request_fipe(p_product,p_code,p_actor);
  else r:=public.m44_v1_request_fipe_reference(p_product,p_code,p_actor,p_reference);end if;
  update bootsy_planner_v2.manual_intents set bound_job_id=(r->>'jobId')::uuid,bound_payload_digest=encode(sha256(convert_to(payload::text,'UTF8')),'hex') where manual_intents.id=v_intent_id;
  return r||jsonb_build_object('requestId',v_intent_id);
 exception when others then
  update bootsy_planner_v2.manual_intents set compatibility_attempts=compatibility_attempts+1,
   compatibility_reason=case when sqlerrm ~ '^[A-Z][A-Z0-9_]{3,80}$' then sqlerrm else 'LEGACY_DELIVERY_INFRASTRUCTURE_FAILURE' end,
   compatibility_retry_at=clock_timestamp()+interval '5 minutes' where id=v_intent_id;
 end;
 end if;
 return jsonb_build_object('version','MANUAL_INTENT_V1','requestId',v_intent_id,'jobId',null,'status','INVESTIGATING','materialized',false);
end $f$;
revoke all on function bootsy_planner_v2.request_manual_fipe(bigint,text,uuid,text) from public,anon,authenticated,service_role;
create function public.qa_request_fipe_investigation(p_product bigint,p_code text,p_actor uuid) returns jsonb
language sql security definer set search_path='' as $f$ select bootsy_planner_v2.request_manual_fipe(p_product,p_code,p_actor,null) $f$;
create function public.qa_request_fipe_with_reference(p_product bigint,p_code text,p_actor uuid,p_reference text) returns jsonb
language sql security definer set search_path='' as $f$ select bootsy_planner_v2.request_manual_fipe(p_product,p_code,p_actor,p_reference) $f$;
create function public.qa_read_fipe_investigation(p_job uuid,p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare i bootsy_planner_v2.manual_intents;
begin
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active') then raise exception 'FIPE_ADMIN_REQUIRED';end if;
 select * into i from bootsy_planner_v2.manual_intents where id=p_job and kind='FIPE';
 if found then
  if i.bound_job_id is null then return jsonb_build_object('status','INVESTIGATING','outcome',null,'reason',coalesce(i.compatibility_reason,'LEDGER_RECONCILIATION_PENDING'),'retryAt',i.compatibility_retry_at);end if;
  return public.m44_v1_read_fipe(i.bound_job_id,p_actor);
 end if;
 return public.m44_v1_read_fipe(p_job,p_actor);
end $f$;

create function public.qa_request_watcher_version_sources(p_revision uuid,p_urls jsonb,p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare b text;m text;urls jsonb;scope text;v_intent_id uuid;r jsonb;
begin
 perform public.qa_planner_fact_context();
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active') then raise exception 'WATCHER_ADMIN_REQUIRED';end if;
 if jsonb_typeof(p_urls) is distinct from 'array' or jsonb_array_length(p_urls) not between 1 and 2 then raise exception 'WATCHER_SOURCES_INVALID';end if;
 select e->>'brand',e->>'model' into strict b,m from public.watcher_ai_revision_jobs w cross join lateral jsonb_array_elements(w.events)e
  where w.revision_id=p_revision and w.state='COMPLETED' and e->>'category'='NEW_VERSION' and e->>'market'='BR' order by e->>'brand',e->>'model' limit 1;
 select jsonb_agg(value order by value) into urls from(select distinct value from jsonb_array_elements_text(p_urls))u;
 if exists(select from jsonb_array_elements_text(urls)u where not exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
  where c.status='ACTIVE' and t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(b) and public.qa_official_version_source_allowed(c.source_entries,u)))
 then raise exception 'WATCHER_OFFICIAL_SOURCE_REQUIRED';end if;
 scope:=md5(jsonb_build_array(p_revision,b,urls)::text);
 v_intent_id:=bootsy_planner_v2.store_manual_intent('WATCHER_SOURCES',scope,b,jsonb_build_object('revisionId',p_revision,'sourceMonitorUrls',urls,'model',m,'officialSourceOperator',p_actor),p_actor);
 if (select authority from bootsy_authority.control where singleton for share)='V1' then
 begin
  r:=public.m44_v1_request_watcher_sources(p_revision,p_urls,p_actor);
  update bootsy_planner_v2.manual_intents set bound_job_id=(r->>'jobId')::uuid,bound_payload_digest=encode(sha256(convert_to(payload::text,'UTF8')),'hex') where manual_intents.id=v_intent_id;
  return r||jsonb_build_object('requestId',v_intent_id);
 exception when others then
  update bootsy_planner_v2.manual_intents set compatibility_attempts=compatibility_attempts+1,
   compatibility_reason=case when sqlerrm ~ '^[A-Z][A-Z0-9_]{3,80}$' then sqlerrm else 'LEGACY_DELIVERY_INFRASTRUCTURE_FAILURE' end,
   compatibility_retry_at=clock_timestamp()+interval '5 minutes' where id=v_intent_id;
 end;
 end if;
 return jsonb_build_object('version','MANUAL_INTENT_V1','requestId',v_intent_id,'jobId',null,'status','INVESTIGATING','materialized',false);
end $f$;
revoke all on function public.qa_request_fipe_investigation(bigint,text,uuid),public.qa_request_fipe_with_reference(bigint,text,uuid,text),
 public.qa_read_fipe_investigation(uuid,uuid),public.qa_request_watcher_version_sources(uuid,jsonb,uuid) from public,anon,authenticated;
grant execute on function public.qa_request_fipe_investigation(bigint,text,uuid),public.qa_request_fipe_with_reference(bigint,text,uuid,text),
 public.qa_read_fipe_investigation(uuid,uuid),public.qa_request_watcher_version_sources(uuid,jsonb,uuid) to service_role;

do $api$ declare d text;needle text;begin
 d:=pg_get_functiondef('public.qa_planner_api_pre_request()'::regprocedure);
 needle:='''/rpc/qa_register_incremental_identity'',';
 if position(needle in d)=0 then raise exception 'M44_MANUAL_API_DRIFT';end if;
 d:=replace(d,needle,needle||E'\n'||'''/rpc/qa_request_fipe_investigation'',''/rpc/qa_request_fipe_with_reference'',''/rpc/qa_read_fipe_investigation'',''/rpc/qa_request_watcher_version_sources'',');
 execute d;
end $api$;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure)) where signature in(
 'qa_request_fipe_investigation(bigint,text,uuid)','qa_request_fipe_with_reference(bigint,text,uuid,text)','qa_request_watcher_version_sources(uuid,jsonb,uuid)');
notify pgrst,'reload schema';

insert into bootsy_planner_v2.execution_contracts values('existing-fipe@MANUAL_INTENT_V1','PLANNER_EXECUTION_CONTRACT_V1',
 'WORKER','CANONICAL_MANUAL_FIPE_V1','ZERO_PROVIDER','SHARED_FIPE_COOLDOWN_OR_OPERATOR_REFERENCE');
create function public.qa_planner_v2_register_worker_m44(p_boot timestamptz,p_commit text,p_watcher boolean,p_contract text) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare r jsonb;begin
 if p_contract is distinct from 'PLANNER_EXECUTOR_M42A4_V1' then raise exception 'V2_EXECUTOR_VERSION_REQUIRED';end if;
 r:=public.qa_planner_v2_register_worker(p_boot,p_commit,p_watcher);
 update public.qa_runtime_worker_capabilities set capabilities=capabilities||'"PLANNER_JOB_V2_M42A4"'::jsonb
 where boot_at=p_boot and commit_sha=p_commit and not capabilities ? 'PLANNER_JOB_V2_M42A4';
 return r||jsonb_build_object('executorContract',p_contract);
end $f$;
revoke all on function public.qa_planner_v2_register_worker_m44(timestamptz,text,boolean,text) from public,anon,authenticated;
grant execute on function public.qa_planner_v2_register_worker_m44(timestamptz,text,boolean,text) to service_role;
create function bootsy_planner_v2.manual_intent_valid(i bootsy_planner_v2.manual_intents) returns boolean
language sql stable security definer set search_path='' as $f$
 select case when i.kind='FIPE' then exists(select from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
   where p.id::text=i.payload->>'productId' and p.is_active and m.id::text=i.payload->>'mmvId'
    and m.status='ACTIVE' and m.market='BR' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(i.brand)
    and i.payload->>'code' ~ '^[0-9]{6}-[0-9]$')
  when i.kind='WATCHER_SOURCES' then not exists(select from jsonb_array_elements_text(i.payload->'sourceMonitorUrls')u
   where not exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(i.brand)
    and public.qa_official_version_source_allowed(c.source_entries,u)))
  else false end and exists(select from public.profiles p where p.id=coalesce(i.payload->>'operatorId',i.payload->>'officialSourceOperator')::uuid and p.role='admin' and p.status='active')
$f$;
-- Source requests record their actor under the source-specific name.
create function bootsy_planner_v2.manual_source_context(j public.agent_jobs) returns jsonb
language plpgsql stable security definer set search_path='' as $f$
declare i bootsy_planner_v2.manual_intents;r jsonb:=j.input->'entityResearch';
begin
 select * into i from bootsy_planner_v2.manual_intents where id::text=r->>'id' and kind='WATCHER_SOURCES';
 if i.id is null or r->>'kind'<>'SOURCE_OPPORTUNITY' or r->>'goal'<>'RESOLVE_IDENTITY'
  or public.qa_s28f_key(j.brand) is distinct from public.qa_s28f_key(i.brand) or j.job_type<>'MMV_DISCOVERY'
  or not bootsy_planner_v2.manual_intent_valid(i) then return null;end if;
 return jsonb_build_object('request',r,'brand',i.brand,'model',i.payload->>'model','sourceUrls',i.payload->'sourceMonitorUrls','watcherModel',i.payload->>'model');
end $f$;
create function bootsy_planner_v2.build_manual_fipe(o bootsy_planner_v2.obligations,p public.qa_execution_policy_revisions) returns public.agent_jobs
language plpgsql security definer set search_path='' as $f$
declare i bootsy_planner_v2.manual_intents;j public.agent_jobs;
begin
 select * into strict i from bootsy_planner_v2.manual_intents where id::text=o.entity_ref->>'id' and kind='FIPE';
 if not bootsy_planner_v2.can_build_obligation(o,p) then raise exception 'V2_OBLIGATION_STALE_OR_NOT_READY';end if;
 if not public.qa_runtime_worker_ready('PLANNER_JOB_V2_M42A4') then raise exception 'V2_MANUAL_EXECUTOR_VERSION_REQUIRED';end if;
 if o.entity_ref->>'kind'<>'SOURCE_OPPORTUNITY' or o.goal<>'RESOLVE_IDENTITY' or not bootsy_planner_v2.manual_intent_valid(i)
  or public.qa_s28f_key(i.brand) is distinct from o.entity_ref->>'brand' then raise exception 'V2_MANUAL_CANONICAL_SCOPE_CHANGED';end if;
 j.id:=gen_random_uuid();j.status:='QUEUED';j.market:='BR';j.brand:=i.brand;j.job_type:='FIPE_DISCOVERY';
 j.created_by:=(i.payload->>'operatorId')::uuid;j.created_at:=clock_timestamp();j.updated_at:=j.created_at;
 j.input:=jsonb_build_object('provider','operator-fipe','revision',p.version,'mmvId',i.payload->>'mmvId','allowMyFallback',false,
  'executionContract','PLANNER_EXECUTION_CONTRACT_V1','manualIntentId',i.id,'maximumProviderCalls',0,'maximumUsd',0,
  'fipeInvestigation',jsonb_build_object('originalCode',i.payload->>'originalCode','code',i.payload->>'code','operatorId',j.created_by,
   'operatorOfficialReferences',i.payload->'operatorOfficialReferences'),
  's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','policyRevision',p.version,'actorId',j.created_by,'maximumProviderCalls',0,'maximumUsd',0,
   'target',jsonb_build_object('mmvId',i.payload->>'mmvId','model',i.payload->>'model','version',i.payload->>'version'),
   'evidenceVersion',o.decision->>'evidenceRevision','reason','OPERATOR_ASSISTED_FIPE_DISCOVERY'));
 return j;
end $f$;
revoke all on function bootsy_planner_v2.manual_intent_valid(bootsy_planner_v2.manual_intents),
 bootsy_planner_v2.manual_source_context(public.agent_jobs),
 bootsy_planner_v2.build_manual_fipe(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;

-- Compatibility delivery is inside the existing V1 operational Planner, never inside metadata/clock intake.
create function bootsy_planner_v2.resume_manual_v1(p public.qa_execution_policy_revisions) returns boolean
language plpgsql security definer set search_path='' as $f$
declare i bootsy_planner_v2.manual_intents;r jsonb;begin
 perform public.qa_planner_assert_v1();
 if p.paused or p.mode not in('SUPERVISED','AUTONOMOUS') or p.version<>(select max(version) from public.qa_execution_policy_revisions) then return false;end if;
 select * into i from bootsy_planner_v2.manual_intents where bound_job_id is null and compatibility_retry_at<=clock_timestamp()
  order by compatibility_retry_at,id limit 1 for update skip locked;
 if not found then return false;end if;
 begin
  if not bootsy_planner_v2.manual_intent_valid(i) then raise exception 'MANUAL_CANONICAL_OR_AUTHORIZATION_CHANGED';end if;
  if i.kind='FIPE' then
   if jsonb_array_length(i.payload->'operatorOfficialReferences')>0 then
    r:=public.m44_v1_request_fipe_reference((i.payload->>'productId')::bigint,i.payload->>'code',(i.payload->>'operatorId')::uuid,i.payload#>>'{operatorOfficialReferences,0,text}');
   else r:=public.m44_v1_request_fipe((i.payload->>'productId')::bigint,i.payload->>'code',(i.payload->>'operatorId')::uuid);end if;
  else r:=public.m44_v1_request_watcher_sources((i.payload->>'revisionId')::uuid,i.payload->'sourceMonitorUrls',(i.payload->>'officialSourceOperator')::uuid);end if;
  update bootsy_planner_v2.manual_intents set bound_job_id=(r->>'jobId')::uuid,bound_payload_digest=encode(sha256(convert_to(payload::text,'UTF8')),'hex'),compatibility_reason=null where id=i.id;
 exception when others then
  update bootsy_planner_v2.manual_intents set compatibility_attempts=compatibility_attempts+1,
   compatibility_retry_at=clock_timestamp()+case when compatibility_attempts>=2 then interval '6 hours' else interval '5 minutes' end,
   compatibility_reason=case when sqlerrm ~ '^[A-Z][A-Z0-9_]{3,80}$' then sqlerrm else 'LEGACY_DELIVERY_INFRASTRUCTURE_FAILURE' end where id=i.id;
 end;
 return true;
end $f$;
revoke all on function bootsy_planner_v2.resume_manual_v1(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;

do $compat$ declare d text;needle text;begin
 d:=pg_get_functiondef('public.qa_s28_paid_plan(public.qa_execution_policy_revisions)'::regprocedure);
 if md5(d)<>'e3fe434794f581dd5250f62a50f69c8c' then raise exception 'M44_MANUAL_V1_PLAN_DRIFT';end if;
 needle:='if public.qa_planner_assert_v1() is null then raise exception ''PLANNER_AUTHORITY_UNAVAILABLE'';end if;';
 if position(needle in d)=0 then raise exception 'M44_MANUAL_V1_FENCE_REQUIRED';end if;
 execute replace(d,needle,needle||E'\n'||' if bootsy_planner_v2.resume_manual_v1(p) then return;end if;');
end $compat$;

do $build$ declare d text;needle text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.build_execution_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)'::regprocedure);
 needle:='begin'||E'\n'||' select * into strict r from bootsy_planner_v2.execution_contracts';
 if position(needle in d)=0 then raise exception 'M44_MANUAL_BUILDER_DRIFT';end if;
 d:=replace(d,needle,'begin'||E'\n'||' if o.decision->>''capability''=''existing-fipe@MANUAL_INTENT_V1'' then return bootsy_planner_v2.build_manual_fipe(o,p);end if;'||E'\n'||
  ' select * into strict r from bootsy_planner_v2.execution_contracts');execute d;
 d:=pg_get_functiondef('bootsy_authority.entity_research_scope(public.agent_jobs)'::regprocedure);
 needle:='k:=r->>''kind'';i:=r->>''id'';g:=r->>''goal'';';
 if position(needle in d)=0 then raise exception 'M44_SOURCE_CONTEXT_DRIFT';end if;
 d:=replace(d,needle,needle||E'\n'||' if k=''SOURCE_OPPORTUNITY'' and exists(select from bootsy_planner_v2.manual_intents where id::text=i and kind=''WATCHER_SOURCES'') then return bootsy_planner_v2.manual_source_context(j);end if;');execute d;
 d:=pg_get_functiondef('public.qa_planner_v2_materialize(uuid,bigint)'::regprocedure);
 needle:=' insert into public.agent_jobs select j.*;';
 if position(needle in d)=0 then raise exception 'M44_MANUAL_BINDING_DRIFT';end if;
 d:=replace(d,needle,needle||E'\n'||' update bootsy_planner_v2.manual_intents set bound_job_id=j.id,
   bound_payload_digest=encode(sha256(convert_to(payload::text,''UTF8'')),''hex''),
   execution_links=execution_links||jsonb_build_array(jsonb_build_object(''jobId'',j.id,''epoch'',e,''payloadDigest'',encode(sha256(convert_to(payload::text,''UTF8'')),''hex'')))
   where o.entity_ref->>''kind''=''SOURCE_OPPORTUNITY'' and id::text=o.entity_ref->>''id'';');execute d;
 d:=pg_get_functiondef('public.qa_planner_v2_claim(timestamptz,text)'::regprocedure);
 needle:='where a.status=''QUEUED'' and v.epoch=e';
 if position(needle in d)=0 then raise exception 'M44_MANUAL_CLAIM_DRIFT';end if;
 d:=replace(d,needle,needle||' and (not exists(select from bootsy_planner_v2.manual_intents i where v.scope->>''kind''=''SOURCE_OPPORTUNITY'' and i.id::text=v.scope->>''id'')
  or exists(select from public.qa_runtime_worker_capabilities w where w.boot_at=p_boot and w.commit_sha=p_commit and w.disabled_at is null
   and w.last_seen_at>clock_timestamp()-interval ''2 minutes'' and w.capabilities ? ''PLANNER_JOB_V2_M42A4''))');execute d;
end $build$;

alter function public.qa_planner_v2_m3_snapshot() rename to m44_before_manual_snapshot;
revoke all on function public.m44_before_manual_snapshot() from public,anon,authenticated,service_role;
create function public.qa_planner_v2_m3_snapshot() returns jsonb language sql stable security definer set search_path='' as $f$
 with base as(select public.m44_before_manual_snapshot() b), intents as(
  select i.*,public.qa_s28f_key(i.brand) canonical_brand,bootsy_planner_v2.manual_intent_valid(i) valid,
   encode(sha256(convert_to(i.payload::text,'UTF8')),'hex') digest
  from bootsy_planner_v2.manual_intents i order by created_at,id limit 1001)
 select jsonb_set(b,'{snapshot,opportunities}',coalesce(b#>'{snapshot,opportunities}','[]')||coalesce((select jsonb_agg(
  jsonb_build_object('id',id,'brand',canonical_brand,'market','BR','manualKind',kind,'payload',payload,'canonicalValid',valid)) from intents),'[]'))
  ||jsonb_build_object('m44facts',jsonb_build_object('version','PLANNER_MANUAL_INTENTS_READ_V1','complete',(select count(*)<=1000 from intents),
   'workerReady',public.qa_runtime_worker_ready('PLANNER_JOB_V2_M42A4'),
   'intents',coalesce((select jsonb_agg(jsonb_build_object('id',id,'brand',canonical_brand,'kind',kind,'payloadDigest',digest,'canonicalValid',valid,
    'boundJobId',bound_job_id,'boundPayloadDigest',bound_payload_digest,
    'boundJobStatus',(select j.status from public.agent_jobs j where j.id=bound_job_id),
    'boundPaidSend',exists(select from public.qa_openai_send_decisions d where d.job_id=bound_job_id and d.result in('ALLOWED','COUNT_ALLOWED')),
    'boundUnknown',exists(select from public.agent_spend_reservations r where r.job_id=bound_job_id and r.status in('PENDING','UNKNOWN')))) from intents),'[]'))) from base
$f$;
revoke all on function public.qa_planner_v2_m3_snapshot() from public,anon,authenticated;
grant execute on function public.qa_planner_v2_m3_snapshot() to service_role;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure)) where signature in('qa_planner_v2_materialize(uuid,bigint)','qa_planner_v2_claim(timestamp with time zone,text)','qa_s28_paid_plan(qa_execution_policy_revisions)');
notify pgrst,'reload schema';
