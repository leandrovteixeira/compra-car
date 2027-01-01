-- QA Data API fencing. No authority transition; all current writers remain V1/epoch 1.
set local lock_timeout='2s';set local statement_timeout='8s';
-- Deterministic manufacturer evidence never creates a paid investigation.
do $drift$ begin if md5(pg_get_functiondef('bootsy_planner_v2.build_execution_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)'::regprocedure))<>'dcbfbed3663bb6fb64083c9575f2e2d0' then raise exception 'M42A1_BUILDER_DRIFT';end if;end $drift$;
CREATE OR REPLACE FUNCTION bootsy_planner_v2.build_execution_job(o bootsy_planner_v2.obligations, p qa_execution_policy_revisions)
 RETURNS agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs;r bootsy_planner_v2.execution_contracts;c jsonb;m uuid;model_label text;pid text;yr int;
begin
 select * into strict r from bootsy_planner_v2.execution_contracts where capability=o.decision->>'capability';
 if r.executor='HUMAN_REVIEW' then raise exception 'V2_ACTIONABLE_REVIEW_NOT_A_JOB';end if;
 if o.decision->>'state' is distinct from 'READY' or o.decision->>'isObligation' is distinct from 'true'
  or o.entity_ref is distinct from o.decision->'entity' or o.decision->>'policyVersion' is distinct from p.version::text
  or nullif(o.decision->>'factsRevision','') is null then raise exception 'V2_OBLIGATION_STALE_OR_NOT_READY';end if;
 j.id:=gen_random_uuid();j.status:='QUEUED';j.market:=o.entity_ref->>'market';j.brand:=o.entity_ref->>'brand';
 j.created_by:=p.actor_id;j.created_at:=clock_timestamp();j.updated_at:=j.created_at;
 if o.entity_ref->>'kind'='MMV' then m:=(o.entity_ref->>'id')::uuid;
 elsif o.entity_ref->>'kind'='PRODUCT' then
  select id::text,mmv_id,model_year into pid,m,yr from public.products
   where id::text=o.entity_ref->>'id' and is_active and public.qa_s28f_key(brand)=public.qa_s28f_key(j.brand);
 elsif o.entity_ref->>'kind'='MM' then
  select model into model_label from public.catalog_models where id=(o.entity_ref->>'id')::uuid
   and status='ACTIVE' and market=j.market and public.qa_s28f_key(brand)=public.qa_s28f_key(j.brand);
 end if;
 if m is not null and not exists(select from public.catalog_mmvs where id=m and status='ACTIVE'
  and market=j.market and public.qa_s28f_key(brand)=public.qa_s28f_key(j.brand)) then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
 if r.builder='CANONICAL_FIPE_V1' then
  if m is null or o.goal<>'FIPE' then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
  c:=public.qa_s28b_fipe_proposal(m);
  if c->>'reviewBlocked' is distinct from 'false' or c->>'eligibility' is distinct from 'ELIGIBLE' then raise exception 'V2_FIPE_CANONICAL_READINESS_REQUIRED';end if;
  j.job_type:='FIPE_DISCOVERY';
  j.input:=jsonb_build_object('mmvId',m,'allowMyFallback',false,'reason','MMV_CANONICAL_FIPE_FIRST',
   'maximumProviderCalls',0,'maximumUsd',0,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
   'target',c->'target','policyRevision',p.version,'actorId',p.actor_id,'attempts',1,'evidenceVersion',c->>'evidenceVersion',
   'scopeKey',md5('s28b:BR:FIPE_DISCOVERY:'||m::text||':'||(c->>'evidenceVersion'))));
 else
  if r.builder='EXACT_CANONICAL_PRODUCT_V1' and o.goal='SPEC_RESEARCH' then
   if pid is null and m is not null then
    select min(pr.id)::text into pid from public.products pr join public.catalog_mmv_model_years y
     on y.mmv_id=pr.mmv_id and y.model_year=pr.model_year and y.status='ACTIVE'
     where pr.is_active and pr.mmv_id=m having count(*)=1;
   end if;
   if pid is null then raise exception 'V2_EXACT_PRODUCT_BINDING_REQUIRED';end if;
   j.job_type:='SPEC_INTELLIGENCE';
   j.input:=jsonb_build_object('provider','entity-source-research','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
    'evidenceRevision',o.decision->>'evidenceRevision','entityResearch',jsonb_build_object('version','ENTITY_SOURCE_RESEARCH_V1','kind','PRODUCT','id',pid,'goal','SPEC_RESEARCH'));
   if bootsy_authority.entity_research_scope(j) is null then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
   return j;
  end if;
  -- Unknown evidence never becomes a paid request just because a builder exists.
  if nullif(o.decision->>'evidenceRevision','') is null or o.decision->>'evidenceRevision' in ('UNMAPPED','HISTORICAL_REFERENCE_ONLY')
   then raise exception 'V2_SOURCE_EVIDENCE_BINDING_REQUIRED';end if;
  if r.builder='OFFICIAL_IDENTITY_CARD_V1' then
   if o.goal not in ('DISCOVER_MODELS','DISCOVER_MMVS') or o.entity_ref->>'kind' not in ('BRAND','MM')
    or (o.entity_ref->>'kind'='MM' and model_label is null) then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
   j.job_type:='BRAND_CONNECTOR';
   select x into c from public.qa_s28j_candidates(j.job_type,j.brand) x
    where o.entity_ref->>'kind'='BRAND' or upper(x#>>'{option,model}')=upper(model_label) order by x->>'snapshotId',x->>'scope' limit 1;
  elsif r.builder='OFFICIAL_MODEL_YEAR_V1' then
   if o.goal<>'MY' or m is null then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
   j.job_type:='PRODUCT_YEAR';
   select x into c from public.qa_s28j_candidates(j.job_type,j.brand) x where x->>'mmvId'=m::text
    and (yr is null or x#>>'{option,year}'=yr::text) order by x->>'snapshotId',x->>'scope' limit 1;
  else
   if pid is null and m is not null then
    select min(pr.id)::text into pid from public.products pr join public.catalog_mmv_model_years y
     on y.mmv_id=pr.mmv_id and y.model_year=pr.model_year and y.status='ACTIVE'
     where pr.is_active and pr.mmv_id=m having count(*)=1;
   end if;
   if pid is null then raise exception 'V2_EXACT_PRODUCT_BINDING_REQUIRED';end if;
   j.job_type:=case when o.goal in ('PRICE','PRICE_RESEARCH') then 'PRICE_INTELLIGENCE'
    when o.goal in ('SPEC','SPEC_RESEARCH') then 'SPEC_INTELLIGENCE' end;
   if j.job_type is null then raise exception 'V2_CANONICAL_SCOPE_INVALID';end if;
   c:=public.qa_s28i_candidate(j.job_type,j.brand,pid);
  end if;
  if c->'deterministicQuote' is not null and c->'deterministicQuote'<>'null'::jsonb then raise exception 'V2_DETERMINISTIC_REVIEW_EVIDENCE_READY';end if;
  if c is null or c->>'blocker' is not null or c->>'hash' !~ '^[a-f0-9]{64}$' or nullif(c->>'scope','') is null
   or nullif(c->>'wire','') is null or (c->>'usd')::numeric<=0 then raise exception 'V2_VERIFIED_EXECUTION_EVIDENCE_REQUIRED';end if;
  if c->>'hash'<>encode(sha256(convert_to(c->>'wire','UTF8')),'hex') then raise exception 'V2_REQUEST_INTEGRITY_REQUIRED';end if;
  -- Certificate binds semantic evidence to this exact canonical owner, not a brand-wide observation.
  if not exists(select from bootsy_planner_v2.ledger_evaluations e cross join lateral jsonb_array_elements(e.payload->'evidence') v
   where e.frame_id=o.frame_id and e.projection_key=o.goal_key and v->>'entityKey'=bootsy_planner_v2.canonical_json(jsonb_build_array(o.entity_ref->>'market',o.entity_ref->>'brand',o.entity_ref->>'kind',o.entity_ref->>'id'))
    and v->>'version'='PLANNER_EVIDENCE_V1' and v->>'authority'='OFFICIAL'
    and v->>'verdict'='VERIFIED' and v->>'semanticRevision'=o.decision->>'evidenceRevision'
    and v->>'validatedFactsRevision'=o.decision->>'factsRevision'
    and v->>'snapshotDigest' in (
     select ss.content_sha256 from public.agent_source_snapshots ss where ss.id::text=c->>'snapshotId'
     union select c#>>'{panel,content_sha256}'
     union select x->>'fingerprint' from jsonb_array_elements(coalesce((((c->>'wire')::jsonb->>'input')::jsonb)->'officialSources','[]')) x
    )) then raise exception 'V2_SOURCE_EVIDENCE_BINDING_REQUIRED';end if;
  j.input:=(c-'wire'-'panel'-'deterministicQuote')||jsonb_build_object('provider','flight-paid','revision',p.version,
   'executionContract',r.version,'maximumProviderCalls',1);
 end if;
 return j;
end $function$
;
do $guard$ begin
 if not exists(select from bootsy_authority.control where authority='V1' and epoch=1)
 or exists(select from pg_db_role_setting where array_to_string(setconfig,',') ilike '%pgrst.db_pre_request%')
 then raise exception 'M42A1_REQUEST_HOOK_REQUIRES_REVIEW';end if;
end $guard$;

create function bootsy_planner_v2.assert_api_lease(p_job uuid) returns void
language plpgsql security definer set search_path='' as $f$
declare h jsonb:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;l bootsy_planner_v2.job_leases;e bigint;
begin
 e:=bootsy_planner_v2.assert_operational();
 select * into strict l from bootsy_planner_v2.job_leases where job_id=p_job;
 if h->>'x-bootsy-job' is distinct from p_job::text or h->>'x-bootsy-lease' is distinct from l.token::text
 or h->>'x-bootsy-worker-commit' is distinct from l.worker_commit
 or nullif(h->>'x-bootsy-worker-boot','')::timestamptz is distinct from l.worker_boot
 or l.epoch<>e or l.expires_at<=clock_timestamp() or l.state<>'RUNNING'
 then raise exception 'V2_EXACT_REQUEST_LEASE_REQUIRED' using errcode='55000';end if;
 perform bootsy_authority.assert_execution('agent_jobs',p_job);
end $f$;
revoke all on function bootsy_planner_v2.assert_api_lease(uuid) from public,anon,authenticated,service_role;

create function public.qa_planner_api_pre_request() returns void
language plpgsql security definer set search_path='' as $f$
declare h jsonb:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 path text:=current_setting('request.path',true);method text:=current_setting('request.method',true);
 role_name text:=current_setting('role',true);e bigint;
begin
 if method in ('GET','HEAD','OPTIONS') then return;end if;
 -- These service-only commands settle existing evidence and grant no new execution.
 -- Their original scope, usage, integrity and no-replay validators remain mandatory.
 if role_name='service_role' and path in (
  '/rpc/qa_s28_flight_checkpoint','/rpc/qa_s28_flight_finish',
  '/rpc/qa_agent_spend_close_job','/rpc/qa_agent_spend_settle_with_evidence') then return;end if;
 if h->>'x-bootsy-authority'='V2' then e:=bootsy_planner_v2.assert_operational();
 else e:=public.qa_planner_assert_v1();end if;
 if h ?| array['x-bootsy-job','x-bootsy-lease','x-bootsy-worker-boot','x-bootsy-worker-commit'] then
  if role_name<>'service_role' or coalesce(h->>'x-bootsy-job','') !~ '^[a-f0-9-]{36}$'
   then raise exception 'V2_SERVICE_EXECUTION_CONTEXT_REQUIRED';end if;
  perform bootsy_planner_v2.assert_api_lease((h->>'x-bootsy-job')::uuid);
 end if;
end $f$;
revoke all on function public.qa_planner_api_pre_request() from public;
grant execute on function public.qa_planner_api_pre_request() to anon,authenticated,service_role;
alter role authenticator set pgrst.db_pre_request='public.qa_planner_api_pre_request';
notify pgrst,'reload config';
