-- QA ONLY. Two operator intents: LINK / CREATE. No synthetic votes or MY creation.
set local lock_timeout='10s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
set local lock_timeout='3s';
create unique index qa_mmv_commercial_identity_unique on public.catalog_mmvs
 (public.qa_s28f_key(brand),public.qa_legacy_mmv_label(model),public.qa_legacy_mmv_label(official_version_label))
 where market='BR' and status='ACTIVE' and official_version_label is not null;

create table public.qa_mmv_resolution_decisions(
 id uuid primary key default gen_random_uuid(),idempotency_key uuid not null unique,
 finding_id uuid not null references public.agent_findings(id) on delete restrict,
 scope_key text not null,finding_fingerprint text not null,context_token text not null,
 product_id bigint references public.products(id) on delete restrict,
 mmv_id uuid not null references public.catalog_mmvs(id) on delete restrict,
 action text not null check(action in('LINK','CREATE')),actor_id uuid not null references public.profiles(id),
 command_fingerprint text not null,validated_identity jsonb not null,evidence jsonb not null,
 case_id uuid not null references public.agent_review_cases(id),event_id uuid not null references public.agent_decision_events(id),
 receipt jsonb not null,created_at timestamptz not null default clock_timestamp(),
 unique(finding_id,scope_key)
);
alter table public.qa_mmv_resolution_decisions enable row level security;
revoke all on public.qa_mmv_resolution_decisions from public,anon,authenticated,service_role;
grant select on public.qa_mmv_resolution_decisions to service_role;

create function public.qa_mmv_resolution_actor(actor uuid) returns void
language plpgsql stable set search_path='' as $$
begin
 if actor is null or not exists(select from public.profiles where id=actor and status='active' and lower(role::text) in('admin','master'))
 then raise exception 'MMV_OPERATOR_NOT_AUTHORIZED';end if;
end $$;

create function public.qa_mmv_resolution_context(p_finding uuid,p_identity_key text,p_actor uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare f public.agent_findings;r public.agent_runs;pr public.products; proposed jsonb;current_identity jsonb;
 evidence jsonb;scope text;item jsonb;pid text;token text;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 perform public.qa_review_assert_active('FINDING',p_finding);
 select * into strict f from public.agent_findings where id=p_finding;
 select * into strict r from public.agent_runs where id=f.run_id;
 if r.status<>'COMPLETED' or r.market<>'BR' or r.agent_type not in('MMV_DISCOVERY','PRODUCT_YEAR')
  or f.finding_type not in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV','POSSIBLE_NEW_MMV','PRODUCT_YEAR_CONFLICT')
  or f.payload->>'reasonCode'='GENERATION_CHANGE_REVIEW' then raise exception 'MMV_FINDING_NOT_ELIGIBLE';end if;
 if p_identity_key is not null then
  select v into item from jsonb_array_elements(coalesce(f.proposal->'identities','[]')) v where v->>'identityKey'=p_identity_key;
  if item is null then raise exception 'MMV_IDENTITY_SCOPE_INVALID';end if;
 elsif jsonb_array_length(coalesce(f.proposal->'identities','[]'))=1 then item:=f.proposal->'identities'->0;
 elsif jsonb_array_length(coalesce(f.proposal->'identities','[]'))>1 then raise exception 'MMV_IDENTITY_SCOPE_REQUIRED';end if;
 proposed:=jsonb_build_object('brand',coalesce(item->>'brand',f.subject->>'brand',r.brand),
  'model',coalesce(item->>'model',f.subject->>'model'),'version',coalesce(item->>'officialVersionLabel',f.subject->>'officialVersionLabel',f.subject->>'version'),
  'powertrain',coalesce(item->>'powertrainLabel',f.payload#>>'{structuredCandidate,powertrainLabel}'),
  'propulsion',coalesce(item->>'propulsion',f.payload#>>'{structuredCandidate,propulsion}'),
  'bodyStyle',coalesce(item->>'bodyStyle',f.payload#>>'{structuredCandidate,bodyStyle}'));
 pid:=coalesce(f.subject->>'productId',f.proposal->>'productId');
 if pid ~ '^[1-9][0-9]*$' then
  select * into strict pr from public.products where id=pid::bigint;
  if not pr.is_active then raise exception 'MMV_PRODUCT_INACTIVE';end if;
  if pr.mmv_id is not null then raise exception 'MMV_PRODUCT_ALREADY_LINKED';end if;
  scope:='product:'||pid;
  current_identity:=proposed||jsonb_build_object('brand',pr.brand,'model',pr.model,'version',pr.version);
 else
  scope:='identity:'||coalesce(item->>'identityKey',f.subject_key,f.id::text);
  current_identity:=proposed;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'url',e.source_url,'title',e.title,'excerpt',e.excerpt,
  'fingerprint',e.evidence_fingerprint,'sourceType',e.source_type) order by e.id),'[]') into evidence
 from public.agent_evidence e where e.finding_id=f.id;
 token:=md5(jsonb_build_array(f.fingerprint,scope,to_jsonb(pr),item,evidence)::text);
 return jsonb_build_object('findingId',f.id,'findingFingerprint',f.fingerprint,'scopeKey',scope,'contextToken',token,
  'product',case when pr.id is null then null else jsonb_build_object('id',pr.id::text,'brand',pr.brand,'model',pr.model,
   'version',pr.version,'modelYear',pr.model_year,'updatedAt',pr.updated_at) end,
  'agentIdentity',proposed,'currentIdentity',current_identity,'evidence',evidence,
  'staleFinding',pr.id is not null and (public.qa_s28f_key(pr.brand) is distinct from public.qa_s28f_key(proposed->>'brand')
    or public.qa_legacy_mmv_label(pr.version) is distinct from public.qa_legacy_mmv_label(proposed->>'version')
    or public.qa_legacy_mmv_label(pr.model) is distinct from public.qa_legacy_mmv_label(proposed->>'model')));
end $$;

create function public.qa_mmv_resolution_search(p_finding uuid,p_identity_key text,p_actor uuid,p_identity jsonb,p_query text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare ctx jsonb;matches jsonb;search_brand text:=public.qa_s28f_key(p_identity->>'brand');search_model text:=public.qa_legacy_mmv_label(p_identity->>'model');
 search_version text:=public.qa_legacy_mmv_label(p_identity->>'version');
begin
 ctx:=public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor);
 if length(coalesce(p_query,''))>160 then raise exception 'MMV_SEARCH_INVALID';end if;
 if ctx->'product'<>'null'::jsonb and (search_brand<>public.qa_s28f_key(ctx#>>'{product,brand}')
  or search_model<>public.qa_legacy_mmv_label(ctx#>>'{product,model}')) then return '{"status":"NONE","matches":[]}';end if;
 select coalesce(jsonb_agg(row order by rank,id),'[]') into matches from (
  select c.id,case when x.exact then 0 when x.alias then 1 else 2 end rank,
   jsonb_build_object('id',c.id,'brand',c.brand,'model',c.model,'version',c.official_version_label,
    'powertrain',c.powertrain_label,'propulsion',c.propulsion,'bodyStyle',c.body_style,
    'match',case when x.exact then 'EXACT' when x.alias then 'ALIAS' else 'POSSIBLE_DUPLICATE' end,
    'compatible',(x.exact or x.alias) and not x.technical_conflict,
    'differences',jsonb_strip_nulls(jsonb_build_object('version',case when not x.exact then c.official_version_label end,
     'powertrain',case when nullif(p_identity->>'powertrain','') is not null and p_identity->>'powertrain' is distinct from c.powertrain_label then c.powertrain_label end,
     'propulsion',case when nullif(p_identity->>'propulsion','') is not null and p_identity->>'propulsion' is distinct from c.propulsion then c.propulsion end))) row
  from public.catalog_mmvs c cross join lateral(select
   public.qa_legacy_mmv_label(c.official_version_label)=search_version exact,
   exists(select from public.mmv_aliases a where a.canonical_mmv_id=c.id and a.market='BR' and a.status='CONFIRMED'
    and a.decision_event_id is not null and public.qa_legacy_mmv_label(a.alias)=search_version) alias,
   ((nullif(p_identity->>'propulsion','') is not null and c.propulsion is not null and p_identity->>'propulsion'<>c.propulsion)
    or (nullif(p_identity->>'powertrain','') is not null and c.powertrain_label is not null
     and public.qa_legacy_mmv_label(p_identity->>'powertrain')<>public.qa_legacy_mmv_label(c.powertrain_label))) technical_conflict) x
  where c.market='BR' and c.status='ACTIVE' and public.qa_s28f_key(c.brand)=search_brand
   and public.qa_legacy_mmv_label(c.model)=search_model
   and (coalesce(btrim(p_query),'')='' or not exists(select from regexp_split_to_table(lower(btrim(p_query)),'\s+') term
    where position(term in lower(concat_ws(' ',c.brand,c.model,c.official_version_label)))=0))
  order by rank,c.id limit 20
 ) candidates;
 return jsonb_build_object('status',case when exists(select from public.catalog_mmvs c where c.market='BR' and c.status='ACTIVE'
   and public.qa_s28f_key(c.brand)=search_brand and public.qa_legacy_mmv_label(c.model)=search_model
   and public.qa_legacy_mmv_label(c.official_version_label)=search_version) then 'EXACT'
  when exists(select from public.catalog_mmvs c join public.mmv_aliases a on a.canonical_mmv_id=c.id
   where c.market='BR' and c.status='ACTIVE' and public.qa_s28f_key(c.brand)=search_brand and public.qa_legacy_mmv_label(c.model)=search_model
    and a.status='CONFIRMED' and a.market='BR' and a.decision_event_id is not null and public.qa_legacy_mmv_label(a.alias)=search_version) then 'ALIAS'
  when jsonb_array_length(matches)>0 then 'POSSIBLE_DUPLICATE' else 'NONE' end,'matches',matches);
end $$;

create function public.qa_mmv_resolution_commit(p_finding uuid,p_identity_key text,p_actor uuid,p_command jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare ctx jsonb;f public.agent_findings;pr public.products;m public.catalog_mmvs;idn jsonb;search jsonb;
 prev public.qa_mmv_resolution_decisions;c public.agent_review_cases;eid uuid;rid uuid:=gen_random_uuid();
 evidence jsonb;command_hash text;identity_lock text;receipt jsonb;source jsonb;ref jsonb;action text:=p_command->>'action';
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if action not in('LINK','CREATE') or p_command->>'confirmed' is distinct from 'true'
  or length(btrim(coalesce(p_command->>'note','')))<20 or length(p_command->>'note')>4000
 then raise exception 'MMV_CONFIRMATION_REQUIRED';end if;
 command_hash:=md5(jsonb_build_array(p_finding,p_identity_key,p_actor,p_command-'idempotencyKey')::text);
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into prev from public.qa_mmv_resolution_decisions where idempotency_key=(p_command->>'idempotencyKey')::uuid;
 if found then
  if prev.command_fingerprint<>command_hash or prev.actor_id<>p_actor then raise exception 'MMV_IDEMPOTENCY_CONFLICT';end if;
  return prev.receipt||'{"replayed":true}'::jsonb;
 end if;
 select * into strict f from public.agent_findings where id=p_finding for update;
 ctx:=public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor);
 if ctx->>'findingFingerprint' is distinct from p_command->>'findingFingerprint'
  or ctx->>'contextToken' is distinct from p_command->>'contextToken' then raise exception 'MMV_REVIEW_STALE';end if;
 if ctx->'product'<>'null'::jsonb then
  select * into strict pr from public.products where id=(ctx#>>'{product,id}')::bigint for update;
  if public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor)->>'contextToken' is distinct from p_command->>'contextToken'
  then raise exception 'MMV_REVIEW_STALE';end if;
 end if;
 if exists(select from public.qa_mmv_resolution_decisions where finding_id=f.id and scope_key=ctx->>'scopeKey')
 then raise exception 'MMV_REVIEW_ALREADY_DECIDED';end if;
 idn:=p_command->'identity';
 if length(btrim(coalesce(idn->>'brand',''))) not between 1 and 120 or length(btrim(coalesce(idn->>'model',''))) not between 1 and 200
  or length(btrim(coalesce(idn->>'version',''))) not between 1 and 200
  or (nullif(idn->>'propulsion','') is not null and idn->>'propulsion' not in('ICE','MHEV','HEV','PHEV','BEV'))
 then raise exception 'MMV_IDENTITY_INVALID';end if;
 if pr.id is not null and (public.qa_s28f_key(pr.brand)<>public.qa_s28f_key(idn->>'brand')
  or public.qa_legacy_mmv_label(pr.model)<>public.qa_legacy_mmv_label(idn->>'model')) then raise exception 'MMV_PRODUCT_INCOMPATIBLE';end if;
 if pr.id is not null and (pr.model_year is null or pr.model_year not between 2001 and 2100) then raise exception 'MMV_PRODUCT_MY_REQUIRED';end if;
 if pr.id is not null and public.qa_legacy_mmv_label(pr.version)<>public.qa_legacy_mmv_label(idn->>'version')
  and p_command->>'sameProductConfirmed' is distinct from 'true' then raise exception 'MMV_PRODUCT_CORRECTION_REQUIRED';end if;
 -- Scope/identity lock excludes MY. The unique index also protects other writers.
 identity_lock:=jsonb_build_array(public.qa_s28f_key(idn->>'brand'),public.qa_legacy_mmv_label(idn->>'model'),public.qa_legacy_mmv_label(idn->>'version'))::text;
 perform pg_advisory_xact_lock(hashtextextended(identity_lock,280));
 search:=public.qa_mmv_resolution_search(p_finding,p_identity_key,p_actor,idn,'');
 evidence:='[]';
 for source in select value from jsonb_array_elements(ctx->'evidence') loop
  if p_command->'evidenceIds' ? (source->>'id') and source->>'url' like 'https://%' then
   evidence:=evidence||jsonb_build_array(source||'{"basis":"OPERATOR_CONFIRMED_EXISTING_REFERENCE"}'::jsonb);
  end if;
 end loop;
 ref:=p_command->'reference';
 if nullif(btrim(ref->>'url'),'') is not null then
  if ref->>'url' not like 'https://%' or length(btrim(coalesce(ref->>'excerpt','')))<20 or length(ref->>'excerpt')>1000
  then raise exception 'MMV_OFFICIAL_REFERENCE_REQUIRED';end if;
  evidence:=evidence||jsonb_build_array(ref||'{"basis":"OPERATOR_ATTESTED_REFERENCE"}'::jsonb);
 end if;
 if jsonb_array_length(evidence)=0 then raise exception 'MMV_OFFICIAL_REFERENCE_REQUIRED';end if;
 for source in select value from jsonb_array_elements(evidence) loop
  if not exists(select from public.brand_connectors bc join public.brand_connector_targets bt on bt.id=bc.target_id
   cross join lateral unnest(bc.allowed_domains) domain where bc.status='ACTIVE' and bt.market='BR'
    and public.qa_s28f_key(bt.brand)=public.qa_s28f_key(idn->>'brand')
    and (lower(split_part(source->>'url','/',3))=lower(domain) or lower(split_part(source->>'url','/',3)) like '%.'||lower(domain)))
  then raise exception 'MMV_OFFICIAL_REFERENCE_REQUIRED';end if;
 end loop;
 if action='CREATE' then
  if exists(select from jsonb_array_elements(search->'matches') x where x->>'match' in('EXACT','ALIAS')) then raise exception 'MMV_EXACT_EXISTS';end if;
  if search->>'status'='POSSIBLE_DUPLICATE' and p_command->>'distinctConfirmed' is distinct from 'true'
  then raise exception 'MMV_DISTINCT_CONFIRMATION_REQUIRED';end if;
  begin
  insert into public.catalog_mmvs(market,identity_key,brand,model,official_version_label,powertrain_label,propulsion,body_style,
   source_finding_id,last_confirmed_finding_id,created_by)
  values('BR',public.s26_normalize_mmv_identity(jsonb_build_object('brand',btrim(idn->>'brand'),'model',btrim(idn->>'model'),
    'officialVersionLabel',btrim(idn->>'version'),'identityKey',jsonb_build_array('mmv-current:v2',lower(btrim(idn->>'brand')),
     lower(btrim(idn->>'model')),lower(btrim(idn->>'version')),null)::text))->>'identityKey',
   btrim(idn->>'brand'),btrim(idn->>'model'),btrim(idn->>'version'),nullif(btrim(idn->>'powertrain'),''),nullif(idn->>'propulsion',''),
   nullif(btrim(idn->>'bodyStyle'),''),f.id,f.id,p_actor) returning * into m;
  exception when unique_violation then raise exception 'MMV_EXACT_EXISTS';end;
 else
  select * into m from public.catalog_mmvs where id=(p_command->>'mmvId')::uuid for update;
  if m.id is null or not exists(select from jsonb_array_elements(search->'matches') x where x->>'id'=m.id::text and x->>'compatible'='true')
  then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 end if;
 if pr.id is not null and exists(select from public.products other where other.id<>pr.id and other.mmv_id=m.id and other.model_year=pr.model_year)
 then raise exception 'MMV_PRODUCT_CONFLICT';end if;
 receipt:=jsonb_build_object('decisionId',rid,'action',action,'findingId',f.id,'mmvId',m.id,'productId',pr.id::text,
  'productReused',pr.id is not null,'identity',idn,'humanConfirmed',true,'identityBasis','OPERATOR_CONFIRMED',
  'previousProductIdentity',ctx->'product','agentIdentity',ctx->'agentIdentity','sameProductConfirmed',p_command->'sameProductConfirmed',
  'dependencies',jsonb_build_object('FIPE',case when exists(select from public.catalog_mmv_fipe_mappings where mmv_id=m.id and status='CONFIRMED') then 'CONFIRMED' else 'DISCOVERY_REQUIRED' end,
   'MY',case when exists(select from public.catalog_mmv_model_years where mmv_id=m.id and model_year=pr.model_year and status='ACTIVE') then 'CONFIRMED' else 'REVIEW_REQUIRED' end,
   'SPEC','REEVALUATE_ON_PLANNER','PRICE','REEVALUATE_ON_PLANNER'),'at',clock_timestamp());
 insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
 values('s28:mmv-resolution:'||f.id::text||':'||md5(ctx->>'scopeKey'),'MMV_AMBIGUOUS','AGENT_PLATFORM',f.id::text,f.fingerprint,f.created_at,'WAITING') returning * into c;
 insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,action,resulting_status,actor_id,idempotency_key,
  canonical_kind,canonical_target_ref,effect_receipt,note)
 values(c.id,c.revision,f.fingerprint,case when action='LINK' then 'MERGE' else 'APPROVE' end,'APPROVED',p_actor,
  's28:mmv-resolution:'||(p_command->>'idempotencyKey'),'MMV',m.id::text,receipt,p_command->>'note') returning id into eid;
 if pr.id is not null then update public.products set mmv_id=m.id where id=pr.id and mmv_id is null;end if;
 insert into public.qa_mmv_resolution_decisions(id,idempotency_key,finding_id,scope_key,finding_fingerprint,context_token,product_id,mmv_id,action,actor_id,
  command_fingerprint,validated_identity,evidence,case_id,event_id,receipt)
 values(rid,(p_command->>'idempotencyKey')::uuid,f.id,ctx->>'scopeKey',f.fingerprint,ctx->>'contextToken',pr.id,m.id,action,p_actor,
  command_hash,idn,evidence,c.id,eid,receipt);
 update public.agent_review_cases set status='APPROVED',revision=revision+1,updated_at=now() where id=c.id;
 update public.qa_s28e_windows set planner_checkpoint=null,enrichment=enrichment-'hour' where brand=public.qa_s28f_key(m.brand);
 insert into public.qa_legacy_mmv_dirty_brands(brand) values(public.qa_s28f_key(m.brand)) on conflict(brand) do update set changed_at=clock_timestamp();
 update public.qa_legacy_mmv_dependency_checks set next_at=now(),attempts=0 where mmv_id=m.id;
 update public.qa_legacy_mmv_reconciliations rec set outcome='EXACT_MATCH',next_at='infinity',receipt=rec.receipt||jsonb_build_object('operatorResolution',rid,'mmvId',m.id)
  where product_id=pr.id;
 return receipt;
end $$;

-- Preserve the archive-first check and resolve only obligations explicitly decided.
do $patch$
declare src text;old text;
begin
 src:=pg_get_functiondef('public.qa_review_state(text,uuid)'::regprocedure);
 old:=$old$  select * into f from public.agent_findings where id=ref;$old$;
 if strpos(src,old)=0 then raise exception 'MMV_RESOLUTION_REVIEW_STATE_DRIFT';end if;
 src:=replace(src,old,old||$new$
  if exists(select from public.qa_mmv_resolution_decisions d where d.finding_id=ref)
   and (exists(select from public.qa_mmv_resolution_decisions d where d.finding_id=ref and d.product_id is not null)
    or jsonb_array_length(coalesce(f.proposal->'identities','[]'))<=1
    or not exists(select from jsonb_array_elements(f.proposal->'identities') i where not exists(
     select from public.qa_mmv_resolution_decisions d where d.finding_id=ref and d.scope_key='identity:'||(i->>'identityKey'))))
  then return '{"state":"RESOLVED","reason":"OPERATOR_MMV_RESOLUTION"}';end if;
$new$);
 execute src;
 src:=pg_get_functiondef('public.qa_legacy_mmv_assess(bigint)'::regprocedure);
 old:=$old$  yr:=exists(select from public.catalog_mmv_model_years$old$;
 if strpos(src,old)=0 then raise exception 'MMV_RESOLUTION_PROVENANCE_DRIFT';end if;
 src:=replace(src,old,$new$  proven:=proven or exists(select from public.qa_mmv_resolution_decisions d where d.mmv_id=m.id);
$new$||old);
 execute src;
end $patch$;

revoke all on function public.qa_mmv_resolution_actor(uuid),public.qa_mmv_resolution_context(uuid,text,uuid),
 public.qa_mmv_resolution_search(uuid,text,uuid,jsonb,text),public.qa_mmv_resolution_commit(uuid,text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.qa_mmv_resolution_context(uuid,text,uuid),public.qa_mmv_resolution_search(uuid,text,uuid,jsonb,text),
 public.qa_mmv_resolution_commit(uuid,text,uuid,jsonb) to service_role;
notify pgrst,'reload schema';
