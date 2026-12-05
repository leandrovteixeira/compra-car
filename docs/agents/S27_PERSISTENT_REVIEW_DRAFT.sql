-- REVIEW ONLY. No remote application. All execution defaults OFF.
create schema s27_review_private;
revoke all on schema s27_review_private from public,anon,authenticated;
create table s27_review_private.execution_gate (
  id boolean primary key default true check(id), enabled boolean not null default false
);
insert into s27_review_private.execution_gate values(true,false);
create table s27_review_private.source_seals(
  run_id uuid primary key references public.agent_runs(id),
  bundle_hash text not null, sealed_at timestamptz not null default now()
);
alter table s27_review_private.execution_gate enable row level security;
alter table s27_review_private.source_seals enable row level security;
revoke all on all tables in schema s27_review_private from public,anon,authenticated;

create function s27_review_private.require_enabled() returns void
language plpgsql security definer set search_path='' as $$
begin
  if not exists(select 1 from s27_review_private.execution_gate where id and enabled)
  then raise exception 'S27_EXECUTION_DISABLED'; end if;
end $$;

create function s27_review_private.require_actor() returns uuid
language plpgsql security definer set search_path='' as $$
declare actor uuid;
begin
  perform s27_review_private.require_enabled();
  actor:=auth.uid();
  -- PostgREST sets these from the verified, original Auth bearer, never a p_actor argument.
  if actor is null or auth.jwt()->>'role' is distinct from 'authenticated'
    or auth.jwt()->>'session_id' is null
    or not exists(select 1 from auth.sessions where id=(auth.jwt()->>'session_id')::uuid and user_id=actor)
  then raise exception 'S27_AUTHENTICATED_SESSION_REQUIRED'; end if;
  perform public.s27_require_review_actor(actor);
  return actor;
end $$;

create function s27_review_private.run_hash(source uuid) returns text
language sql stable set search_path='' as $$
 select encode(sha256(convert_to(jsonb_build_object(
   'run',(select to_jsonb(r) from public.agent_runs r where id=source),
   'findings',(select jsonb_agg(to_jsonb(f) order by f.id) from public.agent_findings f where run_id=source),
   'evidence',(select jsonb_agg(to_jsonb(e) order by e.id) from public.agent_evidence e
     join public.agent_findings f on f.id=e.finding_id where f.run_id=source)
 )::text,'UTF8')),'hex')
$$;

create function s27_review_private.snapshot_hash(source uuid) returns text
language sql stable set search_path='' as $$
 select encode(sha256(convert_to(jsonb_build_object(
   'finding',to_jsonb(f),
   'evidence',(select jsonb_agg(to_jsonb(e) order by e.id) from public.agent_evidence e where finding_id=f.id)
 )::text,'UTF8')),'hex') from public.agent_findings f where id=source
$$;

create function s27_review_private.assert_source(source uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r public.agent_runs;
begin
  select * into r from public.agent_runs where id=source for share;
  if not found or r.agent_type<>'MMV_DISCOVERY' or r.status<>'COMPLETED'
    or r.market is distinct from 'BR' or r.brand is distinct from 'Jeep'
    or r.provider is distinct from 'configurator-browser-worker'
    or r.run_mode is distinct from 'VERIFIED_COMPASS_SERVER_IMPORT'
    or coalesce(r.input->>'captureSha256','') !~ '^[a-f0-9]{64}$'
    or coalesce(r.input->>'identitySha256','') !~ '^[a-f0-9]{64}$'
    or r.completed_at is null or r.completed_at>clock_timestamp()
    or r.started_at<clock_timestamp()-interval '7 days'
    or not exists(select 1 from s27_review_private.source_seals s
      where s.run_id=source and s.bundle_hash=s27_review_private.run_hash(source))
  then raise exception 'S27_SOURCE_UNTRUSTED_OR_STALE'; end if;
  if not exists(select 1 from public.brand_identities where market='BR' and canonical_key='jeep'
    and status='ACTIVE' for share)
  then raise exception 'S27_BRAND_NOT_ACTIVE'; end if;
end $$;

-- Only trusted server ingestion can introduce originals. The browser receives no bundle API.
create function public.s27_ingest_compass_source(p_bundle jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r public.agent_runs; f public.agent_findings; e public.agent_evidence; item jsonb; ev jsonb;
  hash text; input_hash text; mvs text; seen text[]:='{}'; candidate jsonb;
begin
  perform s27_review_private.require_enabled();
  if jsonb_typeof(p_bundle->'findings') is distinct from 'array'
    or jsonb_array_length(p_bundle->'findings')<>5
  then raise exception 'S27_FIVE_COMPASS_FINDINGS_REQUIRED'; end if;
  r:=jsonb_populate_record(null::public.agent_runs,p_bundle->'run');
  perform pg_advisory_xact_lock(hashtextextended(r.id::text,2720));
  input_hash:=encode(sha256(convert_to(p_bundle::text,'UTF8')),'hex');
  if exists(select 1 from public.agent_runs where id=r.id) then
    if not exists(select 1 from s27_review_private.source_seals where run_id=r.id
      and bundle_hash=s27_review_private.run_hash(r.id))
    then raise exception 'S27_SOURCE_REPLAY_CONFLICT'; end if;
    -- Compare every supplied field, not just a caller-selected UUID.
    if (select to_jsonb(x) from public.agent_runs x where id=r.id) is distinct from to_jsonb(r)
      or exists(select 1 from jsonb_array_elements(p_bundle->'findings') j
        where not exists(select 1 from public.agent_findings x
          where x.id=(j->'finding'->>'id')::uuid and to_jsonb(x)=to_jsonb(jsonb_populate_record(null::public.agent_findings,j->'finding')))
        or exists(select 1 from jsonb_array_elements(j->'evidence') je
          where not exists(select 1 from public.agent_evidence x where x.id=(je->>'id')::uuid
            and to_jsonb(x)=to_jsonb(jsonb_populate_record(null::public.agent_evidence,je)))))
    then raise exception 'S27_SOURCE_REPLAY_CONFLICT'; end if;
    return jsonb_build_object('runId',r.id,'sourceHash',s27_review_private.run_hash(r.id));
  end if;
  if r.run_mode is distinct from 'VERIFIED_COMPASS_SERVER_IMPORT'
    or coalesce(r.input->>'captureSha256','') !~ '^[a-f0-9]{64}$'
    or coalesce(r.input->>'identitySha256','') !~ '^[a-f0-9]{64}$'
  then raise exception 'S27_TRUSTED_SERVER_MANIFEST_REQUIRED'; end if;
  insert into public.agent_runs select r.*;
  for item in select value from jsonb_array_elements(p_bundle->'findings') loop
    f:=jsonb_populate_record(null::public.agent_findings,item->'finding');
    candidate:=f.payload->'structuredCandidate';
    mvs:=f.payload->'compassConfigurator'->>'manufacturerVersionCode';
    if f.run_id is distinct from r.id or f.finding_type<>'AMBIGUOUS_MMV'
      or f.proposal is not null or f.requires_review is not true
      or candidate->>'brand' is distinct from 'Jeep' or candidate->>'model' is distinct from 'Compass'
      or candidate->>'modelYear' is distinct from '2027'
      or mvs is null or mvs not in('675CA21','675CD21','6751LZ1','675CD01','675CJ01')
      or mvs=any(seen) or jsonb_array_length(item->'evidence')<>3
      or f.fingerprint is distinct from encode(sha256(convert_to(
        'compass-configurator-mmv:v1:BR:Jeep:Compass:'||mvs||':2027','UTF8')),'hex')
      or f.payload->'compassConfigurator'->>'modelYear' is distinct from '2027'
      or f.payload->'compassConfigurator'->>'observedAt' is null
      or candidate->>'officialVersionLabel' is distinct from ('COMPASS '||case mvs
        when '675CA21' then 'SPORT FLEX' when '675CD21' then 'LONGITUDE FLEX'
        when '6751LZ1' then 'BLACKHAWK HURRICANE FLEX' when '675CD01' then 'LONGITUDE NIGHT EAGLE MHEV'
        when '675CJ01' then 'SERIE S MHEV' end||' 2027')
      or candidate->>'propulsion' is distinct from (case when mvs in('675CD01','675CJ01') then 'MHEV' else 'ICE' end)
      or candidate->>'transmission' is distinct from (case when mvs='6751LZ1' then 'AT9' else 'AT6' end)
      or candidate->>'powertrainLabel' is distinct from (case when mvs='6751LZ1' then 'Hurricane TurboFlex 272 cv'
        when mvs in('675CD01','675CJ01') then 'TurboFlex MHEV 48 V' else 'TurboFlex T270' end)
      or candidate->>'drivetrain' is distinct from (case when mvs='6751LZ1' then '4x4'
        when mvs in('675CD01','675CJ01') then '4x2' else null end)
      or candidate->>'engineDisplacement' is not null
      or (f.payload->'compassConfigurator'->>'observedAt')::timestamptz<r.started_at
      or (f.payload->'compassConfigurator'->>'observedAt')::timestamptz>r.completed_at
    then raise exception 'S27_INVALID_COMPASS_ORIGINAL'; end if;
    seen:=array_append(seen,mvs);
    insert into public.agent_findings select f.*;
    for ev in select value from jsonb_array_elements(item->'evidence') loop
      e:=jsonb_populate_record(null::public.agent_evidence,ev);
      if e.finding_id is distinct from f.id or coalesce(length(e.excerpt),0)=0
        or e.source_url !~ '^https://(www[.]jeep[.]com[.]br/compass/monte[.]html|part-service[.]k8s[.]fcalatam[.]com[.]br/v2/item|www[.]media[.]stellantis[.]com/br-pt/jeep/press/)'
      then raise exception 'S27_INVALID_COMPASS_ORIGINAL_EVIDENCE'; end if;
      insert into public.agent_evidence select e.*;
    end loop;
    if not exists(select 1 from public.agent_evidence where finding_id=f.id
      and source_url like '%mvsCode='||mvs||'&year=2027%'
      and captured_at=(f.payload->'compassConfigurator'->>'observedAt')::timestamptz)
    then raise exception 'S27_MVS_EVIDENCE_REQUIRED'; end if;
  end loop;
  hash:=s27_review_private.run_hash(r.id);
  insert into s27_review_private.source_seals(run_id,bundle_hash) values(r.id,hash);
  perform s27_review_private.assert_source(r.id);
  return jsonb_build_object('runId',r.id,'sourceHash',hash);
end $$;

create function s27_review_private.protect_source() returns trigger
language plpgsql security definer set search_path='' as $$
declare source uuid; prior_source uuid;
begin
  if tg_table_name='agent_runs' then source:=old.id;
  elsif tg_table_name='agent_findings' then source:=coalesce(new.run_id,old.run_id);
  else select run_id into source from public.agent_findings where id=coalesce(new.finding_id,old.finding_id);
  end if;
  if tg_table_name='agent_findings' then prior_source:=old.run_id;
  elsif tg_table_name='agent_evidence' then
    select run_id into prior_source from public.agent_findings where id=old.finding_id;
  end if;
  if exists(select 1 from s27_review_private.source_seals where run_id in(source,prior_source))
  then raise exception 'S27_SEALED_SOURCE_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger s27_sealed_run before update or delete on public.agent_runs
for each row execute function s27_review_private.protect_source();
create trigger s27_sealed_finding before insert or update or delete on public.agent_findings
for each row execute function s27_review_private.protect_source();
create trigger s27_sealed_evidence before insert or update or delete on public.agent_evidence
for each row execute function s27_review_private.protect_source();

create function s27_review_private.scope(f public.agent_findings) returns text
language sql immutable set search_path='' as $$
 select 's27-compass:BR:Jeep:Compass:'||(f.payload->'compassConfigurator'->>'manufacturerVersionCode')||':2027'
$$;
create function s27_review_private.signature(f public.agent_findings) returns jsonb
language sql immutable set search_path='' as $$
 select jsonb_build_array(f.payload->'structuredCandidate'->'officialVersionLabel',
 f.payload->'structuredCandidate'->'powertrainLabel',f.payload->'structuredCandidate'->'propulsion',
 f.payload->'structuredCandidate'->'engineDisplacement',f.payload->'structuredCandidate'->'transmission',
 f.payload->'structuredCandidate'->'drivetrain')
$$;

create function public.s27_import_compass_review(p_source_run uuid,p_expected jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; f public.agent_findings; old_f public.agent_findings; c public.agent_review_cases;
  expectation jsonb; scope text; hash text; observed timestamptz; result jsonb:='[]';
begin
  actor:=s27_review_private.require_actor();
  perform s27_review_private.assert_source(p_source_run);
  if jsonb_typeof(p_expected) is distinct from 'array' or jsonb_array_length(p_expected)<>5
    or (select count(distinct x->>'scopeKey') from jsonb_array_elements(p_expected) x)<>5
  then raise exception 'S27_EXPECTED_CASE_VERSIONS_REQUIRED'; end if;
  -- Stable ordering serializes all snapshots; uniqueness is scope_key, not run_id.
  for f in select * from public.agent_findings where run_id=p_source_run
    order by payload->'compassConfigurator'->>'manufacturerVersionCode',id loop
    scope:=s27_review_private.scope(f);
    perform pg_advisory_xact_lock(hashtextextended(scope,2721));
    select * into strict expectation from jsonb_array_elements(p_expected) x where x->>'scopeKey'=scope;
    if jsonb_typeof(expectation->'revision') is distinct from 'number'
      or (expectation->>'revision')::bigint<0
      or not (expectation ? 'fingerprint')
    then raise exception 'S27_EXPECTED_CASE_VERSIONS_REQUIRED'; end if;
    select * into c from public.agent_review_cases where scope_key=scope for update;
    if (c.id is null and ((expectation->>'revision')::bigint<>0 or expectation->>'fingerprint' is not null))
      or (c.id is not null and (c.revision is distinct from (expectation->>'revision')::bigint
        or c.source_snapshot_fingerprint is distinct from expectation->>'fingerprint'))
    then raise exception 'S27_STALE_CASE_VERSION'; end if;
    observed:=(f.payload->'compassConfigurator'->>'observedAt')::timestamptz;
    hash:=s27_review_private.snapshot_hash(f.id);
    if c.id is not null then
      select * into old_f from public.agent_findings where id=c.source_ref::uuid for share;
      if not found or s27_review_private.signature(old_f) is distinct from s27_review_private.signature(f)
      then raise exception 'S27_MMV_IDENTITY_CONFLICT'; end if;
      if observed<c.source_observed_at then raise exception 'S27_STALE_SOURCE_EVIDENCE'; end if;
      if c.status not in('WAITING','POSTPONED') and c.source_snapshot_fingerprint<>hash
      then raise exception 'S27_REVIEW_ALREADY_DECIDED'; end if;
      if c.source_snapshot_fingerprint<>hash then
        update public.agent_review_cases set source_ref=f.id::text,source_snapshot_fingerprint=hash,
          source_observed_at=observed,revision=revision+1,updated_at=clock_timestamp() where id=c.id returning * into c;
      end if;
    else
      -- Unknown older Compass cases cannot be silently auto-merged by lexical similarity.
      if exists(select 1 from public.agent_review_cases x join public.agent_findings g on g.id::text=x.source_ref
        where x.source_kind='AGENT_PLATFORM' and x.case_kind like 'MMV_%' and x.status in('WAITING','POSTPONED')
          and g.payload->'structuredCandidate'->>'brand'='Jeep' and g.payload->'structuredCandidate'->>'model'='Compass'
          and g.payload->'compassConfigurator'->>'manufacturerVersionCode' is null)
      then raise exception 'S27_LEGACY_COMPASS_CASE_RECONCILIATION_REQUIRED'; end if;
      insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at)
        values(scope,'MMV_AMBIGUOUS','AGENT_PLATFORM',f.id::text,hash,observed) returning * into c;
    end if;
    result:=result||jsonb_build_array(jsonb_build_object('caseId',c.id,'revision',c.revision,
      'fingerprint',c.source_snapshot_fingerprint,'scopeKey',scope));
  end loop;
  return result;
end $$;

create function public.s27_decide_compass_review(p_case uuid,p_revision bigint,p_fingerprint text,
 p_idempotency text,p_decision text,p_reason text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; c public.agent_review_cases; f public.agent_findings; staged public.agent_findings;
  prior public.agent_decision_events; candidate jsonb; item jsonb; key text; operation jsonb; receipt jsonb;
  result jsonb; canonical public.catalog_mmvs; final_status text; action text; derived_run uuid;
begin
  actor:=s27_review_private.require_actor();
  if p_decision is null or p_decision not in('ACCEPT','REJECT','DEFER')
    or p_reason is null or p_reason not in('NEW_COMMERCIAL_VARIANT','SAME_LABEL_DISTINCT_POWERTRAIN')
    or coalesce(length(p_idempotency),0) not between 6 and 160
  then raise exception 'S27_INVALID_MMV_COMMAND'; end if;
  operation:=jsonb_build_object('decision',p_decision,'reason',p_reason);
  perform pg_advisory_xact_lock(hashtextextended(p_idempotency,2722));
  select * into prior from public.agent_decision_events where idempotency_key=p_idempotency;
  if found then
    if prior.case_id is distinct from p_case or prior.prior_case_revision is distinct from p_revision
      or prior.snapshot_fingerprint is distinct from p_fingerprint or prior.actor_id is distinct from actor
      or prior.effect_receipt->'selection' is distinct from operation
    then raise exception 'S27_IDEMPOTENCY_CONFLICT'; end if;
    return prior.effect_receipt||jsonb_build_object('replayed',true);
  end if;
  select * into c from public.agent_review_cases where id=p_case;
  if not found then raise exception 'S27_STALE_CASE'; end if;
  perform pg_advisory_xact_lock(hashtextextended(c.scope_key,2721));
  select * into c from public.agent_review_cases where id=p_case for update;
  if c.case_kind<>'MMV_AMBIGUOUS' or c.source_kind<>'AGENT_PLATFORM'
    or c.status not in('WAITING','POSTPONED') or c.revision is distinct from p_revision
    or c.source_snapshot_fingerprint is distinct from p_fingerprint
  then raise exception 'S27_STALE_CASE'; end if;
  select * into f from public.agent_findings where id=c.source_ref::uuid for share;
  perform s27_review_private.assert_source(f.run_id);
  if s27_review_private.snapshot_hash(f.id) is distinct from p_fingerprint
    or exists(select 1 from public.agent_findings newer join s27_review_private.source_seals s on s.run_id=newer.run_id
      where s27_review_private.scope(newer)=c.scope_key
      and (newer.payload->'compassConfigurator'->>'observedAt')::timestamptz>c.source_observed_at)
  then raise exception 'S27_SUPERSEDED_EVIDENCE'; end if;
  if p_decision='ACCEPT' then
    candidate:=f.payload->'structuredCandidate';
    item:=jsonb_build_object('brand','Jeep','model','Compass','officialVersionLabel',
      regexp_replace(regexp_replace(candidate->>'officialVersionLabel','^COMPASS ',''),' 2027$',''),
      'bodyStyle',null,'powertrainLabel',candidate->'powertrainLabel','propulsion',candidate->'propulsion',
      'engineDisplacement',candidate->'engineDisplacement',
      'identityKey',jsonb_build_array('mmv-current:v2','jeep','compass',null,
        case when p_reason='SAME_LABEL_DISTINCT_POWERTRAIN' then lower(candidate->>'powertrainLabel') else null end)::text);
    item:=public.s26_normalize_mmv_identity(item);
    key:=item->>'identityKey';
    derived_run:=gen_random_uuid();
    insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,started_at,completed_at,input,created_by)
      values(derived_run,'MMV_DISCOVERY','COMPLETED','BR','Jeep','configurator-browser-worker',
        'INDIVIDUAL_COMPASS_REVIEW',clock_timestamp(),clock_timestamp(),jsonb_build_object('sourceRunId',f.run_id),actor);
    staged:=f; staged.id:=gen_random_uuid();staged.run_id:=derived_run;staged.finding_type:='NEW_VERSION';
    staged.fingerprint:=p_fingerprint;staged.created_at:=clock_timestamp();staged.updated_at:=staged.created_at;
    staged.proposal:=jsonb_build_object('action','STAGE_MMV_IDENTITIES','market','BR','reasonCode',p_reason,
      'identities',jsonb_build_array(item));
    staged.payload:=staged.payload||jsonb_build_object('reasonCode',p_reason,'sourceFindingId',f.id,'sourceSnapshotFingerprint',p_fingerprint);
    -- Distinct fingerprint prevents the run/fingerprint unique constraint colliding with the original.
    insert into public.agent_findings select staged.*;
    result:=public.s26_decide_mmv_identity(staged.id,key,p_fingerprint,'ACCEPT',actor);
    select * into canonical from public.catalog_mmvs where id=(result->>'mmvId')::uuid for share;
    if not found or canonical.status<>'ACTIVE' or canonical.market<>'BR'
      or canonical.identity_key<>key or canonical.propulsion is distinct from item->>'propulsion'
      or canonical.powertrain_label is distinct from item->>'powertrainLabel'
    then raise exception 'S27_CANONICAL_MMV_RECEIPT_MISMATCH'; end if;
    -- UUID-only durable handoff intent. Existing FIPE dispatcher is explicitly NOT run here.
    receipt:=jsonb_build_object('mmvId',canonical.id,'fipeHandoff',
      jsonb_build_object('mmvId',canonical.id,'brand','Jeep','allowPaidMy',false,'state','PENDING_EXPLICIT_PILOT'));
  else receipt:=jsonb_build_object('mmvId',null); end if;
  final_status:=case p_decision when 'ACCEPT' then 'APPROVED' when 'REJECT' then 'REJECTED' else 'POSTPONED' end;
  action:=case p_decision when 'ACCEPT' then 'APPROVE' when 'REJECT' then 'REJECT' else 'POSTPONE' end;
  receipt:=receipt||jsonb_build_object('selection',operation,'decision',p_decision,'replayed',false);
  insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,action,resulting_status,
    actor_id,idempotency_key,canonical_kind,canonical_target_ref,effect_receipt)
  values(c.id,c.revision,p_fingerprint,action,final_status,actor,p_idempotency,
    case when p_decision='ACCEPT' then 'MMV' end,canonical.id::text,receipt);
  update public.agent_review_cases set status=final_status,revision=revision+1,updated_at=clock_timestamp() where id=c.id;
  return receipt;
end $$;

-- User-token entry points derive actor identity; inner RPCs retain service-only grants.
create function public.s27_authenticated_spec_review(p_case uuid,p_revision bigint,p_fingerprint text,
 p_idempotency text,p_action text,p_link text default null,p_alias text default null,p_note text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid;
begin actor:=s27_review_private.require_actor();
 return public.s27_commit_spec_review(p_case,p_revision,p_fingerprint,actor,p_idempotency,p_action,p_link,p_alias,p_note);
end $$;
create function public.s27_authenticated_materialize_specs(p_source_run uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid;
begin actor:=s27_review_private.require_actor(); return public.s27_materialize_spec_cases(p_source_run,actor); end $$;
create function public.s27_authenticated_operator_spec_review(p_finding uuid,p_fingerprint text,
 p_target_spec bigint,p_action text,p_numeric_value numeric,p_is_present boolean,p_measurement_method text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid;
begin
 actor:=s27_review_private.require_actor();
 return public.s27_operator_spec_decision(p_finding,p_fingerprint,p_target_spec,p_action,
   p_numeric_value,p_is_present,p_measurement_method,actor);
end $$;

-- Covers both spec RPCs and legacy/direct writers: unresolved Compass targets cannot be linked.
create function s27_review_private.guard_compass_spec_target() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.products;
begin
  select * into p from public.products where id=new.product_id for share;
  if p.brand='Jeep' and p.model='Compass' and p.model_year=2027 then
    if not p.is_active or p.mmv_id is null
      or not exists(select 1 from public.catalog_mmvs m where m.id=p.mmv_id and m.market='BR'
        and m.brand=p.brand and m.model=p.model and m.status='ACTIVE' for share)
      or not exists(select 1 from public.catalog_mmv_model_years y where y.mmv_id=p.mmv_id and y.model_year=2027 and y.status='ACTIVE' for share)
      or not exists(select 1 from public.catalog_mmv_fipe_mappings fm where fm.mmv_id=p.mmv_id
        and fm.model_year_hint=2027 and fm.status='CONFIRMED' and fm.source_kind='FIPE' for share)
      or (select count(*) from public.products x where x.mmv_id=p.mmv_id and x.model_year=2027 and x.is_active)<>1
    then raise exception 'S27_COMPASS_PRODUCT_UNRESOLVED'; end if;
  end if;
  return new;
end $$;
create trigger s27_compass_spec_target before insert or update on public.product_specs
for each row execute function s27_review_private.guard_compass_spec_target();

revoke all on all functions in schema s27_review_private from public,anon,authenticated;
revoke all on function public.s27_ingest_compass_source(jsonb) from public,anon,authenticated;
grant execute on function public.s27_ingest_compass_source(jsonb) to service_role;
revoke all on function public.s27_import_compass_review(uuid,jsonb),
 public.s27_decide_compass_review(uuid,bigint,text,text,text,text),
 public.s27_authenticated_spec_review(uuid,bigint,text,text,text,text,text,text),
 public.s27_authenticated_operator_spec_review(uuid,text,bigint,text,numeric,boolean,text),
 public.s27_authenticated_materialize_specs(uuid) from public,anon,service_role;
grant execute on function public.s27_import_compass_review(uuid,jsonb),
 public.s27_decide_compass_review(uuid,bigint,text,text,text,text),
 public.s27_authenticated_spec_review(uuid,bigint,text,text,text,text,text,text),
 public.s27_authenticated_operator_spec_review(uuid,text,bigint,text,numeric,boolean,text),
 public.s27_authenticated_materialize_specs(uuid) to authenticated;
