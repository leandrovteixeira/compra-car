-- QA candidate only. No authority transition and no operational/financial guard is opened.
set local lock_timeout='2s';set local statement_timeout='8s';
-- Actual QA service_role has INSERT/SELECT here, while the existing invoker RPCs need these updates.
-- Keep row identity immutable and do not grant access to finance, catalog, or private schemas.
grant update(lease_token,lease_owner,lease_expires_at,state_version,etag,last_modified,
 last_successful_observed_at,last_attempt_at,consecutive_failures,last_failure_code)
 on public.watcher_source_state to service_role;
grant update(feed_url,definition,settings,config_version,updated_at)
 on public.watcher_sources to service_role;
-- Only the existing zero-provider intake lanes may bind factual leases under V2/drain epochs.
-- An unbound agent job still cannot acquire a V2 execution fence.
alter table bootsy_authority.execution_fences drop constraint execution_fences_authority_check;
alter table bootsy_authority.execution_fences add constraint execution_fences_authority_check check(
 authority='V1' or (execution_table in('watcher_schedule_jobs','watcher_source_state') and authority in('V2','DRAINING')));
do $drift$ declare r record;begin
 for r in select * from (values
 ('public.apply_catalog_mmvs(uuid,uuid,jsonb,text)','5e1f400d837a17f793b2276ebc4bb32a'),
 ('public.apply_catalog_mmv_model_year(uuid,uuid,jsonb,text)','f5ba23f6499bbddce17c27308f5fbd02'),
 ('public.watcher_claim_source(text,text,integer)','969a3e92cbf1beea3d431fa29c2ff3e4'),
 ('public.watcher_enqueue_schedule_job(text,timestamp with time zone)','9e2f49a7eef19019e512776377a0e890'),
 ('public.watcher_claim_schedule_job()','845bbbac8ebaf954e7bac61398d66c69'),
 ('public.s26_enqueue_model_year_handoffs()','1aa7ea05cef41a687e537c8089faafbd'),
 ('public.s26_complete_matching_mmv_handoffs()','967bb682c3a692258ebe8f82ae82a170'),
 ('public.qa_dispatch_fipe_my(text,uuid,boolean)','6674e2512f144d84d9ebb43973332fa3'),
 ('public.s27e_enqueue_approved_alias_finding()','3612ceeb907a019a1030d73879d1c107'),
 ('public.s27f_enqueue_source_validity_approved()','f427f3c1c5b48b7fc6d7d2a5414ee031'),
 ('public.qa_s28b_reassess_completed_job(uuid)','a92ed17fec4e8ffb3554ad7f2ce04306'),
 ('public.qa_s28e_tick(qa_execution_policy_revisions)','dec4fa03717132b0746740f7e39d7d4c'),
 ('public.qa_watcher_schedule_tick()','03e7e9200be302170b9d0de9ea0ad0a2'),
 ('bootsy_authority.assert_execution(text,uuid)','fed34197a582101bcba948e8a0797606'),
 ('bootsy_authority.guard_execution()','fa849ba64cd4063c9012ab9a515d603c'),
 ('bootsy_authority.guard_source_lease()','a46a535c91b95415a8248b9e4cd7df98'),
 ('public.watcher_finish_schedule_job(uuid,boolean,text)','2695e9e92f06b2e48c88393ddb126cec'),
 ('public.watcher_release_source(text,uuid,text)','4430638335781f68b6bd94b23c32c3a3')
 ) v(signature,hash) loop
 if md5(pg_get_functiondef(r.signature::regprocedure))<>r.hash then raise exception 'M43_FACT_ROOT_DRIFT: %',r.signature;end if;
 end loop;
end $drift$;
create table bootsy_authority.deferred_fact_producers(
 epoch bigint not null,signature text not null,source_key text not null,transaction_id bigint not null,
 reason text not null check(reason='V2_LEDGER_OWNS_EXECUTION'),created_at timestamptz not null default clock_timestamp(),
 primary key(epoch,signature,source_key,transaction_id));
alter table bootsy_authority.deferred_fact_producers enable row level security;
revoke all on bootsy_authority.deferred_fact_producers from public,anon,authenticated,service_role;
create function bootsy_authority.assert_facts() returns bigint
language plpgsql security definer set search_path='' as $f$
declare c bootsy_authority.control;h jsonb;a text;e text;
begin
 if current_setting('transaction_read_only')='on' then select * into strict c from bootsy_authority.control where singleton;
 else select * into strict c from bootsy_authority.control where singleton for share;end if;
 h:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 if not(h ?| array['x-bootsy-protocol','x-bootsy-authority','x-bootsy-epoch']) then
  h:='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}';
 end if;
 a:=h->>'x-bootsy-authority';e:=h->>'x-bootsy-epoch';
 if h->>'x-bootsy-protocol' is distinct from c.protocol or coalesce(a,'') not in('V1','V2','DRAINING')
  or e is null or e !~ '^[1-9][0-9]{0,15}$' then raise exception 'PLANNER_AUTHORITY_TOKEN_INVALID';end if;
 if a is distinct from c.authority or e::numeric is distinct from c.epoch::numeric then raise exception 'PLANNER_AUTHORITY_STALE';end if;
 return c.epoch;
end $f$;
revoke all on function bootsy_authority.assert_facts() from public,anon,authenticated,service_role;
create function public.qa_planner_fact_context() returns jsonb language plpgsql security definer set search_path='' as $f$
declare e bigint;begin
 e:=bootsy_authority.assert_facts();
 return (select jsonb_build_object('authority',authority,'epoch',e,'protocol',protocol,'executionAuthorized',false)
  from bootsy_authority.control where singleton);
end $f$;
revoke all on function public.qa_planner_fact_context() from public,anon;
grant execute on function public.qa_planner_fact_context() to authenticated,service_role;
create function public.qa_planner_defer_fact_producer(p_signature text,p_source text) returns void
language plpgsql security definer set search_path='' as $f$
declare e bigint;begin
 e:=bootsy_authority.assert_facts();
 if current_setting('role',true)='authenticated' and not exists(select from public.profiles
  where id=auth.uid() and lower(status::text)='active' and lower(role::text) in('admin','master'))
 then raise exception 'PLANNER_FACT_ADMIN_REQUIRED';end if;
 if p_signature not in('qa_dispatch_fipe_my','qa_s28b_reassess_completed_job',
 's26_enqueue_model_year_handoffs','s27e_enqueue_approved_alias_finding','s27f_enqueue_source_validity_approved')
 or length(coalesce(p_source,'')) not between 1 and 400 then raise exception 'PLANNER_FACT_DEFER_SCOPE_INVALID';end if;
 insert into bootsy_authority.deferred_fact_producers values(e,p_signature,p_source,txid_current(),'V2_LEDGER_OWNS_EXECUTION',clock_timestamp()) on conflict do nothing;
end $f$;
revoke all on function public.qa_planner_defer_fact_producer(text,text) from public,anon;
grant execute on function public.qa_planner_defer_fact_producer(text,text) to authenticated,service_role;
create or replace function bootsy_planner_v2.assert_metadata() returns bigint
language plpgsql security definer set search_path='' as $f$
declare e bigint;begin
 e:=bootsy_authority.assert_facts();
 if (select authority from bootsy_authority.control where singleton)='DRAINING' then raise exception 'SHADOW_AUTHORITY_DRAINING';end if;
 return e;
end $f$;
CREATE OR REPLACE FUNCTION public.qa_s28e_tick(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare w record; cfg jsonb; n timestamptz; slot timestamptz;
begin
 for w in select * from public.qa_s28e_windows where next_at<=now() for update loop
  cfg:=p.profiles#>array['agentSchedules',w.agent];
  if cfg is null or public.qa_s28_brand_policy_reason(p,w.brand,w.agent,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  n:=public.qa_s28e_next(now(),(cfg->>'frequency')::int,(cfg->>'hour')::int);
  slot:=n-make_interval(hours=>24/nullif((cfg->>'frequency')::int,0));
  update public.qa_s28e_windows set next_at=n,
    last_at=slot,scanned_at=now()
    where agent=w.agent and brand=w.brand;
 end loop;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.qa_watcher_schedule_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare c jsonb;v jsonb;n integer:=0;p public.qa_execution_policy_revisions;
begin
 perform pg_advisory_xact_lock(28301230);
 -- Reuse the Flight clock even when the agent Worker is unavailable. No job dispatch or AI here.
 if pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  perform public.qa_s28e_tick(p);
 end if;
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'='true' and c->>'admissionWindow' is not null then
  with added as(insert into public.watcher_schedule_jobs(source_id,window_utc)
   values('motor1-br-pilot',(c->>'admissionWindow')::timestamptz) on conflict(source_id,window_utc) do nothing returning id)
  select count(*) into n from added;
 end if;
 v:=public.qa_watcher_chain_health()||c||jsonb_build_object('status',case when c->>'allowed'='true' then 'ADMITTED' else c->>'status' end,'inserted',n,'aiCalls',0,'coverage','CURRENT_FEED_ONLY');
 insert into public.qa_watcher_scheduler_receipts(policy_version,status,receipt) values((c->>'policyVersion')::bigint,v->>'status',v);
 return v;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.watcher_claim_schedule_job()
 RETURNS SETOF watcher_schedule_jobs
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare c jsonb;v_id uuid;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'<>'true' or exists(select from public.agent_jobs where status='RUNNING')
 or exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
 select id into v_id from public.watcher_schedule_jobs where status='QUEUED' and source_id='motor1-br-pilot'
 order by window_utc,id limit 1 for update skip locked;
 if v_id is null then return;end if;
 return query update public.watcher_schedule_jobs set status='RUNNING',claimed_at=now() where id=v_id and status='QUEUED' returning *;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.watcher_claim_source(p_source_id text, p_owner text, p_ttl_seconds integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare s public.watcher_sources; st public.watcher_source_state; n timestamptz;
begin
 if not public.qa_s28_read_agent_control('WATCHER') then return null; end if;
 if not public.watcher_text_ok(p_owner,200) or p_ttl_seconds is null or p_ttl_seconds not between 1 and 300 then raise exception 'WATCHER_INVALID_LEASE'; end if;
 select * into strict s from public.watcher_sources where id=p_source_id for share;
 if s.definition->>'enabled'<>'true' then return null; end if;
 select * into strict st from public.watcher_source_state where source_id=p_source_id for update;
 n:=clock_timestamp();
 if st.lease_expires_at>n then return null; end if;
 update public.watcher_source_state set lease_token=gen_random_uuid(),lease_owner=p_owner,lease_expires_at=n+make_interval(secs=>p_ttl_seconds),
 consecutive_failures=consecutive_failures+case when st.lease_token is not null then 1 else 0 end,
 last_failure_code=case when st.lease_token is not null then 'LEASE_EXPIRED' else last_failure_code end
 where source_id=p_source_id returning * into st;
 return jsonb_build_object('source_id',s.id,'token',st.lease_token,'owner',st.lease_owner,'expires_at',st.lease_expires_at,'config_version',s.config_version,'state_version',st.state_version);
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.watcher_enqueue_schedule_job(p_source_id text, p_window_utc timestamp with time zone)
 RETURNS TABLE(job_id uuid, inserted boolean)
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare v_id uuid;
begin
 if p_source_id is distinct from 'motor1-br-pilot' or p_window_utc is null
  or not exists(select from public.qa_s28e_windows w where w.agent='WATCHER' and w.last_at=p_window_utc
   and w.scanned_at is not null and now()>=w.last_at and now()<w.last_at+interval '1 hour')
 then return;end if;
 if not public.qa_s28_read_agent_control('WATCHER') then return;end if;
 insert into public.watcher_schedule_jobs(source_id,window_utc) values(p_source_id,p_window_utc)
 on conflict(source_id,window_utc) do nothing returning id into v_id;
 if v_id is not null then return query select v_id,true;
 else return query select w.id,false from public.watcher_schedule_jobs w where w.source_id=p_source_id and w.window_utc=p_window_utc;end if;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.apply_catalog_mmvs(p_finding_id uuid, p_actor uuid, p_proposal jsonb, p_expected_fingerprint text)
 RETURNS SETOF catalog_mmvs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare
 auto_effect_kind text;
  f public.agent_findings;
  auto_job public.agent_jobs; auto_parent public.agent_runs; auto_policy public.qa_execution_policy_revisions;
  auto_mode boolean:=p_finding_id is null; auto_source jsonb; auto_variant jsonb;
  auto_effects jsonb:='[]'; auto_candidates jsonb:='[]'; auto_created int:=0; auto_reused int:=0;
  r public.agent_runs;
  decision text;
  item jsonb;
  reconciliation_item jsonb;
  observation jsonb;
  existing public.catalog_mmvs;
  v_market text;
  v_identity_key text;
  v_brand text;
  v_model text;
  v_version text;
  v_body text;
  v_powertrain text;
  v_propulsion text;
  v_displacement numeric;
  v_fipe_code text;
  v_source_kind text;
  v_source_url text;
  v_model_label text;
  v_reference_period text;
  v_model_year integer;
  v_confidence numeric;
  v_mapping_status text;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if p_finding_id is not null then perform public.qa_review_assert_active('FINDING',p_finding_id);end if;
  if p_actor is null then raise exception 'MMV_APPLY_NOT_ALLOWED'; end if;
  if auto_mode then
    if current_setting('role',true)<>'service_role' then raise exception 'MMV_AUTOMATIC_WORKER_REQUIRED'; end if;
    select * into strict auto_job from public.agent_jobs where id=(p_proposal->>'sourceJobId')::uuid for update;
    select * into strict auto_policy from public.qa_execution_policy_revisions order by version desc limit 1;
    if auto_job.job_type<>'MMV_DISCOVERY' or auto_job.status<>'RUNNING'
      or auto_job.brand<>'Ford' or auto_job.market<>'BR' or auto_job.created_by is distinct from p_actor
      or auto_job.input->>'provider' is distinct from 'classified-sources'
      or not public.qa_s28_job_start_allowed(auto_policy,auto_job)
      or not exists(select from public.profiles actor where actor.id=p_actor and lower(actor.status::text)='active' and lower(actor.role::text) in ('admin','master'))
      or auto_job.input->'canonicalProposal' is distinct from p_proposal
      or auto_job.input#>>'{s28Planner,evidenceVersion}' is distinct from p_expected_fingerprint
    then raise exception 'MMV_AUTOMATIC_JOB_NOT_ALLOWED'; end if;
    select * into strict auto_parent from public.agent_runs where id=(auto_job.input->>'classifiedBrandRunId')::uuid;
    select * into strict r from public.agent_runs where id=(auto_job.input->>'mmvHandoffRunId')::uuid;
    if auto_parent.agent_type<>'BRAND_CONNECTOR' or auto_parent.status<>'COMPLETED'
      or auto_parent.brand<>auto_job.brand or auto_parent.market<>auto_job.market
      or auto_parent.input->>'classificationRevision' is distinct from 'FORD_LITERAL_IDENTITY_V1'
      or auto_parent.input->>'classificationFingerprint' is distinct from p_expected_fingerprint
      or r.agent_type<>'MMV_DISCOVERY' or r.status<>'COMPLETED' or r.provider<>'classified-sources'
      or r.brand is distinct from auto_job.brand or r.market is distinct from auto_job.market
      or r.input->>'sourceBrandRunId' is distinct from auto_parent.id::text
      or p_proposal->>'action'<>'STAGE_MMV_IDENTITIES'
      or jsonb_typeof(p_proposal->'identities') is distinct from 'array'
      or jsonb_array_length(p_proposal->'identities')>50
    then raise exception 'MMV_AUTOMATIC_EVIDENCE_NOT_ALLOWED'; end if;
    if auto_job.input#>>'{mmvCanonicalReceipt,evidenceVersion}'=p_expected_fingerprint then
      return query select m.* from public.catalog_mmvs m where m.id in
        (select (e->>'mmvId')::uuid from jsonb_array_elements(auto_job.input#>'{mmvCanonicalReceipt,effects}') e);
      return;
    end if;
    select * into strict f from public.agent_findings where id=(auto_parent.input->>'sourceFindingId')::uuid;
    if not exists(select from public.agent_runs ar where ar.id=f.run_id and ar.agent_type='BRAND_CONNECTOR'
      and ar.status='COMPLETED' and ar.brand=auto_job.brand and ar.market=auto_job.market)
      then raise exception 'MMV_AUTOMATIC_PROVENANCE_REQUIRED'; end if;
    f.proposal:=p_proposal;
  else
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_finding_id::text, 19));
  select * into f from public.agent_findings where id = p_finding_id;
  if not found then raise exception 'MMV_FINDING_REQUIRED'; end if;
  select * into r from public.agent_runs where id = f.run_id;
  if not found then raise exception 'MMV_RUN_REQUIRED'; end if;
  select ar.decision into decision
  from public.agent_reviews ar
  where ar.finding_id = f.id
  order by ar.created_at desc, ar.id desc
  limit 1;
  if r.status <> 'COMPLETED'
    or r.agent_type <> 'MMV_DISCOVERY'
    or f.finding_type not in ('NEW_MODEL','NEW_VERSION')
    or decision is distinct from 'ACCEPT'
    or f.fingerprint is distinct from p_expected_fingerprint
    or f.proposal is distinct from p_proposal
    or f.proposal->>'action' is distinct from 'STAGE_MMV_IDENTITIES'
    or f.payload->>'reasonCode' not in ('NEW_MODEL','NEW_COMMERCIAL_VARIANT','SAME_LABEL_DISTINCT_POWERTRAIN')
    or jsonb_typeof(f.proposal->'identities') is distinct from 'array'
    or jsonb_array_length(f.proposal->'identities') not between 1 and 50
  then raise exception 'MMV_APPLY_NOT_ALLOWED'; end if;
  if exists (
    select 1
    from public.agent_findings newer
    join public.agent_runs newer_run on newer_run.id = newer.run_id
    where newer.id <> f.id
      and newer.subject_key is not distinct from f.subject_key
      and newer.created_at > f.created_at
      and newer_run.agent_type = 'MMV_DISCOVERY'
      and newer_run.status = 'COMPLETED'
  ) then raise exception 'MMV_STALE_PROPOSAL'; end if;
  end if;
  v_market := f.proposal->>'market';
  if v_market is distinct from r.market or v_market !~ '^[A-Z]{2}$' then
    raise exception 'MMV_APPLY_NOT_ALLOWED';
  end if;
  for item in select value from jsonb_array_elements(f.proposal->'identities')
  loop
    v_identity_key := item->>'identityKey';
    v_brand := item->>'brand';
    v_model := item->>'model';
    v_version := item->>'officialVersionLabel';
    v_body := nullif(btrim(item->>'bodyStyle'), '');
    v_powertrain := nullif(btrim(item->>'powertrainLabel'), '');
    v_propulsion := nullif(btrim(item->>'propulsion'), '');
    v_displacement := case when item->>'engineDisplacement' is null then null else (item->>'engineDisplacement')::numeric end;
    if coalesce(length(btrim(v_identity_key)), 0) not between 1 and 2000
      or coalesce(length(btrim(v_brand)), 0) not between 1 and 120
      or coalesce(length(btrim(v_model)), 0) not between 1 and 200
      or (v_version is not null and coalesce(length(btrim(v_version)), 0) not between 1 and 200)
      or (v_propulsion is not null and v_propulsion not in ('ICE','MHEV','HEV','PHEV','BEV'))
      or (v_displacement is not null and (v_displacement <= 0 or v_displacement > 20))
    then raise exception 'MMV_APPLY_INVALID_IDENTITY'; end if;
    if auto_mode then
      if v_brand<>'Ford' or v_market<>'BR' or v_version is null or v_body is not null
        or v_powertrain is not null or v_propulsion is not null or v_displacement is not null
        or v_identity_key is distinct from format('[%s,%s,%s,%s,null]',
          to_json('mmv-current:v2'::text)::text,to_json('ford'::text)::text,
          to_json(lower(btrim(regexp_replace(v_model,'[[:space:]]+',' ','g'))))::text,
          to_json(lower(btrim(regexp_replace(v_version,'[[:space:]]+',' ','g'))))::text)
      then raise exception 'MMV_AUTOMATIC_IDENTITY_INVALID'; end if;
      select s,v into auto_source,auto_variant
      from jsonb_array_elements(auto_parent.input->'classifiedSources') s
      cross join lateral jsonb_array_elements(s->'variants') v
      join public.agent_source_snapshots snap on snap.id=(s->>'snapshotId')::uuid
      where s->>'brand'='Ford' and s->>'status' in ('VERIFIED','AMBIGUOUS')
        and s->>'sourceType'='MODEL_PAGE' and snap.market='BR' and snap.brand='Ford'
        and snap.source_type='MODEL_PAGE' and s->>'url'=item->>'sourceUrl' and s->>'sha256'=item->>'sourceSha256'
        and s->>'snapshotId'=item->>'sourceSnapshotId'
        and s->>'url' like 'https://www.ford.com.br/%'
        and snap.source_url=s->>'url' and snap.content_sha256=s->>'sha256' and snap.http_status=200
        and v->>'model'=v_model and v->>'version'=v_version and v->>'evidence'=item->>'evidence'
        and v->'modelYear' is not distinct from item->'modelYear' limit 1;
      if auto_source is null then raise exception 'MMV_AUTOMATIC_LITERAL_PROOF_REQUIRED'; end if;
      select * into existing from public.catalog_mmvs where id=(select (x->>'id')::uuid
       from jsonb_array_elements(public.qa_canonical_identity_search(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version),'')->'matches')x
       where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS') limit 1) for update;
      if found then
        if false
          or (item->>'resolvedMmvId' is not null and existing.id::text<>item->>'resolvedMmvId')
          then raise exception 'MMV_IDENTITY_KEY_COLLISION'; end if;
        auto_reused:=auto_reused+1;auto_effect_kind:='REUSED';
      else
        if item->>'resolvedMmvId' is not null then raise exception 'MMV_CANONICAL_TARGET_STALE'; end if;
        existing:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version),f.id,p_actor);
        auto_created:=auto_created+1;auto_effect_kind:='CREATED';
      end if;
      auto_effects:=auto_effects||jsonb_build_array(jsonb_build_object('mmvId',existing.id,
        'effect',auto_effect_kind,
        'sourceUrl',item->>'sourceUrl','sourceSnapshotId',item->>'sourceSnapshotId'));
      if auto_variant->>'modelYear' is not null then
        auto_candidates:=auto_candidates||jsonb_build_array(jsonb_build_object('findingId',f.id,'runId',r.id,
          'candidate',jsonb_build_object('brand','Ford','model',v_model,'officialVersionLabel',v_version,
            'resolvedMmvId',existing.id,'modelYear',(auto_variant->>'modelYear')::integer,'confidence',1),
          'evidence',jsonb_build_array(jsonb_build_object('url',item->>'sourceUrl','title',v_model||' '||v_version,
            'excerpt',auto_variant->>'evidence','evidenceType','MODEL_PAGE','sourceKind','MANUFACTURER'))));
      end if;
      return next existing;
      continue;
    end if;
    existing:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version,
      'bodyStyle',v_body,'powertrain',v_powertrain,'propulsion',v_propulsion),f.id,p_actor);
    if existing.id is null then continue;end if;
    if jsonb_typeof(f.payload->'marketReconciliation') = 'array' then
      for reconciliation_item in
        select value from jsonb_array_elements(f.payload->'marketReconciliation')
        where v_version is not null and lower(btrim(value->>'manufacturerVersionLabel')) = lower(btrim(v_version))
      loop
        if jsonb_typeof(reconciliation_item->'observations') = 'array' then
          for observation in select value from jsonb_array_elements(reconciliation_item->'observations')
          loop
            v_fipe_code := observation->>'fipeCode';
            v_source_kind := observation->>'sourceKind';
            v_source_url := observation->>'sourceUrl';
            v_model_label := observation->>'modelLabel';
            v_reference_period := nullif(btrim(observation->>'referencePeriod'), '');
            v_model_year := case when observation->>'modelYear' is null then null else (observation->>'modelYear')::integer end;
            v_confidence := coalesce((observation->>'confidence')::numeric, 0);
            v_mapping_status := case when v_source_kind = 'FIPE' then 'CONFIRMED' else 'CANDIDATE' end;
            if v_fipe_code ~ '^[0-9]{6}-[0-9]$'
              and v_source_kind in ('FIPE','SECONDARY')
              and coalesce(length(btrim(v_source_url)),0) between 1 and 2048
              and coalesce(length(btrim(v_model_label)),0) between 1 and 300
              and v_confidence between 0 and 1
            then
              insert into public.catalog_mmv_fipe_mappings (
                mmv_id, fipe_code, fipe_model_label, model_year_hint,
                reference_period, source_kind, source_url, confidence, status,
                source_finding_id, reviewed_by, confirmed_at
              )
              values (
                existing.id, v_fipe_code, btrim(v_model_label), v_model_year,
                v_reference_period, v_source_kind, btrim(v_source_url), v_confidence,
                v_mapping_status, f.id,
                case when v_mapping_status = 'CONFIRMED' then p_actor else null end,
                case when v_mapping_status = 'CONFIRMED' then now() else null end
              )
              on conflict (mmv_id, fipe_code) do update
                set fipe_model_label = excluded.fipe_model_label,
                    model_year_hint = excluded.model_year_hint,
                    reference_period = excluded.reference_period,
                    source_kind = excluded.source_kind,
                    source_url = excluded.source_url,
                    confidence = greatest(public.catalog_mmv_fipe_mappings.confidence, excluded.confidence),
                    status = case when public.catalog_mmv_fipe_mappings.status = 'CONFIRMED' then 'CONFIRMED' else excluded.status end,
                    source_finding_id = excluded.source_finding_id,
                    reviewed_by = case when excluded.status = 'CONFIRMED' then p_actor else public.catalog_mmv_fipe_mappings.reviewed_by end,
                    confirmed_at = case when excluded.status = 'CONFIRMED' then coalesce(public.catalog_mmv_fipe_mappings.confirmed_at, now()) else public.catalog_mmv_fipe_mappings.confirmed_at end,
                    updated_at = now();
            end if;
          end loop;
        end if;
      end loop;
    end if;
    return next existing;
  end loop;
  if auto_mode then
    update public.agent_jobs set input=jsonb_set(input,'{mmvCanonicalReceipt}',jsonb_build_object(
      'evidenceVersion',p_expected_fingerprint,'effects',auto_effects,'created',auto_created,'reused',auto_reused,
      'sourceBrandRunId',auto_parent.id,'runId',r.id,'at',now())) where id=auto_job.id;
    update public.agent_runs set input=jsonb_set(input,'{classifiedCandidates}',auto_candidates),
      summary=summary||jsonb_build_object('canonicalCreated',auto_created,'canonicalReused',auto_reused,
        'canonicalApplied',true,'humanApprovals',0) where id=r.id;
  end if;
  return;
end;
end;$function$

;
CREATE OR REPLACE FUNCTION public.apply_catalog_mmv_model_year(p_finding_id uuid, p_actor uuid, p_proposal jsonb, p_expected_fingerprint text)
 RETURNS SETOF catalog_mmv_model_years
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare
  f public.agent_findings;
  r public.agent_runs;
  decision text;
  mmv public.catalog_mmvs;
  applied public.catalog_mmv_model_years;
  v_mmv_id uuid;
  v_model_year smallint;
  v_status text;
  v_confidence numeric;
  auto_mode boolean:=false; auto_job public.agent_jobs; auto_policy public.qa_execution_policy_revisions; auto_proof jsonb; auto_receipt jsonb;
begin
 perform public.qa_review_assert_active('FINDING',p_finding_id);
  if p_actor is null then raise exception 'PRODUCT_YEAR_APPLY_NOT_ALLOWED'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_finding_id::text, 21));

  select * into f from public.agent_findings where id = p_finding_id;
  if not found then raise exception 'PRODUCT_YEAR_FINDING_REQUIRED'; end if;
  select * into r from public.agent_runs where id = f.run_id;
  if not found then raise exception 'PRODUCT_YEAR_RUN_REQUIRED'; end if;
  select ar.decision into decision
  from public.agent_reviews ar
  where ar.finding_id = f.id
  order by ar.created_at desc, ar.id desc
  limit 1;

-- Added inside the existing canonical MY transaction; no review vote is inserted.
  auto_mode := false;
  if decision is null and r.brand='Ford' and r.market='BR' and r.provider='reused-evidence'
    and not exists(select from public.agent_reviews where finding_id=f.id) then
    select * into auto_job from public.agent_jobs where run_id=r.id and status='COMPLETED'
      and job_type='PRODUCT_YEAR' and input->>'provider'='reused-evidence'
      and input->>'mmvId'=f.proposal->>'mmvId' order by completed_at desc limit 1 for update;
    select * into auto_policy from public.qa_execution_policy_revisions order by version desc limit 1;
    if current_setting('role',true) is distinct from 'service_role' or auto_job.id is null
      or p_actor is distinct from auto_job.created_by
      or not exists(select from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master'))
      or auto_policy.paused or auto_policy.mode not in ('SUPERVISED','AUTONOMOUS')
      or public.qa_s28_brand_policy_reason(auto_policy,'Ford','PRODUCT_YEAR',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      or not public.qa_s28_agent_enabled(auto_policy.profiles,'PRODUCT_YEAR')
      or exists(select from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM'
        and c.source_ref=f.id::text and c.status in ('REJECTED','POSTPONED'))
      or f.fingerprint is distinct from p_expected_fingerprint or f.proposal is distinct from p_proposal
      or f.finding_type<>'NEW_PRODUCT_YEAR' or r.agent_type<>'PRODUCT_YEAR' or r.status<>'COMPLETED'
      or f.proposal->>'action'<>'STAGE_PRODUCT_YEAR'
    then raise exception 'PRODUCT_YEAR_AUTOMATIC_SCOPE_DENIED';end if;
    if auto_job.input#>>'{automaticCanonicalReceipt,method}'='OFFICIAL_LITERAL_MY_V1' then
      return query select y.* from public.catalog_mmv_model_years y
        where y.id::text=auto_job.input#>>'{automaticCanonicalReceipt,modelYearId}'
          and y.mmv_id::text=f.proposal->>'mmvId' and y.model_year::text=f.proposal->>'modelYear';
      if not found then raise exception 'PRODUCT_YEAR_AUTOMATIC_RECEIPT_INVALID';end if;
      return;
    end if;
    -- Require an unchanged scoped input, not merely a confidence or an URL year.
    if auto_job.input#>>'{s28Planner,evidenceVersion}' is distinct from
      (public.qa_s28b_stage_proposal('PRODUCT_YEAR','Ford',public.qa_s28b_fipe_proposal((f.proposal->>'mmvId')::uuid)->'target',null)->>'evidenceVersion')
    then raise exception 'PRODUCT_YEAR_AUTOMATIC_EVIDENCE_CHANGED';end if;
    select jsonb_build_object('sourceBrandRunId',br.id,'mmvRunId',mr.id,'snapshotId',snap.id,
      'url',s->>'url','sha256',s->>'sha256','excerpt',v->>'evidence','model',v->>'model',
      'version',v->>'version','modelYear',(v->>'modelYear')::int) into auto_proof
    from public.catalog_mmvs cm join public.agent_runs mr on mr.agent_type='MMV_DISCOVERY'
      and mr.status='COMPLETED' and mr.brand='Ford' and mr.market='BR'
      and mr.provider='classified-sources' and mr.summary->>'canonicalApplied'='true'
    join public.agent_runs br on br.id::text=mr.input->>'sourceBrandRunId'
      and br.agent_type='BRAND_CONNECTOR' and br.status='COMPLETED'
      and br.brand='Ford' and br.market='BR' and br.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
    cross join lateral jsonb_array_elements(br.input->'classifiedSources') s
    cross join lateral jsonb_array_elements(s->'variants') v
    join public.agent_source_snapshots snap on snap.id::text=s->>'snapshotId'
    where cm.id::text=f.proposal->>'mmvId' and cm.status='ACTIVE' and cm.market='BR' and cm.brand='Ford'
      and cm.model=f.subject->>'model' and cm.official_version_label=f.subject->>'officialVersionLabel'
      and v->>'model'=cm.model and v->>'version'=cm.official_version_label
      and v->>'modelYear'=f.proposal->>'modelYear' and v->>'modelYear'=f.subject->>'modelYear'
      and v->'yearObservations'=jsonb_build_array((v->>'modelYear')::int)
      and s->>'sourceType'='MODEL_PAGE' and s->>'status' in ('VERIFIED','AMBIGUOUS')
      and snap.http_status=200 and snap.source_type='MODEL_PAGE' and snap.brand='Ford' and snap.market='BR'
      and snap.content_sha256=s->>'sha256' and snap.source_url=s->>'url'
      and s->>'url' like 'https://www.ford.com.br/%'
      and exists(select from jsonb_array_elements(mr.input->'classifiedCandidates') cc
        where cc#>>'{candidate,resolvedMmvId}'=cm.id::text
          and cc#>>'{candidate,modelYear}'=v->>'modelYear'
          and cc#>>'{candidate,model}'=cm.model and cc#>>'{candidate,officialVersionLabel}'=cm.official_version_label)
      and exists(select from public.agent_evidence e where e.finding_id=f.id and e.source_url=s->>'url'
        and e.source_type='MODEL_PAGE' and e.excerpt=v->>'evidence')
    order by mr.completed_at desc limit 1;
    if auto_proof is null then raise exception 'PRODUCT_YEAR_AUTOMATIC_LITERAL_PROOF_REQUIRED';end if;
    auto_mode:=true;
  end if;

  if r.status <> 'COMPLETED'
    or r.agent_type <> 'PRODUCT_YEAR'
    or f.finding_type <> 'NEW_PRODUCT_YEAR'
    or (decision is distinct from 'ACCEPT' and not auto_mode)
    or f.fingerprint is distinct from p_expected_fingerprint
    or f.proposal is distinct from p_proposal
    or f.proposal->>'action' is distinct from 'STAGE_PRODUCT_YEAR'
  then raise exception 'PRODUCT_YEAR_APPLY_NOT_ALLOWED'; end if;

  if exists (
    select 1
    from public.agent_findings newer
    join public.agent_runs newer_run on newer_run.id = newer.run_id
    where newer.id <> f.id
      and newer.subject_key is not distinct from f.subject_key
      and newer.created_at > f.created_at
      and newer_run.agent_type = 'PRODUCT_YEAR'
      and newer_run.status = 'COMPLETED'
  ) then raise exception 'PRODUCT_YEAR_STALE_PROPOSAL'; end if;

  v_mmv_id := (f.proposal->>'mmvId')::uuid;
  v_model_year := (f.proposal->>'modelYear')::smallint;
  v_status := coalesce(nullif(btrim(f.proposal->>'status'), ''), 'ACTIVE');
  v_confidence := f.confidence;

  if v_model_year not between 2001 and 2100
    or v_status not in ('ACTIVE','LIKELY_ACTIVE','DISCONTINUED','UNKNOWN')
  then raise exception 'PRODUCT_YEAR_INVALID_PROPOSAL'; end if;

  select * into mmv
  from public.catalog_mmvs
  where id = v_mmv_id and market = r.market and status = 'ACTIVE';
  if not found then raise exception 'PRODUCT_YEAR_MMV_REQUIRED'; end if;
  perform 1 from public.catalog_mmvs where id=mmv.id for update;
  if v_model_year < public.qa_s28l_catalog_max(mmv.id) then
    raise exception 'PRODUCT_YEAR_HISTORY_ONLY';
  end if;
  if f.payload->>'source'='FIPE' or f.payload ? 'fipeCandidateId' or f.proposal ? 'fipeCode'
     or exists(select from public.agent_evidence ae where ae.finding_id=f.id and ae.source_type='FIPE') then
    if not public.qa_s28l_fipe_year_allowed(mmv.id,v_model_year) then raise exception 'FIPE_MY_HISTORY_ONLY';end if;
    if v_model_year=public.qa_s28l_catalog_max(mmv.id) then
      select * into applied from public.catalog_mmv_model_years y where y.mmv_id=mmv.id and y.model_year=v_model_year
        order by y.id limit 1;
      if not found then raise exception 'FIPE_MY_EXISTING_PRODUCT';end if;
      return next applied;
      return;
    end if;
  end if;

  select * into applied from public.catalog_mmv_model_years
    where mmv_id=mmv.id and model_year=v_model_year order by id limit 1 for update;
  if applied.id is null then
    insert into public.catalog_mmv_model_years(mmv_id,model_year,status,confidence,source_finding_id,last_confirmed_finding_id,created_by)
    values(mmv.id,v_model_year,v_status,v_confidence,f.id,f.id,p_actor)
    on conflict(mmv_id,model_year) do update set status=excluded.status,
      confidence=greatest(public.catalog_mmv_model_years.confidence,excluded.confidence),
      last_confirmed_finding_id=excluded.last_confirmed_finding_id,updated_at=now()
    returning * into applied;
  else
    update public.catalog_mmv_model_years set status=v_status,
      confidence=greatest(confidence,v_confidence),last_confirmed_finding_id=f.id,updated_at=now()
      where id=applied.id returning * into applied;
  end if;
  -- Existing identity must be unique; never choose between historical duplicates using PY.
  if (select count(*) from public.products p where
    public.qa_my_only_identity(p.brand,p.model,p.version,p.model_year)=
    public.qa_my_only_identity(mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year))>1
  then raise exception 'PRODUCT_YEAR_PRODUCT_IDENTITY_AMBIGUOUS';end if;
  update public.products p set mmv_id=mmv.id,updated_at=now()
    where p.mmv_id is null and public.qa_my_only_identity(p.brand,p.model,p.version,p.model_year)=
      public.qa_my_only_identity(mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year);
  insert into public.products(brand,model,version,model_year,is_active,is_public,mmv_id)
    select mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year,true,false,mmv.id
    where not exists(select from public.products p where
      public.qa_my_only_identity(p.brand,p.model,p.version,p.model_year)=
      public.qa_my_only_identity(mmv.brand,mmv.model,coalesce(mmv.official_version_label,''),v_model_year));

  if auto_mode then
    auto_receipt:=auto_proof||jsonb_build_object('method','OFFICIAL_LITERAL_MY_V1','findingId',f.id,
      'findingFingerprint',f.fingerprint,'jobId',auto_job.id,'modelYearId',applied.id,
      'productId',(select id from public.products where mmv_id=mmv.id and model_year=v_model_year order by id limit 1),
      'humanDecision',false,'initiatedBy',p_actor,'appliedAt',clock_timestamp());
    update public.agent_jobs set input=input||jsonb_build_object('automaticCanonicalReceipt',auto_receipt) where id=auto_job.id;
    update public.agent_runs set summary=summary||jsonb_build_object('automaticCanonicalReceipt',auto_receipt,'canonicalApplied',true) where id=r.id;
    insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
      values('s28d:my-canonical:'||f.id,'MODEL_YEAR_NEW','AGENT_PLATFORM',f.id::text,f.fingerprint,r.completed_at,'APPROVED')
      on conflict(scope_key) do nothing;
  else
  perform public.qa_s28b_reassess_completed_job(j.id)
  from public.agent_jobs j where j.run_id=f.run_id and j.status='COMPLETED'
    and j.input->>'mmvId'=mmv.id::text;
  end if;
  return next applied;
  return;
end;
end;$function$

;
CREATE OR REPLACE FUNCTION public.s26_complete_matching_mmv_handoffs()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

DECLARE
 b text; m text; v text;
BEGIN
 IF NEW.status<>'ACTIVE' THEN RETURN NEW; END IF;
 b:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(NEW.brand),
     '[^a-zA-Z0-9]+',' ','g')));
 m:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(NEW.model),
     '[^a-zA-Z0-9]+',' ','g')));
 v:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(NEW.official_version_label),
     '[^a-zA-Z0-9]+',' ','g')));
 IF b='vw' THEN b:='volkswagen'; END IF;
 UPDATE public.agent_handoff_tasks h
   SET status='COMPLETED',completed_at=now(),updated_at=now(),
       claim_owner=NULL,lease_until=NULL,last_error_code=NULL
 WHERE task_type='RESOLVE_MMV_IDENTITY'
   AND market=NEW.market AND brand_key=b AND model_key=m AND version_key=v
   AND status IN('QUEUED','BLOCKED','EXHAUSTED');
 RETURN NEW;
END;
end;$function$

;
CREATE OR REPLACE FUNCTION public.s26_enqueue_model_year_handoffs()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if;
 if public.qa_planner_fact_context()->>'authority'<>'V1' then
  perform public.qa_planner_defer_fact_producer('s26_enqueue_model_year_handoffs',coalesce(to_jsonb(new)->>'id',md5(to_jsonb(new)::text)));
  return new;
 end if; -- PLANNER_AUTHORITY_V1 entry fence

DECLARE
 f public.agent_findings;
 v_brand text; v_model text; v_version text;
 b text; m text; v text;
 sk text; tid uuid;
BEGIN
 IF NEW.status<>'COMPLETED' OR OLD.status='COMPLETED'
    OR NEW.agent_type<>'PRODUCT_YEAR' THEN RETURN NEW; END IF;
 FOR f IN SELECT * FROM public.agent_findings
     WHERE run_id=NEW.id AND finding_type='POSSIBLE_NEW_MMV'
       AND payload->>'reasonCode'='POSSIBLE_NEW_MMV'
       AND requires_review=true
 LOOP
   v_brand:=nullif(btrim(f.subject->>'brand'),'');
   v_model:=nullif(btrim(f.subject->>'model'),'');
   v_version:=nullif(btrim(f.subject->>'officialVersionLabel'),'');
   IF v_brand IS NULL OR v_model IS NULL OR v_version IS NULL OR
      length(v_brand)>120 OR length(v_model)>200 OR length(v_version)>200
   THEN CONTINUE; END IF;
   b:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(v_brand),
      '[^a-zA-Z0-9]+',' ','g')));
   m:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(v_model),
      '[^a-zA-Z0-9]+',' ','g')));
   v:=lower(btrim(pg_catalog.regexp_replace(public.unaccent(v_version),
      '[^a-zA-Z0-9]+',' ','g')));
   IF b='' OR m='' OR v='' THEN CONTINUE; END IF;
   IF b='vw' THEN b:='volkswagen'; END IF;
   sk:=pg_catalog.jsonb_build_array('RESOLVE_MMV_IDENTITY',NEW.market,b,m,v)::text;
   INSERT INTO public.agent_handoff_tasks(
     task_type,source_agent,target_agent,market,brand,model,version_label,
     brand_key,model_key,version_key,semantic_key,latest_finding_id,
     latest_fingerprint
   ) VALUES (
     'RESOLVE_MMV_IDENTITY','PRODUCT_YEAR','MMV_DISCOVERY',NEW.market,
     v_brand,v_model,v_version,b,m,v,sk,f.id,f.fingerprint
   )
   ON CONFLICT(semantic_key) DO UPDATE
     SET latest_finding_id=excluded.latest_finding_id,
         latest_fingerprint=excluded.latest_fingerprint,
         updated_at=now()
     WHERE public.agent_handoff_tasks.status NOT IN ('COMPLETED','CANCELLED')
   RETURNING id INTO tid;
   IF tid IS NULL THEN
     SELECT id INTO tid FROM public.agent_handoff_tasks WHERE semantic_key=sk;
   END IF;
   INSERT INTO public.agent_handoff_observations(
     task_id,source_finding_id,source_run_id,evidence_fingerprint,observed_at)
   VALUES(tid,f.id,NEW.id,f.fingerprint,f.created_at)
   ON CONFLICT(source_finding_id) DO NOTHING;
 END LOOP;
 RETURN NEW;
END;
end;$function$

;
CREATE OR REPLACE FUNCTION public.s27e_enqueue_approved_alias_finding()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if;
 if public.qa_planner_fact_context()->>'authority'<>'V1' then
  perform public.qa_planner_defer_fact_producer('s27e_enqueue_approved_alias_finding',coalesce(to_jsonb(new)->>'id',md5(to_jsonb(new)::text)));
  return new;
 end if; -- PLANNER_AUTHORITY_V1 entry fence

BEGIN
 IF NEW.finding_type='SPEC_ALIAS_AUTO_APPLY'
    AND NEW.proposal->>'sourceQuality'='CORROBORATED'
    AND NEW.payload->>'sourceQualityGate'='S27D_FORD_V1'
    AND NEW.subject->>'brand'='Ford'
    AND NEW.subject->>'productId' IS NOT NULL
    AND NEW.payload->>'sourceFusionRunId' IS NOT NULL
 THEN
   INSERT INTO public.agent_jobs(job_type,status,market,brand,input)
   VALUES('SPEC_INTELLIGENCE','QUEUED','BR','Ford',
     pg_catalog.jsonb_build_object('specApprovedAliasFindingId',NEW.id,
       'reason','APPROVED_SCOPED_ALIAS_VERIFIED_SOURCE'))
   ON CONFLICT DO NOTHING;
 END IF;
 RETURN NEW;
END;
end;$function$

;
CREATE OR REPLACE FUNCTION public.s27f_enqueue_source_validity_approved()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if;
 if public.qa_planner_fact_context()->>'authority'<>'V1' then
  perform public.qa_planner_defer_fact_producer('s27f_enqueue_source_validity_approved',coalesce(to_jsonb(new)->>'id',md5(to_jsonb(new)::text)));
  return new;
 end if; -- PLANNER_AUTHORITY_V1 entry fence

DECLARE v_run public.agent_runs;v_case public.agent_review_cases;
 v_product public.products;
BEGIN
 IF NEW.brand='Jeep' AND NEW.section_scope='OEM_HTML_SPECIFIC' THEN
   IF NEW.status='VERIFIED' AND (TG_OP='INSERT' OR OLD.status IS DISTINCT FROM 'VERIFIED') THEN
     PERFORM public.qa_s28b_reassess_completed_job(j.id) FROM public.agent_jobs j
       WHERE j.job_type='PRODUCT_YEAR' AND j.status='COMPLETED' AND j.input->>'mmvId'=NEW.mmv_id::text;
     PERFORM public.qa_s28_advance_fipe_batch(p) FROM public.qa_execution_policy_revisions p
       WHERE p.version=(SELECT max(version) FROM public.qa_execution_policy_revisions);
   END IF;
   RETURN NEW;
 END IF;
 IF NEW.status<>'VERIFIED' OR NEW.section_scope<>'EQUIPMENT_5_COL' OR
   NEW.market<>'BR' OR NEW.brand<>'Ford' OR
   (TG_OP='UPDATE' AND OLD.status='VERIFIED' AND
    OLD.checked_through_my=NEW.checked_through_my)
 THEN RETURN NEW;END IF;
 SELECT * INTO v_run FROM public.agent_runs WHERE id=NEW.source_run_id;
 SELECT * INTO v_case FROM public.agent_review_cases WHERE id=NEW.source_review_case_id;
 IF v_run.status IS DISTINCT FROM 'COMPLETED' OR
  v_run.run_mode IS DISTINCT FROM 'SOURCE_FUSION_REVIEW_ONLY' OR
  v_case.status IS DISTINCT FROM 'APPROVED' OR
  v_case.case_kind IS DISTINCT FROM 'SPEC_SOURCE_VALIDITY' OR
  v_case.source_ref IS DISTINCT FROM NEW.source_document_id::text
 THEN RETURN NEW;END IF;
 SELECT * INTO v_product FROM public.products
  WHERE id=(v_run.input->>'targetProductId')::integer AND mmv_id=NEW.mmv_id;
 IF v_product.id IS NULL OR v_product.model_year<NEW.valid_from_my OR
  v_product.model_year>NEW.checked_through_my
 THEN RETURN NEW;END IF;
 INSERT INTO public.agent_jobs(job_type,status,market,brand,input)
 VALUES('SPEC_INTELLIGENCE','QUEUED','BR','Ford',
  jsonb_build_object('specCarryoverFusionRunId',v_run.id,
   'specCarryoverProductId',v_product.id,
   'reason','VERIFIED_SOURCE_VALIDITY_CARRYOVER'))
 ON CONFLICT DO NOTHING;
 RETURN NEW;
END;
end;$function$

;
CREATE OR REPLACE FUNCTION public.qa_dispatch_fipe_my(p_brand text, p_mmv_id uuid DEFAULT NULL::uuid, p_allow_paid_my boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare v_target record; n_fipe integer:=0; n_my integer:=0; n_blocked integer:=0; e text;
begin
 if p_brand is null or length(btrim(p_brand)) not between 1 and 100 then
   raise exception 'FIPE_DISPATCH_BRAND_REQUIRED'; end if;
 if public.qa_planner_fact_context()->>'authority'<>'V1' then
  perform public.qa_planner_defer_fact_producer('qa_dispatch_fipe_my',p_brand||':'||coalesce(p_mmv_id::text,'BRAND'));
  return jsonb_build_object('fipeQueued',0,'myQueued',0,'materialized',false,'reason','V2_LEDGER_OWNS_EXECUTION');
 end if;
 for v_target in
   select catalog.id,catalog.brand,coalesce(public.qa_s28b_fipe_proposal(catalog.id)->>'eligibility',e.eligibility) as eligibility
   from public.catalog_mmvs catalog
   join public.agent_my_launch_eligibility e on e.mmv_id=catalog.id
   where catalog.market='BR' and catalog.status='ACTIVE'
    and lower(catalog.brand)=lower(btrim(p_brand))
    and (p_mmv_id is null or catalog.id=p_mmv_id)
   order by catalog.created_at,catalog.id limit 20
 loop
  if v_target.eligibility='HAS_CANONICAL_MY' then continue; end if;
  if v_target.eligibility='ELIGIBLE' and
     not exists(select 1 from public.agent_jobs j
        where j.job_type='FIPE_DISCOVERY'
          and j.status='COMPLETED'
          and j.input->>'mmvId'=v_target.id::text
          and j.completed_at>=coalesce((public.qa_s28b_fipe_proposal(v_target.id)->>'fipeWindow')::timestamptz,now()-interval '30 days'))
   then
    if not exists(select 1 from public.agent_jobs j
        where j.job_type='FIPE_DISCOVERY'
          and j.status in ('QUEUED','RUNNING')
          and j.input->>'mmvId'=v_target.id::text) then
      insert into public.agent_jobs(job_type,status,market,brand,input)
       values('FIPE_DISCOVERY','QUEUED','BR',v_target.brand,
         pg_catalog.jsonb_build_object('mmvId',v_target.id,'reason','MMV_CANONICAL_FIPE_FIRST'));
      n_fipe:=n_fipe+1;
    end if;
  elsif v_target.eligibility='ELIGIBLE' and p_allow_paid_my
     and not exists(select 1 from public.agent_jobs j
       where j.job_type='PRODUCT_YEAR' and j.status in ('QUEUED','RUNNING')
         and j.input->>'mmvId'=v_target.id::text)
  then
    insert into public.agent_jobs(job_type,status,market,brand,input)
     values('PRODUCT_YEAR','QUEUED','BR',v_target.brand,
       pg_catalog.jsonb_build_object('mmvId',v_target.id,'provider','openai',
         'reason','FIPE_UNAVAILABLE_MY_RESEARCH'));
    n_my:=n_my+1;
  else
    n_blocked:=n_blocked+1;
  end if;
 end loop;
 return pg_catalog.jsonb_build_object('fipeQueued',n_fipe,'myQueued',n_my,
   'blockedOrPending',n_blocked,'paidMyEnabled',p_allow_paid_my);
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION public.qa_s28b_reassess_completed_job(p_job uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_fact_context() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare j public.agent_jobs; m public.catalog_mmvs; p public.qa_execution_policy_revisions;
  next_stages jsonb:='[]'; pr record; receipt jsonb; stage text; decision text; actor uuid;
  proposal jsonb; dispatch jsonb; year_scope int; review_receipt jsonb; auto_f public.agent_findings;
begin
  select * into strict j from public.agent_jobs where id=p_job for update;
  if j.status<>'COMPLETED' or j.job_type not in ('PRODUCT_YEAR','FIPE_DISCOVERY','PRICE_INTELLIGENCE')
    or j.run_id is null then raise exception 'AGENT_COMPLETED_JOB_REQUIRED'; end if;
 if public.qa_planner_fact_context()->>'authority'<>'V1' then
  perform public.qa_planner_defer_fact_producer('qa_s28b_reassess_completed_job',p_job::text);
  return jsonb_build_array(jsonb_build_object('materialized',false,'reason','V2_LEDGER_OWNS_EXECUTION','jobId',p_job));
 end if;
  select * into strict m from public.catalog_mmvs where id=(j.input->>'mmvId')::uuid;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;

  if j.job_type='PRODUCT_YEAR' and j.brand='Ford' and j.input->>'provider'='reused-evidence'
    and not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
    and public.qa_s28_brand_policy_reason(p,'Ford','PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
    and public.qa_s28_agent_enabled(p.profiles,'PRODUCT_YEAR') and not (j.input ? 'automaticCanonicalReceipt') then
    for auto_f in select * from public.agent_findings where run_id=j.run_id and finding_type='NEW_PRODUCT_YEAR'
      and requires_review and public.qa_review_active('FINDING',agent_findings.id) and not exists(select from public.agent_reviews where finding_id=agent_findings.id) loop
      perform public.apply_catalog_mmv_model_year(auto_f.id,j.created_by,auto_f.proposal,auto_f.fingerprint);
    end loop;
  end if;
  if j.job_type='PRODUCT_YEAR' then
    select (f.subject->>'modelYear')::int,ar.decision,
      case when j.input#>>'{automaticCanonicalReceipt,method}'='OFFICIAL_LITERAL_MY_V1' then j.created_by else ar.reviewed_by end,
      jsonb_build_object('id',ar.id,'findingId',f.id,'decision',ar.decision)
      into year_scope,decision,actor,review_receipt
    from public.agent_findings f left join lateral (
      select ar0.id,ar0.decision,ar0.reviewed_by from public.agent_reviews ar0 where ar0.finding_id=f.id
      order by ar0.created_at desc,ar0.id desc limit 1
    ) ar on true where f.run_id=j.run_id and f.subject->>'mmvId'=m.id::text
    order by f.created_at desc,f.id desc limit 1;
  end if;
  if j.job_type='FIPE_DISCOVERY' then actor:=j.created_by; end if;
  if j.job_type='PRICE_INTELLIGENCE' then
    year_scope:=(j.input#>>'{frozenPrice,modelYear}')::int; actor:=j.created_by;
  end if;
  if decision in ('REJECT','DEFER') then
    next_stages:=jsonb_build_array(jsonb_build_object('mmvId',m.id,'modelYear',year_scope,
      'reason',case decision when 'REJECT' then 'UPSTREAM_REVIEW_REJECTED' else 'UPSTREAM_REVIEW_POSTPONED' end,
      'materialized',false));
  else
    for pr in select id,model_year from public.products where mmv_id=m.id and is_active
      and (j.job_type='FIPE_DISCOVERY' or model_year=year_scope) order by id loop
      foreach stage in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
        receipt:=public.qa_s28b_stage_proposal(stage,m.brand,jsonb_build_object(
          'mmvId',m.id,'model',m.model,'version',m.official_version_label,
          'productId',pr.id::text,'modelYear',pr.model_year),null);
        dispatch:=jsonb_build_object('outcome',case
          when not public.qa_s28_agent_enabled(p.profiles,stage) then 'AGENT_DISABLED'
          when p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') then 'OPERATIONAL_MODE_PAUSED'
          else 'ADMISSION_REQUIRED' end);
        if receipt->>'eligibility'='true' and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
          and public.qa_s28_agent_enabled(p.profiles,stage)
          and actor is not null and public.qa_s28_brand_policy_reason(p,m.brand,stage,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
          proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','brand',upper(m.brand),
            'state','READY','priority',p.profiles#>>array['brandPlanner','priorityByStage',stage],
            'reason','CANONICAL_MY_REVIEW_APPLIED','target',receipt->'target',
            'evidenceVersion',receipt->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,
            'idempotencyKey',encode(sha256(convert_to(jsonb_build_array(stage,receipt->'target',
              receipt->>'evidenceVersion')::text,'UTF8')),'hex')));
          dispatch:=public.qa_s28b_materialize_work(p.version,proposal,actor,false);
        end if;
        next_stages:=next_stages||jsonb_build_array(coalesce(receipt,'{}'::jsonb)||
          jsonb_build_object('agent',stage,'dispatch',dispatch));
      end loop;
    end loop;
    if next_stages='[]'::jsonb then next_stages:=jsonb_build_array(jsonb_build_object(
      'reason','CANONICAL_MY_REVIEW_REQUIRED','mmvId',m.id,'materialized',false)); end if;
  end if;
  if j.input#>'{s28Planner,downstream}' is distinct from next_stages then
    update public.agent_jobs set input=jsonb_set(input,'{s28Planner,downstream}',next_stages) where id=j.id;
  end if;
  if review_receipt->>'id' is not null and j.input#>'{s28Planner,reviewReceipt}' is distinct from review_receipt then
    update public.agent_jobs set input=jsonb_set(input,'{s28Planner,reviewReceipt}',review_receipt) where id=j.id;
  end if;
  return next_stages;
end ;
end;$function$

;
CREATE OR REPLACE FUNCTION bootsy_authority.assert_execution(p_table text, p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint; f bootsy_authority.execution_fences;
begin
  if p_table='agent_jobs' and exists(select from bootsy_planner_v2.job_bindings where job_id=p_id) then
   e:=bootsy_planner_v2.assert_operational();
   if not exists(select from bootsy_planner_v2.job_leases l join bootsy_planner_v2.job_bindings b on b.job_id=l.job_id
     join public.agent_jobs j on j.id=l.job_id where l.job_id=p_id and l.epoch=e and b.epoch=e and l.state='RUNNING'
     and j.status='RUNNING' and j.claimed_at=l.claimed_at and l.expires_at>clock_timestamp())
    then raise exception 'V2_EXACT_LEASE_REQUIRED';end if;
   return;
  end if;
  if p_table in('watcher_schedule_jobs','watcher_source_state') then e:=bootsy_authority.assert_facts();
  else e:=bootsy_authority.assert_current();end if;
  if p_id is null then raise exception 'PLANNER_AUTHORITY_EXECUTION_REQUIRED';end if;
  select * into f from bootsy_authority.execution_fences
    where execution_table=p_table and execution_id=p_id;
  if not found then
    -- Existing execution can be adopted only in its original V1/1 environment.
    -- After any epoch change adoption requires a separately certified operation.
    if e<>1 then raise exception 'PLANNER_AUTHORITY_ADOPTION_REQUIRED';end if;
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(p_table,p_id,'V1',e) on conflict do nothing;
    select * into strict f from bootsy_authority.execution_fences
      where execution_table=p_table and execution_id=p_id;
  end if;
  if f.epoch<>e then raise exception 'PLANNER_AUTHORITY_EXECUTION_STALE' using errcode='55000';end if;
end $function$

;
CREATE OR REPLACE FUNCTION bootsy_authority.guard_source_lease()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint;
begin
  if new.lease_token is null then return new;end if;
  if tg_op='INSERT' then
    e:=bootsy_authority.assert_facts();
  elsif new.lease_token is distinct from old.lease_token then
    e:=bootsy_authority.assert_facts();
  elsif new.lease_expires_at is distinct from old.lease_expires_at then
    perform bootsy_authority.assert_execution('watcher_source_state',new.lease_token);
    return new;
  else return new;end if;
  insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
    values('watcher_source_state',new.lease_token,(select authority from bootsy_authority.control where singleton),e) on conflict do nothing;
  perform bootsy_authority.assert_execution('watcher_source_state',new.lease_token);
  return new;
end $function$

;
CREATE OR REPLACE FUNCTION bootsy_authority.guard_execution()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint; active boolean;
begin
  if tg_table_name='agent_jobs' and exists(select from bootsy_planner_v2.job_bindings where job_id=new.id) then
   if tg_op='UPDATE' and bootsy_planner_v2.bound_settlement(old,new) then return new;end if;
   perform bootsy_planner_v2.assert_operational();return new;
  end if;
  if tg_op='INSERT' then
    if tg_table_name='watcher_schedule_jobs' then e:=bootsy_authority.assert_facts();
    else e:=bootsy_authority.assert_current();end if;
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(tg_table_name,new.id,(select authority from bootsy_authority.control where singleton),e) on conflict do nothing;
    perform bootsy_authority.assert_execution(tg_table_name,new.id);
  else
    if tg_table_name='agent_jobs' then
   if old.status='RUNNING' and new.status=old.status and old.input->>'provider'='flight-paid'
    and (to_jsonb(new)-array['input','updated_at'])=(to_jsonb(old)-array['input','updated_at'])
    and (new.input-'mmvFlight')=(old.input-'mmvFlight')
    and (not old.input ? 'mmvFlight' or old.input->'mmvFlight'=new.input->'mmvFlight')
    and jsonb_typeof(new.input->'mmvFlight')='object'
    and jsonb_typeof(new.input#>'{mmvFlight,diagnostic}')='object'
    and new.input#>>'{mmvFlight,diagnostic,clientRequestId}'=old.id::text
    and (new.input->'mmvFlight') ? 'receipt'
    and octet_length((new.input->'mmvFlight')::text)<=32768
    and exists(select from bootsy_authority.execution_fences f where f.execution_table='agent_jobs' and f.execution_id=old.id)
   then return new;end if;
  end if;
  active:= new.status in ('QUEUED','RUNNING','CLAIMED');
    if tg_table_name='agent_handoff_tasks' then
      active:=active or new.dispatch_enabled or new.claim_owner is distinct from old.claim_owner
        or new.lease_until is distinct from old.lease_until;
    elsif tg_table_name='agent_jobs' then
      active:=active or new.input is distinct from old.input;
    end if;
    -- Terminal settlement may finish an old execution; it grants no new work.
    if active then perform bootsy_authority.assert_execution(tg_table_name,new.id);end if;
  end if;
  return new;
end $function$

;
-- Intake is zero-provider source collection, not an agent-job dispatch lane.
alter table public.watcher_schedule_jobs add column attempts smallint not null default 0 check(attempts between 0 and 3);
create function public.qa_planner_recover_intake() returns integer
language plpgsql security definer set search_path='' as $f$
declare c jsonb;q record;n int:=0;begin
 c:=public.qa_planner_fact_context();
 for q in select j.id,j.attempts from public.watcher_schedule_jobs j
 join bootsy_authority.execution_fences f on f.execution_table='watcher_schedule_jobs' and f.execution_id=j.id
 where j.status='RUNNING' and j.claimed_at<clock_timestamp()-interval '10 minutes'
  and f.epoch=(c->>'epoch')::bigint and f.authority=c->>'authority'
  and not exists(select from public.watcher_source_state s where s.source_id=j.source_id and s.lease_expires_at>clock_timestamp())
 order by j.claimed_at,j.id limit 4 for update of j skip locked loop
 update public.watcher_schedule_jobs set status=case when q.attempts<3 then 'QUEUED' else 'FAILED' end,
  claimed_at=case when q.attempts<3 then null else claimed_at end,
  completed_at=case when q.attempts<3 then null else clock_timestamp() end,error_code='SOURCE_QUEUE_LEASE_EXPIRED'
 where id=q.id;
 n:=n+1;
 end loop;
 return n;
end $f$;
revoke all on function public.qa_planner_recover_intake() from public,anon,authenticated;
grant execute on function public.qa_planner_recover_intake() to service_role;
-- Completion of an already claimed source collection grants no fresh collection or agent work.
create function bootsy_authority.assert_intake_settlement(p_table text,p_id uuid) returns void
language plpgsql security definer set search_path='' as $f$
declare h jsonb:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;f bootsy_authority.execution_fences;
begin
 if p_table not in('watcher_schedule_jobs','watcher_source_state') or p_id is null then raise exception 'INTAKE_SETTLEMENT_SCOPE_INVALID';end if;
 if not(h ?| array['x-bootsy-protocol','x-bootsy-authority','x-bootsy-epoch']) then
 h:='{"x-bootsy-protocol":"PLANNER_AUTHORITY_V1","x-bootsy-authority":"V1","x-bootsy-epoch":"1"}';end if;
 select * into strict f from bootsy_authority.execution_fences where execution_table=p_table and execution_id=p_id;
 if h->>'x-bootsy-protocol' is distinct from 'PLANNER_AUTHORITY_V1' or h->>'x-bootsy-authority' is distinct from f.authority
  or h->>'x-bootsy-epoch' is distinct from f.epoch::text then raise exception 'INTAKE_SETTLEMENT_FENCE_REQUIRED';end if;
end $f$;
revoke all on function bootsy_authority.assert_intake_settlement(text,uuid) from public,anon,authenticated,service_role;
create function public.qa_planner_assert_intake_settlement(p_table text,p_id uuid) returns void
language plpgsql security definer set search_path='' as $f$
begin
 if current_setting('role',true)<>'service_role' then raise exception 'INTAKE_SETTLEMENT_SERVICE_REQUIRED';end if;
 perform bootsy_authority.assert_intake_settlement(p_table,p_id);
end $f$;
revoke all on function public.qa_planner_assert_intake_settlement(text,uuid) from public,anon,authenticated;
grant execute on function public.qa_planner_assert_intake_settlement(text,uuid) to service_role;
do $edit$ declare d text;begin
 d:=pg_get_functiondef('public.watcher_claim_schedule_job()'::regprocedure);
 if position('c:=public.qa_watcher_schedule_contract();' in d)=0 or position('status=''RUNNING'',claimed_at=now()' in d)=0 then raise exception 'M43_INTAKE_CLAIM_DRIFT';end if;
 d:=replace(d,'c:=public.qa_watcher_schedule_contract();','perform public.qa_planner_recover_intake(); c:=public.qa_watcher_schedule_contract();');
 d:=replace(d,'status=''RUNNING'',claimed_at=now()','status=''RUNNING'',claimed_at=now(),attempts=attempts+1');
 execute d;
end $edit$;
create or replace function public.qa_planner_api_pre_request() returns void
language plpgsql security definer set search_path='' as $f$
declare h jsonb:=coalesce(nullif(current_setting('request.headers',true),''),'{}')::jsonb;
 path text:=current_setting('request.path',true);method text:=current_setting('request.method',true);
 role_name text:=current_setting('role',true);e bigint;
begin
 if method in('GET','HEAD','OPTIONS') then return;end if;
 -- Existing settlement validators, plus exact source-intake settlement checks in their own RPCs.
 if role_name='service_role' and path in('/rpc/qa_s28_flight_checkpoint','/rpc/qa_s28_flight_finish',
 '/rpc/qa_agent_spend_close_job','/rpc/qa_agent_spend_settle_with_evidence',
 '/rpc/watcher_finish_schedule_job','/rpc/watcher_release_source') then return;end if;
 if role_name='service_role' and path in('/rpc/qa_planner_v2_shadow_acquire','/rpc/qa_planner_v2_shadow_step',
 '/rpc/qa_planner_v2_shadow_failure','/rpc/qa_planner_v2_m3_snapshot') then
  perform bootsy_planner_v2.assert_metadata();return;end if;
 if role_name in('authenticated','service_role') and (
  current_setting('transaction_read_only')='on' or path in(
'/products',
'/product_specs',
'/product_public_prices',
'/catalog_models',
'/catalog_mmvs',
'/catalog_mmv_model_years',
'/catalog_mmv_fipe_mappings',
'/brand_identities',
'/brand_identity_aliases',
'/agent_runs',
'/agent_findings',
'/agent_evidence',
'/agent_reviews',
'/agent_review_cases',
'/agent_decision_events',
'/agent_mmv_identity_reviews',
'/agent_operator_mmv_links',
'/agent_operator_spec_value_bindings',
'/agent_source_snapshots',
'/agent_source_change_events',
'/agent_spec_source_validity',
'/watcher_articles',
'/watcher_article_revisions',
'/watcher_feed_items',
'/watcher_candidates',
'/watcher_candidate_evidence',
'/watcher_hints',
'/watcher_intelligence_candidates',
'/watcher_intelligence_reviews',
'/rpc/qa_planner_fact_context',
'/rpc/qa_register_incremental_identity',
'/rpc/qa_canonical_identity_search',
'/rpc/qa_canonical_product_context',
'/rpc/qa_canonical_product_save',
'/rpc/qa_mmv_resolution_context',
'/rpc/qa_mmv_resolution_search',
'/rpc/qa_mmv_resolution_commit',
'/rpc/qa_planner_defer_fact_producer',
'/rpc/qa_planner_recover_intake',
'/rpc/apply_catalog_mmvs',
'/rpc/apply_catalog_mmv_model_year',
'/rpc/s26_decide_mmv_identity',
'/rpc/s26_decide_fipe_candidate',
'/rpc/qa_price_my_record',
'/rpc/publish_product_public_price',
'/rpc/create_and_publish_manual_price_batch',
'/rpc/qa_watcher_schedule_tick',
'/rpc/watcher_enqueue_schedule_job',
'/rpc/watcher_claim_schedule_job',
'/rpc/watcher_register_source',
'/rpc/watcher_claim_source',
'/rpc/watcher_persist_batch',
'/rpc/watcher_stage_candidate',
'/rpc/watcher_attach_evidence',
'/rpc/watcher_prepare_hint',
'/rpc/watcher_commit_intelligence',
'/rpc/watcher_review_intelligence'
 )) then
  perform bootsy_authority.assert_facts();
 else
  if h->>'x-bootsy-authority'='V2' then e:=bootsy_planner_v2.assert_operational();
  else e:=public.qa_planner_assert_v1();end if;
 end if;
 -- Producing executor outcomes still requires the exact active operational lease.
 if h ?| array['x-bootsy-job','x-bootsy-lease','x-bootsy-worker-boot','x-bootsy-worker-commit'] then
  if role_name<>'service_role' or coalesce(h->>'x-bootsy-job','') !~ '^[a-f0-9-]{36}$'
  then raise exception 'V2_SERVICE_EXECUTION_CONTEXT_REQUIRED';end if;
  perform bootsy_planner_v2.assert_api_lease((h->>'x-bootsy-job')::uuid);
 end if;
end $f$;
-- Re-certificate only the exact audited roots. No financial root is removed from fencing.
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
where signature in ('qa_s28e_tick(qa_execution_policy_revisions)','qa_watcher_schedule_tick()',
'watcher_claim_schedule_job()','watcher_claim_source(text,text,integer)',
'watcher_enqueue_schedule_job(text,timestamp with time zone)','apply_catalog_mmvs(uuid,uuid,jsonb,text)',
'apply_catalog_mmv_model_year(uuid,uuid,jsonb,text)','s26_complete_matching_mmv_handoffs()',
's26_enqueue_model_year_handoffs()','s27e_enqueue_approved_alias_finding()',
's27f_enqueue_source_validity_approved()','qa_dispatch_fipe_my(text,uuid,boolean)',
'qa_s28b_reassess_completed_job(uuid)','bootsy_authority.assert_execution(text,uuid)',
'bootsy_authority.guard_source_lease()','bootsy_authority.guard_execution()');
notify pgrst,'reload schema';
CREATE OR REPLACE FUNCTION public.watcher_finish_schedule_job(p_id uuid, p_success boolean, p_error_code text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_rows integer;
begin
 if p_id is null or p_success is null or (not p_success and (p_error_code is null or length(p_error_code)>80)) then
   raise exception 'WATCHER_SCHEDULE_INVALID_FINISH';
 end if;
 perform public.qa_planner_assert_intake_settlement('watcher_schedule_jobs',p_id);
 update public.watcher_schedule_jobs
 set status=case when p_success then 'COMPLETED' else 'FAILED' end,
 completed_at=now(),error_code=case when p_success then null else p_error_code end
 where id=p_id and status='RUNNING';
 get diagnostics v_rows=row_count;
 return v_rows=1;
end $function$

;
CREATE OR REPLACE FUNCTION public.watcher_release_source(p_source_id text, p_token uuid, p_failure_code text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare changed integer;
begin
 if p_failure_code is not null and p_failure_code not in ('PERSISTENCE_FAILED','UNAVAILABLE','TIMEOUT') then raise exception 'WATCHER_INVALID_FAILURE'; end if;
 perform public.qa_planner_assert_intake_settlement('watcher_source_state',p_token);
 update public.watcher_source_state set lease_token=null,lease_owner=null,lease_expires_at=null,state_version=state_version+1,
 consecutive_failures=case when p_failure_code is not null then consecutive_failures+1 else consecutive_failures end,
 last_failure_code=coalesce(p_failure_code,last_failure_code)
 where source_id=p_source_id and lease_token=p_token and lease_expires_at>clock_timestamp();
 get diagnostics changed=row_count;
 return changed=1;
end $function$

;
