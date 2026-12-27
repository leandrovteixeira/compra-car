-- QA ONLY. Additive MM -> MMV -> PRODUCT evolution; no policy/budget/archive reset.
set local lock_timeout='10s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
set local lock_timeout='3s';

create table public.catalog_models(
 id uuid primary key default gen_random_uuid(),market text not null default 'BR' check(market='BR'),
 brand text not null check(length(btrim(brand)) between 1 and 120),
 model text not null check(length(btrim(model)) between 1 and 200),
 status text not null default 'ACTIVE' check(status in('ACTIVE','INACTIVE')),
 source jsonb not null,created_by uuid references public.profiles(id),
 created_at timestamptz not null default clock_timestamp()
);
create unique index catalog_models_identity on public.catalog_models(market,public.qa_s28f_key(brand),public.qa_legacy_mmv_label(model));
alter table public.catalog_models enable row level security;
revoke all on public.catalog_models from public,anon,authenticated,service_role;
grant select on public.catalog_models to service_role;

create table public.qa_canonical_identity_events(
 id uuid primary key default gen_random_uuid(),command_id uuid not null unique,
 actor_id uuid references public.profiles(id),origin text not null,
 identity_level text not null check(identity_level in('MM','MMV')),action text not null,
 model_id uuid not null references public.catalog_models(id),mmv_id uuid references public.catalog_mmvs(id),
 product_id bigint references public.products(id) on delete set null,source jsonb not null,receipt jsonb not null,
 created_at timestamptz not null default clock_timestamp()
);
alter table public.qa_canonical_identity_events enable row level security;
revoke all on public.qa_canonical_identity_events from public,anon,authenticated,service_role;
grant select on public.qa_canonical_identity_events to service_role;

create table public.qa_canonical_model_aliases(
 id uuid primary key default gen_random_uuid(),model_id uuid not null references public.catalog_models(id),
 alias text not null check(length(btrim(alias)) between 1 and 200),
 event_id uuid not null references public.qa_canonical_identity_events(id),
 status text not null check(status in('CONFIRMED','REVOKED')),
 unique(model_id,alias)
);
alter table public.qa_canonical_model_aliases enable row level security;
revoke all on public.qa_canonical_model_aliases from public,anon,authenticated,service_role;
grant select on public.qa_canonical_model_aliases to service_role;

-- Existing canonical entries establish their parent MM, including the historical model-only row.
insert into public.catalog_models(brand,model,source,created_by)
select distinct on(public.qa_s28f_key(brand),public.qa_legacy_mmv_label(model)) brand,model,
 jsonb_build_object('origin','EXISTING_CANONICAL','mmvId',id,'findingId',source_finding_id),created_by
from public.catalog_mmvs where market='BR' order by public.qa_s28f_key(brand),public.qa_legacy_mmv_label(model),created_at,id;
alter table public.catalog_mmvs add column model_id uuid references public.catalog_models(id);
update public.catalog_mmvs v set model_id=m.id from public.catalog_models m where v.market=m.market
 and public.qa_s28f_key(v.brand)=public.qa_s28f_key(m.brand) and public.qa_legacy_mmv_label(v.model)=public.qa_legacy_mmv_label(m.model);
alter table public.catalog_mmvs alter column model_id set not null;
create index qa_canonical_mmv_model on public.catalog_mmvs(model_id);
-- Administrative provenance is an operator event, not a fabricated agent finding.
alter table public.catalog_mmvs alter column source_finding_id drop not null;
alter table public.catalog_mmvs alter column last_confirmed_finding_id drop not null;
create unique index qa_canonical_product_my_unique on public.products(mmv_id,model_year) where mmv_id is not null;
create index qa_canonical_unlinked_model on public.products(public.qa_s28f_key(brand),public.qa_legacy_mmv_label(model)) where is_active and mmv_id is null;
create index qa_canonical_event_finding on public.qa_canonical_identity_events((source->>'findingId')) where source->>'findingId' is not null;
create index qa_canonical_event_mmv on public.qa_canonical_identity_events(mmv_id) where mmv_id is not null;
create index qa_canonical_cached_sources on public.agent_source_snapshots(public.qa_s28f_key(brand),observed_at desc) where semantic_document is not null;

create function public.qa_canonical_model_ensure(p_brand text,p_model text,p_source jsonb,p_actor uuid)
returns public.catalog_models language plpgsql set search_path='' as $$
declare m public.catalog_models;
begin
 if length(btrim(coalesce(p_brand,''))) not between 1 and 120 or length(btrim(coalesce(p_model,''))) not between 1 and 200
 then raise exception 'MMV_IDENTITY_INVALID';end if;
 perform pg_advisory_xact_lock(hashtextextended(jsonb_build_array('MM',public.qa_s28f_key(p_brand),public.qa_legacy_mmv_label(p_model))::text,280));
 select * into m from public.catalog_models where market='BR' and public.qa_s28f_key(brand)=public.qa_s28f_key(p_brand)
  and (public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(p_model) or exists(select from public.qa_canonical_model_aliases a
   where a.model_id=catalog_models.id and a.status='CONFIRMED' and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(p_model)));
 if not found then insert into public.catalog_models(brand,model,source,created_by) values(btrim(p_brand),btrim(p_model),p_source,p_actor) returning * into m;end if;
 if m.status<>'ACTIVE' then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 return m;
end $$;

-- Populated only by completed source runs; consumed incrementally inside the existing Planner.

create function public.qa_canonical_identity_search(p_identity jsonb,p_query text default '') returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare matches jsonb;contexts jsonb;dedupe text;lvl text:=case when nullif(btrim(p_identity->>'version'),'') is null then 'MM' else 'MMV' end;
begin
 if length(coalesce(p_query,''))>160 then raise exception 'MMV_SEARCH_INVALID';end if;
 if lvl='MM' then
  select coalesce(jsonb_agg(row order by rank,id),'[]') into matches from(
   select m.id,case when x.exact then 0 when x.alias then 1 else 2 end rank,
   jsonb_build_object('id',m.id,'kind','CANONICAL_MM','level','MM','brand',m.brand,'model',m.model,'version','',
    'powertrain',null,'propulsion',null,'bodyStyle',null,'compatible',x.exact or x.alias,
    'match',case when x.exact then 'EXACT' when x.alias then 'ALIAS' else 'POSSIBLE_DUPLICATE' end,'differences','{}'::jsonb) row
   from public.catalog_models m cross join lateral(select
    public.qa_legacy_mmv_label(m.model)=public.qa_legacy_mmv_label(p_identity->>'model') exact,
    exists(select from public.qa_canonical_model_aliases a where a.model_id=m.id and a.status='CONFIRMED'
     and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(p_identity->>'model')) alias) x
   where m.market='BR' and m.status='ACTIVE' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(p_identity->>'brand')
   order by rank,m.id limit 20) t;
 else
  select coalesce(jsonb_agg(row order by rank,id),'[]') into matches from(
   select v.id,case when x.exact then 0 when x.alias then 1 else 2 end rank,
   jsonb_build_object('id',v.id,'kind','CANONICAL_MMV','level','MMV','brand',v.brand,'model',v.model,'version',v.official_version_label,
    'powertrain',v.powertrain_label,'propulsion',v.propulsion,'bodyStyle',v.body_style,
    'match',case when x.exact then 'EXACT' when x.alias then 'ALIAS' else 'POSSIBLE_DUPLICATE' end,
    'compatible',(x.exact or x.alias) and not x.conflict,
    'differences',jsonb_strip_nulls(jsonb_build_object('version',case when not x.exact then v.official_version_label end,
     'powertrain',v.powertrain_label,'propulsion',v.propulsion,'bodyStyle',v.body_style))) row
   from public.catalog_mmvs v cross join lateral(select
    public.qa_legacy_mmv_label(v.official_version_label)=public.qa_legacy_mmv_label(p_identity->>'version') exact,
    exists(select from public.mmv_aliases a where a.canonical_mmv_id=v.id and a.market='BR' and a.status='CONFIRMED'
     and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(p_identity->>'version')) alias,
    ((nullif(p_identity->>'propulsion','') is not null and v.propulsion is not null and p_identity->>'propulsion'<>v.propulsion)
     or (nullif(p_identity->>'powertrain','') is not null and v.powertrain_label is not null and public.qa_legacy_mmv_label(p_identity->>'powertrain')<>public.qa_legacy_mmv_label(v.powertrain_label))
     or (nullif(p_identity->>'bodyStyle','') is not null and v.body_style is not null and public.qa_legacy_mmv_label(p_identity->>'bodyStyle')<>public.qa_legacy_mmv_label(v.body_style))) conflict) x
   where v.market='BR' and v.status='ACTIVE' and v.official_version_label is not null
    and public.qa_s28f_key(v.brand)=public.qa_s28f_key(p_identity->>'brand')
    and (public.qa_legacy_mmv_label(v.model)=public.qa_legacy_mmv_label(p_identity->>'model')
     or exists(select from public.qa_canonical_model_aliases ma where ma.model_id=v.model_id and ma.status='CONFIRMED'
      and public.qa_legacy_mmv_label(ma.alias)=public.qa_legacy_mmv_label(p_identity->>'model')))
   order by rank,v.id limit 20) t;
 end if;
 dedupe:=case when exists(select from jsonb_array_elements(matches)m where m->>'match'='EXACT') then 'EXACT'
  when exists(select from jsonb_array_elements(matches)m where m->>'match'='ALIAS') then 'ALIAS'
  when jsonb_array_length(matches)>0 then 'POSSIBLE_DUPLICATE' else 'NONE' end;
 select coalesce(jsonb_agg(jsonb_build_object('id',id::text,'kind','PRODUCT_CONTEXT','brand',brand,'model',model,'version',version,'modelYear',model_year,'canonical',mmv_id is not null)),'[]')
 into contexts from(select * from public.products where public.qa_s28f_key(brand)=public.qa_s28f_key(p_identity->>'brand')
  and public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(p_identity->>'model') order by id limit 10) p;
 select coalesce(jsonb_agg(m),'[]') into matches from jsonb_array_elements(matches)m where coalesce(btrim(p_query),'')=''
  or not exists(select from regexp_split_to_table(lower(btrim(p_query)),'\s+') term where position(term in lower(concat_ws(' ',m->>'brand',m->>'model',m->>'version')))=0);
 return jsonb_build_object('level',lvl,'status',dedupe,'matches',matches,'productContexts',contexts);
end $$;

create function public.qa_canonical_identity_apply(p_identity jsonb,p_action text,p_target uuid,p_actor uuid,p_source jsonb,p_command uuid)
returns jsonb language plpgsql set search_path='' as $$
declare m public.catalog_models;v public.catalog_mmvs;search jsonb;prior public.qa_canonical_identity_events;receipt jsonb;lvl text;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into prior from public.qa_canonical_identity_events where command_id=p_command;
 if found then
  if prior.actor_id<>p_actor or prior.source is distinct from p_source or prior.receipt->'requestedIdentity' is distinct from p_identity
  then raise exception 'MMV_IDEMPOTENCY_CONFLICT';end if;
  return prior.receipt||'{"replayed":true}';
 end if;
 if p_action not in('LINK','CREATE','ENSURE') then raise exception 'MMV_IDENTITY_INVALID';end if;
 lvl:=case when nullif(btrim(p_identity->>'version'),'') is null then 'MM' else 'MMV' end;
 search:=public.qa_canonical_identity_search(p_identity,'');
 if p_action<>'LINK' and (select count(*) from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS'))>1
 then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 if p_action='CREATE' and search->>'status' in('EXACT','ALIAS') then raise exception 'MMV_EXACT_EXISTS';end if;
 if p_action='LINK' and not exists(select from jsonb_array_elements(search->'matches')x where x->>'id'=p_target::text and x->>'compatible'='true')
 then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 m:=public.qa_canonical_model_ensure(p_identity->>'brand',p_identity->>'model',p_source,p_actor);
 perform pg_advisory_xact_lock(hashtextextended(jsonb_build_array('MMV',m.id,public.qa_legacy_mmv_label(p_identity->>'version'))::text,280));
 if lvl='MMV' then
  search:=public.qa_canonical_identity_search(p_identity,'');
  if p_action='CREATE' and search->>'status' in('EXACT','ALIAS') then raise exception 'MMV_EXACT_EXISTS';end if;
  if search->>'status' in('EXACT','ALIAS') and not exists(select from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS'))
  then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
  if p_action='LINK' then select * into strict v from public.catalog_mmvs where id=p_target for update;
  elsif search->>'status' in('EXACT','ALIAS') then
   select * into strict v from public.catalog_mmvs where id=(select (x->>'id')::uuid from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS') limit 1) for update;
  else
   insert into public.catalog_mmvs(market,identity_key,brand,model,official_version_label,model_id,body_style,powertrain_label,propulsion,
    source_finding_id,last_confirmed_finding_id,created_by)
   values('BR',jsonb_build_array('mmv-current:v3',public.qa_s28f_key(m.brand),public.qa_legacy_mmv_label(m.model),public.qa_legacy_mmv_label(p_identity->>'version'))::text,
    m.brand,m.model,btrim(p_identity->>'version'),m.id,nullif(p_identity->>'bodyStyle',''),nullif(p_identity->>'powertrain',''),nullif(p_identity->>'propulsion',''),
    (p_source->>'findingId')::uuid,(p_source->>'findingId')::uuid,p_actor) returning * into v;
  end if;
 end if;
 receipt:=jsonb_build_object('identityLevel',lvl,'modelId',m.id,'mmvId',v.id,'identityId',case when lvl='MM' then m.id else v.id end,
  'action',p_action,'requestedIdentity',p_identity,'identity',p_identity,'at',clock_timestamp(),'commandId',p_command);
 insert into public.qa_canonical_identity_events(command_id,actor_id,origin,identity_level,action,model_id,mmv_id,source,receipt)
 values(p_command,p_actor,coalesce(p_source->>'origin','UNKNOWN'),lvl,p_action,m.id,v.id,p_source,receipt);
 update public.qa_s28e_windows set planner_checkpoint=null,enrichment=enrichment-'hour' where brand=public.qa_s28f_key(m.brand);
 insert into public.qa_legacy_mmv_dirty_brands(brand) values(public.qa_s28f_key(m.brand)) on conflict(brand) do update set changed_at=clock_timestamp();
 return receipt;
end $$;

create function public.qa_canonical_mmv_parent_guard() returns trigger language plpgsql set search_path='' as $$
declare m public.catalog_models;
begin
 if tg_op='UPDATE' and (public.qa_s28f_key(new.brand),public.qa_legacy_mmv_label(new.model),public.qa_legacy_mmv_label(new.official_version_label))
  is distinct from(public.qa_s28f_key(old.brand),public.qa_legacy_mmv_label(old.model),public.qa_legacy_mmv_label(old.official_version_label))
  and exists(select from public.products where mmv_id=old.id) then raise exception 'MMV_SHARED_IDENTITY_IMMUTABLE';end if;
 if tg_op='INSERT' and new.official_version_label is null then raise exception 'MMV_COMMERCIAL_VERSION_REQUIRED';end if;
 m:=public.qa_canonical_model_ensure(new.brand,new.model,jsonb_build_object('origin','EXISTING_CANONICAL_WRITER','findingId',new.source_finding_id),new.created_by);
 new.model_id:=m.id;
 return new;
end $$;
create trigger qa_canonical_mmv_parent before insert or update on public.catalog_mmvs for each row execute function public.qa_canonical_mmv_parent_guard();

-- Product writes from every entry point cannot leave a silently incompatible link.
create function public.qa_canonical_product_guard() returns trigger language plpgsql set search_path='' as $$
declare v public.catalog_mmvs;
begin
 if new.mmv_id is not null then
  select * into strict v from public.catalog_mmvs where id=new.mmv_id;
  if v.status<>'ACTIVE' or v.official_version_label is null or public.qa_s28f_key(v.brand)<>public.qa_s28f_key(new.brand)
   or (public.qa_legacy_mmv_label(v.model)<>public.qa_legacy_mmv_label(new.model) and not exists(select from public.qa_canonical_model_aliases ma
    where ma.model_id=v.model_id and ma.status='CONFIRMED' and public.qa_legacy_mmv_label(ma.alias)=public.qa_legacy_mmv_label(new.model)))
   or (public.qa_legacy_mmv_label(v.official_version_label)<>public.qa_legacy_mmv_label(new.version) and not exists(
    select from public.mmv_aliases a where a.canonical_mmv_id=v.id and a.status='CONFIRMED' and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(new.version)))
  then
   if tg_op='UPDATE' and new.mmv_id is not distinct from old.mmv_id then new.mmv_id:=null;
   else raise exception 'MMV_PRODUCT_INCOMPATIBLE';end if;
  end if;
 end if;
 return new;
end $$;
create trigger qa_canonical_product_identity before insert or update on public.products for each row execute function public.qa_canonical_product_guard();

alter table public.qa_mmv_resolution_decisions alter column finding_id drop not null;
alter table public.qa_mmv_resolution_decisions alter column mmv_id drop not null;
alter table public.qa_mmv_resolution_decisions add column model_id uuid references public.catalog_models(id);
alter table public.qa_mmv_resolution_decisions add column watcher_candidate_id uuid references public.watcher_candidates(id);
alter table public.qa_mmv_resolution_decisions add column catalog_model_ref uuid references public.catalog_models(id);
alter table public.qa_mmv_resolution_decisions add column identity_level text not null default 'MMV' check(identity_level in('MM','MMV'));
alter table public.qa_mmv_resolution_decisions drop constraint qa_mmv_resolution_decisions_action_check;
alter table public.qa_mmv_resolution_decisions add constraint qa_mmv_resolution_decisions_action_check check(action in('LINK','CREATE','REJECT'));
create unique index qa_identity_watcher_decision on public.qa_mmv_resolution_decisions(watcher_candidate_id,scope_key) where watcher_candidate_id is not null;
create unique index qa_identity_model_scope on public.qa_mmv_resolution_decisions(catalog_model_ref,scope_key) where catalog_model_ref is not null;
alter table public.agent_review_cases drop constraint agent_review_cases_source_kind_check;
alter table public.agent_review_cases add constraint agent_review_cases_source_kind_check check(source_kind in('AGENT_PLATFORM','WATCHER','CATALOG_MODEL'));
alter table public.agent_decision_events drop constraint agent_decision_events_canonical_kind_check;
alter table public.agent_decision_events add constraint agent_decision_events_canonical_kind_check check(canonical_kind in('BRAND','MM','MMV','SPEC_FIELD','SCALE_OPTION'));

create function public.qa_canonical_finding_identities(f public.agent_findings) returns jsonb
language sql stable set search_path='' as $$
 select case when jsonb_array_length(coalesce(f.proposal->'identities','[]'))>0 then f.proposal->'identities'
 when jsonb_array_length(coalesce(f.payload->'resolvedVariants','[]'))>0 then
  (select jsonb_agg(v||jsonb_build_object('identityKey','resolved-variant:'||(n-1)) order by n) from jsonb_array_elements(f.payload->'resolvedVariants') with ordinality a(v,n))
 else '[]'::jsonb end
$$;

create or replace function public.qa_mmv_resolution_context(p_finding uuid,p_identity_key text,p_actor uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare f public.agent_findings;r public.agent_runs;pr public.products;w public.watcher_candidates;cm public.catalog_models;canon jsonb;
 item jsonb;proposed jsonb;current_identity jsonb;evidence jsonb;scope text;pid text;token text;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 select * into f from public.agent_findings where id=p_finding;
 if not found then
  select * into w from public.watcher_candidates where id=p_finding;
  if w.id is null then
   select * into strict cm from public.catalog_models where id=p_finding and status='ACTIVE';
   select coalesce(jsonb_agg(jsonb_build_array(id,official_version_label,updated_at) order by id),'[]') into canon from public.catalog_mmvs where model_id=cm.id;
   select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'url',s.source_url,'title','Fonte oficial','excerpt',left(s.semantic_document->>'text',1000),'fingerprint',coalesce(s.semantic_document->>'fingerprint',s.normalized_sha256,s.content_sha256))),'[]') into evidence from(
    select * from public.agent_source_snapshots where public.qa_s28f_key(brand)=public.qa_s28f_key(cm.brand) and semantic_document is not null
     and position(regexp_replace(public.qa_legacy_mmv_label(cm.model),'[^a-z0-9]','','g') in regexp_replace(lower(source_url),'[^a-z0-9]','','g'))>0
    order by observed_at desc limit 3) s;
   token:=md5(jsonb_build_array(to_jsonb(cm),canon,(select coalesce(jsonb_agg(x order by x::text),'[]') from(
    select distinct jsonb_build_array(e->>'url',e->>'fingerprint') x from jsonb_array_elements(evidence)e)t))::text);
   if exists(select from public.qa_mmv_resolution_decisions where catalog_model_ref=cm.id and scope_key='catalog-model:'||cm.id||':'||token)
   then raise exception 'MMV_REVIEW_NOT_ACTIVE';end if;
   proposed:=jsonb_build_object('brand',cm.brand,'model',cm.model,'version','','powertrain',null,'propulsion',null,'bodyStyle',null);
   return jsonb_build_object('findingId',cm.id,'findingFingerprint',token,'scopeKey','catalog-model:'||cm.id||':'||token,'contextToken',token,
    'product',null,'agentIdentity',proposed,'currentIdentity',proposed,'evidence',evidence,'identityLevel','MM','sourceKind','CATALOG_MODEL','staleFinding',false);
  end if;
  if w.status='DISMISSED' then raise exception 'MMV_REVIEW_NOT_ACTIVE';end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'assertion',e.assertion,'note',e.note,'revisionId',e.revision_id) order by e.id),'[]') into evidence from public.watcher_candidate_evidence e where candidate_id=w.id;
  proposed:=jsonb_build_object('brand',w.brand,'model',coalesce(w.model_hint,''),'version','','powertrain',null,'propulsion',null,'bodyStyle',null);
  return jsonb_build_object('findingId',w.id,'findingFingerprint',md5(jsonb_build_array(w.identity_key,w.version,evidence)::text),
   'scopeKey','watcher:'||w.id||':'||w.version,'contextToken',md5(jsonb_build_array(to_jsonb(w),evidence)::text),
   'product',null,'agentIdentity',proposed,'currentIdentity',proposed,'evidence',evidence,'identityLevel','MM','sourceKind','WATCHER','staleFinding',false);
 end if;
 perform public.qa_review_assert_active('FINDING',p_finding);
 select * into strict r from public.agent_runs where id=f.run_id;
 if r.status<>'COMPLETED' or r.market<>'BR' or r.agent_type not in('MMV_DISCOVERY','PRODUCT_YEAR','BRAND_CONNECTOR')
  or f.finding_type not in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV','POSSIBLE_NEW_MMV','PRODUCT_YEAR_CONFLICT')
  or f.payload->>'reasonCode'='GENERATION_CHANGE_REVIEW' then raise exception 'MMV_FINDING_NOT_ELIGIBLE';end if;
 if p_identity_key is not null then
  select v into item from jsonb_array_elements(public.qa_canonical_finding_identities(f))v where v->>'identityKey'=p_identity_key;
  if item is null then raise exception 'MMV_IDENTITY_SCOPE_INVALID';end if;
 elsif jsonb_array_length(public.qa_canonical_finding_identities(f))>0 then item:=public.qa_canonical_finding_identities(f)->0;
 end if;
 proposed:=jsonb_build_object('brand',coalesce(item->>'brand',f.subject->>'brand',r.brand),
  'model',coalesce(item->>'model',f.subject->>'model',f.payload#>>'{structuredCandidate,model}'),
  'version',coalesce(item->>'officialVersionLabel',f.subject->>'officialVersionLabel',f.subject->>'version',''),
  'powertrain',coalesce(item->>'powertrainLabel',f.payload#>>'{structuredCandidate,powertrainLabel}'),
  'propulsion',coalesce(item->>'propulsion',f.payload#>>'{structuredCandidate,propulsion}'),
  'bodyStyle',coalesce(item->>'bodyStyle',f.payload#>>'{structuredCandidate,bodyStyle}'));
 pid:=coalesce(f.subject->>'productId',f.proposal->>'productId');
 if pid ~ '^[1-9][0-9]*$' then
  select * into strict pr from public.products where id=pid::bigint;
  if not pr.is_active then raise exception 'MMV_PRODUCT_INACTIVE';end if;
  if pr.mmv_id is not null then raise exception 'MMV_PRODUCT_ALREADY_LINKED';end if;
  scope:='product:'||pid;current_identity:=proposed||jsonb_build_object('brand',pr.brand,'model',pr.model,'version',pr.version);
 else scope:='identity:'||coalesce(item->>'identityKey',f.subject_key,f.id::text);current_identity:=proposed;end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'url',e.source_url,'title',e.title,'excerpt',e.excerpt,
  'fingerprint',e.evidence_fingerprint,'sourceType',e.source_type) order by e.id),'[]') into evidence from public.agent_evidence e where e.finding_id=f.id;
 token:=md5(jsonb_build_array(f.fingerprint,scope,to_jsonb(pr),item,evidence)::text);
 return jsonb_build_object('findingId',f.id,'findingFingerprint',f.fingerprint,'scopeKey',scope,'contextToken',token,
  'product',case when pr.id is null then null else jsonb_build_object('id',pr.id::text,'brand',pr.brand,'model',pr.model,'version',pr.version,'modelYear',pr.model_year,'updatedAt',pr.updated_at) end,
  'agentIdentity',proposed,'currentIdentity',current_identity,'evidence',evidence,'identityLevel',case when nullif(current_identity->>'version','') is null then 'MM' else 'MMV' end,
  'sourceKind','AGENT_PLATFORM','staleFinding',false,'selectedIdentityKey',item->>'identityKey',
  'availableIdentities',(select coalesce(jsonb_agg(jsonb_build_object('key',i->>'identityKey','label',concat_ws(' · ',i->>'brand',i->>'model',i->>'officialVersionLabel'))),'[]') from jsonb_array_elements(public.qa_canonical_finding_identities(f))i));
end $$;

create or replace function public.qa_mmv_resolution_search(p_finding uuid,p_identity_key text,p_actor uuid,p_identity jsonb,p_query text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor);
 return public.qa_canonical_identity_search(p_identity,p_query);
end $$;

create or replace function public.qa_mmv_resolution_commit(p_finding uuid,p_identity_key text,p_actor uuid,p_command jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare ctx jsonb;f public.agent_findings;pr public.products;w public.watcher_candidates;
 prev public.qa_mmv_resolution_decisions;idn jsonb;applied jsonb;receipt jsonb;source jsonb;
 c public.agent_review_cases;eid uuid;rid uuid:=gen_random_uuid();hash text;act text:=p_command->>'action';mid uuid;model_id uuid;lvl text;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if act not in('LINK','CREATE','REJECT') then raise exception 'MMV_IDENTITY_INVALID';end if;
 hash:=md5(jsonb_build_array(p_finding,p_identity_key,p_actor,p_command-'idempotencyKey')::text);
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into prev from public.qa_mmv_resolution_decisions where idempotency_key=(p_command->>'idempotencyKey')::uuid;
 if found then
  if prev.command_fingerprint<>hash or prev.actor_id<>p_actor then raise exception 'MMV_IDEMPOTENCY_CONFLICT';end if;
  return prev.receipt||'{"replayed":true}';
 end if;
 select * into f from public.agent_findings where id=p_finding for update;
 if f.id is null then
  select * into w from public.watcher_candidates where id=p_finding for update;
  if w.id is null then perform 1 from public.catalog_models where id=p_finding for update;end if;
 end if;
 ctx:=public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor);
 if ctx->>'findingFingerprint' is distinct from p_command->>'findingFingerprint' or ctx->>'contextToken' is distinct from p_command->>'contextToken'
 then raise exception 'MMV_REVIEW_STALE';end if;
 if ctx->'product'<>'null'::jsonb then
  select * into strict pr from public.products where id=(ctx#>>'{product,id}')::bigint for update;
  if public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor)->>'contextToken' is distinct from p_command->>'contextToken' then raise exception 'MMV_REVIEW_STALE';end if;
 end if;
 idn:=p_command->'identity';
 lvl:=case when nullif(btrim(idn->>'version'),'') is null then 'MM' else 'MMV' end;
 if pr.id is not null and lvl='MM' then raise exception 'MMV_COMMERCIAL_VERSION_REQUIRED';end if;
 source:=jsonb_build_object('origin',case when w.id is null then 'OPERATOR_REVIEW' else 'WATCHER_REVIEW' end,
  'findingId',f.id,'watcherCandidateId',w.id,'identityKey',p_identity_key,'contextToken',ctx->>'contextToken',
  'references',ctx->'evidence','basis','OPERATOR_IDENTITY_DECISION','documentaryVerification','NOT_AUTOMATIC');
 if act<>'REJECT' then
  if length(btrim(coalesce(idn->>'brand',''))) not between 1 and 120 or length(btrim(coalesce(idn->>'model',''))) not between 1 and 200
   or (lvl='MMV' and length(btrim(idn->>'version')) not between 1 and 200) then raise exception 'MMV_IDENTITY_INVALID';end if;
  applied:=public.qa_canonical_identity_apply(idn,act,(p_command->>'mmvId')::uuid,p_actor,source,(p_command->>'idempotencyKey')::uuid);
  mid:=(applied->>'mmvId')::uuid;model_id:=(applied->>'modelId')::uuid;
 end if;
 receipt:=coalesce(applied,'{}')||jsonb_build_object('decisionId',rid,'action',act,'findingId',p_finding,'productId',pr.id::text,
  'productReused',pr.id is not null,'previousProductIdentity',ctx->'product','agentIdentity',ctx->'agentIdentity',
  'dependencies',case when act='REJECT' or lvl='MM' then '{}'::jsonb else jsonb_build_object('FIPE','REEVALUATE_ON_PLANNER','MY','REEVALUATE_ON_PLANNER','SPEC','REEVALUATE_ON_PLANNER','PRICE','REEVALUATE_ON_PLANNER') end);
 insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
 values('s28:canonical:'||p_finding||':'||md5(ctx->>'scopeKey'),'MMV_AMBIGUOUS',ctx->>'sourceKind',p_finding::text,ctx->>'findingFingerprint',coalesce(f.created_at,w.created_at,clock_timestamp()),'WAITING') returning * into c;
 insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,action,resulting_status,actor_id,idempotency_key,canonical_kind,canonical_target_ref,effect_receipt)
 values(c.id,c.revision,ctx->>'findingFingerprint',case act when 'LINK' then 'MERGE' when 'CREATE' then 'APPROVE' else 'REJECT' end,
  case when act='REJECT' then 'REJECTED' else 'APPROVED' end,p_actor,'s28:canonical:'||(p_command->>'idempotencyKey'),lvl,
  coalesce(mid,model_id)::text,receipt) returning id into eid;
 if pr.id is not null and act<>'REJECT' then
  if exists(select from public.products where id<>pr.id and mmv_id=mid and model_year=pr.model_year) then raise exception 'MMV_PRODUCT_CONFLICT';end if;
  update public.products set brand=btrim(idn->>'brand'),model=btrim(idn->>'model'),version=btrim(idn->>'version'),mmv_id=mid where id=pr.id;
  update public.qa_legacy_mmv_reconciliations rec set outcome='EXACT_MATCH',next_at='infinity',receipt=rec.receipt||jsonb_build_object('operatorResolution',rid,'mmvId',mid) where product_id=pr.id;
 end if;
 insert into public.qa_mmv_resolution_decisions(id,idempotency_key,finding_id,watcher_candidate_id,catalog_model_ref,scope_key,finding_fingerprint,context_token,product_id,mmv_id,model_id,identity_level,action,actor_id,command_fingerprint,validated_identity,evidence,case_id,event_id,receipt)
 values(rid,(p_command->>'idempotencyKey')::uuid,f.id,w.id,case when ctx->>'sourceKind'='CATALOG_MODEL' then p_finding end,ctx->>'scopeKey',ctx->>'findingFingerprint',ctx->>'contextToken',pr.id,mid,model_id,lvl,act,p_actor,hash,idn,source,c.id,eid,receipt);
 update public.agent_review_cases set status=case when act='REJECT' then 'REJECTED' else 'APPROVED' end,revision=revision+1,updated_at=now() where id=c.id;
 if w.id is not null then update public.watcher_candidates set status=case when act='REJECT' then 'DISMISSED' else 'EXPECTED_BR' end,version=version+1,updated_at=clock_timestamp() where id=w.id;end if;
 return receipt;
end $$;

create function public.qa_canonical_product_context(p_product bigint,p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare p public.products;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 select * into strict p from public.products where id=p_product;
 return jsonb_build_object('contextToken',md5(to_jsonb(p)::text),'mmvId',p.mmv_id,'modelId',(select model_id from public.catalog_mmvs where id=p.mmv_id),
  'product',jsonb_build_object('brand',p.brand,'model',p.model,'version',p.version,'modelYear',p.model_year));
end $$;

create function public.qa_canonical_product_save(p_product bigint,p_actor uuid,p_input jsonb,p_token text,p_command uuid,p_confirmed boolean,p_target uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare pr public.products;oldrow public.products;a jsonb;idn jsonb;search jsonb;source jsonb;
 prior public.qa_canonical_identity_events;new_id bigint;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into prior from public.qa_canonical_identity_events where command_id=p_command;
 if found then
  if prior.actor_id<>p_actor or prior.source->'input' is distinct from p_input or (prior.source->>'productId')::bigint is distinct from p_product
  then raise exception 'MMV_IDEMPOTENCY_CONFLICT';end if;
  return prior.receipt||jsonb_build_object('productId',prior.receipt->>'productId','replayed',true);
 end if;
 if p_product is not null then
  select * into oldrow from public.products where id=p_product for update;
  if oldrow.id is null then return '{"status":"not_found"}';end if;
  if md5(to_jsonb(oldrow)::text) is distinct from p_token then raise exception 'MMV_REVIEW_STALE';end if;
 end if;
 if not coalesce(p_input->>'modelYear' ~ '^[0-9]{4}$',false) or (p_input->>'modelYear')::int not between 2001 and 2100
  or (p_input->>'isPublic'='true' and p_input->>'isActive'<>'true') then raise exception 'MMV_PRODUCT_MY_REQUIRED';end if;
 idn:=jsonb_build_object('brand',p_input->>'brand','model',p_input->>'model','version',p_input->>'version','powertrain',null,'propulsion',null,'bodyStyle',null);
 if nullif(btrim(idn->>'version'),'') is null then raise exception 'MMV_COMMERCIAL_VERSION_REQUIRED';end if;
 search:=public.qa_canonical_identity_search(idn,'');
 if search->>'status' not in('EXACT','ALIAS') and not coalesce(p_confirmed,false) then raise exception 'MMV_CONFIRMATION_REQUIRED';end if;
 if exists(select from public.products where id is distinct from p_product and public.qa_s28f_key(brand)=public.qa_s28f_key(idn->>'brand')
  and public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(idn->>'model') and public.qa_legacy_mmv_label(version)=public.qa_legacy_mmv_label(idn->>'version')
  and model_year=(p_input->>'modelYear')::int) then return '{"status":"duplicate"}';end if;
 source:=jsonb_build_object('origin','ADMINISTRATIVE_ENTRY','input',p_input,'productId',p_product,'previousIdentity',to_jsonb(oldrow),
  'basis','OPERATOR_IDENTITY_DECISION','documentaryVerification','NOT_AUTOMATIC');
 a:=public.qa_canonical_identity_apply(idn,case when p_target is null then 'ENSURE' else 'LINK' end,p_target,p_actor,source,p_command);
 if exists(select from public.products where id is distinct from p_product and mmv_id=(a->>'mmvId')::uuid and model_year=(p_input->>'modelYear')::int)
 then raise exception 'MMV_PRODUCT_CONFLICT';end if;
 if oldrow.id is null then
  insert into public.products(brand,model,version,model_year,is_active,is_public,mmv_id) values(btrim(idn->>'brand'),btrim(idn->>'model'),btrim(idn->>'version'),
   (p_input->>'modelYear')::int,(p_input->>'isActive')::boolean,(p_input->>'isPublic')::boolean,(a->>'mmvId')::uuid) returning * into pr;
 else
  update public.products set brand=btrim(idn->>'brand'),model=btrim(idn->>'model'),version=btrim(idn->>'version'),
   model_year=(p_input->>'modelYear')::int,is_active=(p_input->>'isActive')::boolean,is_public=(p_input->>'isPublic')::boolean,mmv_id=(a->>'mmvId')::uuid
   where id=oldrow.id returning * into pr;
 end if;
 a:=a||jsonb_build_object('productId',pr.id::text,'status',case when oldrow.id is null then 'created' else 'updated' end);
 update public.qa_canonical_identity_events set product_id=pr.id,receipt=a where command_id=p_command;
 return a;
end $$;

create function public.qa_canonical_mmv_from_approved(p_identity jsonb,p_finding uuid,p_actor uuid)
returns public.catalog_mmvs language plpgsql set search_path='' as $$
declare a jsonb;v public.catalog_mmvs;
begin
 a:=public.qa_canonical_identity_apply(p_identity,'ENSURE',null,p_actor,
  jsonb_build_object('origin','AUTHORIZED_AGENT_APPLY','findingId',p_finding),
  md5(jsonb_build_array('approved-identity',p_finding,p_identity)::text)::uuid);
 if a->>'mmvId' is null then return null;end if;
 select * into strict v from public.catalog_mmvs where id=(a->>'mmvId')::uuid;
 return v;
end $$;

create function public.qa_canonical_observe_legacy_model(a jsonb,p_actor uuid) returns void
language plpgsql set search_path='' as $$
begin
 if exists(select from public.catalog_models where public.qa_s28f_key(brand)=public.qa_s28f_key(a->>'brand')
  and public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(a->>'model')) then return;end if;
 if exists(select from jsonb_array_elements(a->'sources')e where position(public.qa_legacy_mmv_label(a->>'model') in public.qa_legacy_mmv_label(e->>'excerpt'))>0) then
  perform public.qa_canonical_identity_apply(jsonb_build_object('brand',a->>'brand','model',a->>'model','version',''),'ENSURE',null,p_actor,
   jsonb_build_object('origin','LEGACY_MODEL_OFFICIAL_EVIDENCE','productId',a->>'productId','references',a->'sources','basis','MODEL_ONLY'),
   md5(jsonb_build_array('legacy-official-mm',a->>'brand',a->>'model',a->'sources')::text)::uuid);
 end if;
end $$;

-- Reuse the established authorization/evidence checks of the two accepted-proposal APIs.
-- Only the insert/collision section is replaced with the shared canonical service.
do $patch$
declare src text;a integer;b integer;old text;
begin
 src:=replace(pg_get_functiondef('public.apply_catalog_mmvs(uuid,uuid,jsonb,text)'::regprocedure),chr(13),'');
 a:=strpos(src,'    insert into public.catalog_mmvs (');b:=strpos(src,'    if jsonb_typeof(f.payload->''marketReconciliation'')');
 if a=0 or b<=a then raise exception 'CANONICAL_APPLY_API_DRIFT';end if;
 src:=overlay(src placing $new$    existing:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version,
      'bodyStyle',v_body,'powertrain',v_powertrain,'propulsion',v_propulsion),f.id,p_actor);
    if existing.id is null then continue;end if;
$new$ from a for b-a);
 execute src;
 src:=replace(pg_get_functiondef('public.s26_apply_approved_mmv_identity(uuid,text)'::regprocedure),chr(13),'');
 a:=strpos(src,' INSERT INTO public.catalog_mmvs');b:=strpos(src,' RETURN stored;');
 if a=0 or b<=a then raise exception 'CANONICAL_IDENTITY_API_DRIFT';end if;
 src:=overlay(src placing $new$ stored:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',item->>'brand','model',item->>'model',
 'version',item->>'officialVersionLabel','bodyStyle',item->>'bodyStyle','powertrain',item->>'powertrainLabel','propulsion',item->>'propulsion'),f.id,receipt.reviewed_by);
$new$ from a for b-a);
 execute src;
 src:=pg_get_functiondef('public.qa_legacy_mmv_assess(bigint)'::regprocedure);
 old:=$old$  yr:=exists(select from public.catalog_mmv_model_years$old$;
 if strpos(src,old)=0 then raise exception 'CANONICAL_LEGACY_PROVENANCE_DRIFT';end if;
 src:=replace(src,old,$new$  proven:=proven or exists(select from public.qa_canonical_identity_events e where e.mmv_id=m.id);
$new$||old);
 old:=$old$elsif m.id is not null and proven and yr and public.qa_s28b_fipe_proposal(m.id)->>'reviewBlocked'='false'$old$;
 if strpos(src,old)=0 then raise exception 'CANONICAL_LEGACY_MY_COUPLING_DRIFT';end if;
 src:=replace(src,old,'elsif m.id is not null and proven');
 src:=replace(src,'''PROVEN_CANONICAL_IDENTITY_AND_MY''','''PROVEN_CANONICAL_IDENTITY''');
 execute src;
 src:=pg_get_functiondef('public.qa_legacy_mmv_tick(public.qa_execution_policy_revisions)'::regprocedure);
 old:=$old$   a:=public.qa_legacy_mmv_assess(pr.id);$old$;
 if strpos(src,old)=0 then raise exception 'CANONICAL_LEGACY_MM_OBSERVATION_DRIFT';end if;
 src:=replace(src,old,old||chr(10)||'   perform public.qa_canonical_observe_legacy_model(a,p.actor_id);');
 execute src;
 -- Historical model-only entries cannot enter FIPE/MY as if they had a commercial version.
 src:=pg_get_viewdef('public.agent_my_launch_eligibility'::regclass,true);
 src:=regexp_replace(src,';[[:space:]]*$','');
 execute 'create or replace view public.agent_my_launch_eligibility with (security_invoker=true) as '||src||' and m.official_version_label is not null';
end $patch$;

-- The established apply API becomes a checked privileged command over private primitives.
-- ACL remains service-only; actor, immutable finding, fingerprint, proof and job checks stay in place.
do $boundary$
declare src text;old text;a integer;b integer;
begin
 src:=replace(pg_get_functiondef('public.apply_catalog_mmvs(uuid,uuid,jsonb,text)'::regprocedure),chr(13),'');
 src:=replace(src,' LANGUAGE plpgsql',' LANGUAGE plpgsql SECURITY DEFINER');
 src:=replace(src,'begin'||chr(10),'begin'||chr(10)||' perform public.qa_mmv_resolution_actor(p_actor);'||chr(10));
 src:=replace(src,' perform public.qa_review_assert_active(''FINDING'',p_finding_id);',' if p_finding_id is not null then perform public.qa_review_assert_active(''FINDING'',p_finding_id);end if;');
 src:=replace(src,'current_user<>''service_role''','current_setting(''role'',true)<>''service_role''');
 src:=replace(src,chr(10)||'declare'||chr(10),chr(10)||'declare'||chr(10)||' auto_effect_kind text;'||chr(10));
 src:=replace(src,'auto_reused:=auto_reused+1;','auto_reused:=auto_reused+1;auto_effect_kind:=''REUSED'';');
 src:=replace(src,'auto_created:=auto_created+1;','auto_created:=auto_created+1;auto_effect_kind:=''CREATED'';');
 src:=replace(src,'case when item->>''resolvedMmvId'' is not null then ''REUSED'' else ''CREATED'' end','auto_effect_kind');
 src:=replace(src,'existing.brand<>v_brand or existing.model<>v_model or existing.official_version_label is distinct from v_version','false');
 old:=$old$      select * into existing from public.catalog_mmvs
        where market=v_market and identity_key=v_identity_key for update;$old$;
 if strpos(src,old)=0 then raise exception 'CANONICAL_AUTOMATIC_REUSE_DRIFT';end if;
 src:=replace(src,old,$new$      select * into existing from public.catalog_mmvs where id=(select (x->>'id')::uuid
       from jsonb_array_elements(public.qa_canonical_identity_search(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version),'')->'matches')x
       where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS') limit 1) for update;$new$);
 a:=strpos(src,'        insert into public.catalog_mmvs(');
 b:=strpos(substr(src,a),'returning * into existing;');
 if a=0 or b=0 then raise exception 'CANONICAL_AUTOMATIC_APPLY_DRIFT';end if;
 src:=overlay(src placing $new$        existing:=public.qa_canonical_mmv_from_approved(jsonb_build_object('brand',v_brand,'model',v_model,'version',v_version),f.id,p_actor);$new$
  from a for b-1+length('returning * into existing;'));
 execute src;
end $boundary$;

create table public.qa_canonical_run_progress(
 run_id uuid primary key references public.agent_runs(id),cursor_id uuid,last_at timestamptz,next_at timestamptz not null default now(),
 attempts integer not null default 0,receipt jsonb not null default '{}'
);
alter table public.qa_canonical_run_progress enable row level security;
revoke all on public.qa_canonical_run_progress from public,anon,authenticated,service_role;
grant select on public.qa_canonical_run_progress to service_role;
create index qa_canonical_run_due on public.qa_canonical_run_progress(next_at,run_id);

create function public.qa_canonical_run_dirty() returns trigger language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
 if tg_table_name='agent_runs' then rid:=new.id;
 else select run_id into rid from public.agent_findings where id=new.finding_id;end if;
 if exists(select from public.agent_runs where id=rid and status='COMPLETED' and market='BR' and agent_type in('MMV_DISCOVERY','BRAND_CONNECTOR')) then
  insert into public.qa_canonical_run_progress(run_id,next_at) values(rid,now()) on conflict(run_id) do update set next_at=now(),cursor_id=null,receipt='{}',attempts=0;
 end if;
 return new;
end $$;
create trigger qa_canonical_run_completed after insert or update of status on public.agent_runs for each row execute function public.qa_canonical_run_dirty();
create trigger qa_canonical_evidence_ready after insert on public.agent_evidence for each row execute function public.qa_canonical_run_dirty();

create table public.qa_canonical_model_checks(
 model_id uuid primary key references public.catalog_models(id),next_at timestamptz not null default now(),
 checked_at timestamptz,status text not null default 'PENDING',attempts integer not null default 0,
 evidence_version text,receipt jsonb not null default '{}'
);
alter table public.qa_canonical_model_checks enable row level security;
revoke all on public.qa_canonical_model_checks from public,anon,authenticated,service_role;
grant select on public.qa_canonical_model_checks to service_role;

create function public.qa_canonical_cached_gaps(p public.qa_execution_policy_revisions) returns void
language plpgsql set search_path='' as $$
declare m public.catalog_models;s public.agent_source_snapshots;item jsonb;result jsonb;count_applied integer:=0;
 refs jsonb:='[]';jid uuid;rid uuid;next_due timestamptz;finger text;started timestamptz:=clock_timestamp();
begin
 if p.paused or p.mode<>'SUPERVISED' or p.actor_id is null or p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or not exists(select from public.qa_budget_policy where singleton and enabled)
  or exists(select from public.agent_jobs where status='RUNNING') then return;end if;
 -- Select the small canonical gap before inspecting documents/vehicle arrays.
 select cm.* into m from public.catalog_models cm left join public.qa_canonical_model_checks c on c.model_id=cm.id
 where cm.status='ACTIVE' and coalesce(c.next_at,'-infinity')<=now()
  and public.qa_s28_brand_policy_reason(p,cm.brand,'MMV_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
  and exists(select from public.qa_s28e_windows w where w.agent='MMV_DISCOVERY' and w.brand=public.qa_s28f_key(cm.brand)
    and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
  and (not exists(select from public.catalog_mmvs v where v.model_id=cm.id and v.status='ACTIVE' and v.official_version_label is not null)
   or exists(select from public.products pr where pr.is_active and pr.mmv_id is null and public.qa_s28f_key(pr.brand)=public.qa_s28f_key(cm.brand)
    and public.qa_legacy_mmv_label(pr.model)=public.qa_legacy_mmv_label(cm.model)))
 order by coalesce(c.checked_at,'-infinity'),cm.id limit 1 for update of cm skip locked;
 if m.id is null then return;end if;
 select coalesce(min(next_at),now()+interval '6 hours') into next_due from public.qa_s28e_windows where brand=public.qa_s28f_key(m.brand) and agent='MMV_DISCOVERY' and next_at>now();
 begin
  -- Reuse the established semantic-document contract; unchanged official pages remain eligible.
  for s in select * from public.agent_source_snapshots where market='BR' and public.qa_s28f_key(brand)=public.qa_s28f_key(m.brand)
   and http_status=200 and semantic_document->>'revision'='28G.1'
   and position(regexp_replace(public.qa_legacy_mmv_label(m.model),'[^a-z0-9]','','g') in regexp_replace(lower(source_url),'[^a-z0-9]','','g'))>0
   order by observed_at desc limit 3 loop
   if clock_timestamp()-started>interval '500 milliseconds' then exit;end if;
   if not exists(select from public.brand_connectors bc join public.brand_connector_targets bt on bt.id=bc.target_id cross join lateral unnest(bc.allowed_domains) domain
    where bc.status='ACTIVE' and bt.market='BR' and public.qa_s28f_key(bt.brand)=public.qa_s28f_key(m.brand)
     and (lower(split_part(s.source_url,'/',3))=lower(domain) or lower(split_part(s.source_url,'/',3)) like '%.'||lower(domain))) then continue;end if;
   refs:=refs||jsonb_build_array(jsonb_build_array(s.id,s.content_sha256));
   for item in select value from jsonb_array_elements(coalesce(s.semantic_document->'vehicles','[]')) limit 10 loop
    if public.qa_legacy_mmv_label(item->>'model')<>public.qa_legacy_mmv_label(m.model) or nullif(btrim(item->>'version'),'') is null
     or item->>'version' in('ICE','MHEV','HEV','PHEV','BEV')
     or not (item->>'locator'='schema.org/Vehicle' or item->>'locator' like 'tabpanel:%' or item->>'locator' like 'price-heading:%')
     or position(public.qa_legacy_mmv_label(item->>'version') in public.qa_legacy_mmv_label(item->>'excerpt'))=0
     or position(public.qa_legacy_mmv_label(item->>'version') in public.qa_legacy_mmv_label(s.semantic_document->>'text'))=0
    then continue;end if;
    -- Rejections suppress the identical observed proposal; source fingerprints control new evidence.
    if exists(select from public.qa_mmv_resolution_decisions d where d.action='REJECT'
     and public.qa_s28f_key(d.validated_identity->>'brand')=public.qa_s28f_key(m.brand)
     and public.qa_legacy_mmv_label(d.validated_identity->>'model')=public.qa_legacy_mmv_label(m.model)
     and public.qa_legacy_mmv_label(d.validated_identity->>'version')=public.qa_legacy_mmv_label(item->>'version')
     and position(coalesce(s.semantic_document->>'fingerprint',s.normalized_sha256,s.content_sha256) in d.evidence::text)>0) then continue;end if;
    result:=public.qa_canonical_identity_apply(jsonb_build_object('brand',m.brand,'model',m.model,'version',item->>'version'),
     'ENSURE',null,p.actor_id,jsonb_build_object('origin','OFFICIAL_SEMANTIC_SOURCE','snapshotId',s.id,'sourceUrl',s.source_url,
      'contentSha256',s.content_sha256,'locator',item->>'locator','excerpt',item->>'excerpt','basis','EXPLICIT_COMMERCIAL_LABEL'),
     md5(jsonb_build_array('cached-canonical',m.id,s.id,item->>'version',s.content_sha256)::text)::uuid);
    count_applied:=count_applied+1;
   end loop;
  end loop;
  finger:=md5(jsonb_build_array(m.id,refs)::text);
  if not exists(select from public.agent_jobs where input->>'provider'='canonical-cached-evidence' and input->>'scope'=finger) then
   insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,created_by)
   values(gen_random_uuid(),'MMV_DISCOVERY','COMPLETED','BR',m.brand,'canonical-cached-evidence','DETERMINISTIC_CANONICAL_GAP','28.IDENTITY',now(),clock_timestamp(),
    jsonb_build_object('modelId',m.id,'snapshots',refs),jsonb_build_object('canonicalApplied',count_applied,'providerCalls',0,'state',case when count_applied=0 then 'AWAITING_SOURCE' else 'APPLIED' end),p.actor_id) returning id into rid;
   insert into public.agent_jobs(job_type,status,market,brand,created_by,run_id,claimed_at,completed_at,input)
   values('MMV_DISCOVERY','COMPLETED','BR',m.brand,p.actor_id,rid,now(),clock_timestamp(),jsonb_build_object('provider','canonical-cached-evidence','scope',finger,'modelId',m.id,
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','policyRevision',p.version,'maximumProviderCalls',0,'maximumUsd',0,'reason','CANONICAL_MODEL_GAP'))) returning id into jid;
  end if;
  insert into public.qa_canonical_model_checks(model_id,next_at,checked_at,status,evidence_version,receipt)
  values(m.id,next_due,clock_timestamp(),case when count_applied=0 then 'AWAITING_SOURCE' else 'APPLIED' end,finger,jsonb_build_object('runId',rid,'jobId',jid,'applied',count_applied,'providerCalls',0))
  on conflict(model_id) do update set next_at=excluded.next_at,checked_at=excluded.checked_at,status=excluded.status,evidence_version=excluded.evidence_version,receipt=excluded.receipt,attempts=0;
 exception when query_canceled or others then
  insert into public.qa_canonical_model_checks(model_id,next_at,checked_at,status,attempts,receipt) values(m.id,now()+interval '1 hour',clock_timestamp(),'BACKOFF',1,jsonb_build_object('sqlstate',sqlstate))
  on conflict(model_id) do update set next_at=case when qa_canonical_model_checks.attempts>=2 then 'infinity'::timestamptz else now()+interval '1 hour' end,
   checked_at=clock_timestamp(),status='BACKOFF',attempts=least(3,qa_canonical_model_checks.attempts+1),receipt=excluded.receipt;
 end;
end $$;

create function public.qa_canonical_identity_tick(p public.qa_execution_policy_revisions) returns void
language plpgsql set search_path='' as $$
declare progress public.qa_canonical_run_progress;r public.agent_runs;f public.agent_findings;item jsonb;idn jsonb;
 refs jsonb;source jsonb;result jsonb;valid boolean;last_id uuid;started timestamptz:=clock_timestamp();
begin
 if p.paused or p.mode<>'SUPERVISED' or p.actor_id is null or p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or not exists(select from public.qa_budget_policy where singleton and enabled) then return;end if;
 for progress in select * from public.qa_canonical_run_progress where next_at<=now() order by next_at,run_id limit 2 for update skip locked loop
  select * into r from public.agent_runs where id=progress.run_id;
  if public.qa_s28_brand_policy_reason(p,r.brand,case when r.agent_type='BRAND_CONNECTOR' then 'BRAND_CONNECTOR' else 'MMV_DISCOVERY' end,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   then update public.qa_canonical_run_progress set next_at=now()+interval '6 hours' where run_id=r.id;continue;end if;
  begin
   last_id:=null;result:=null;
   for f in select * from public.agent_findings where run_id=r.id and (progress.cursor_id is null or id>progress.cursor_id or id::text=progress.receipt->>'partialFinding') order by id limit 5 loop
    if clock_timestamp()-started>interval '700 milliseconds' then exit;end if;
    last_id:=f.id;
    if not public.qa_review_active('FINDING',f.id) or f.finding_type not in('NEW_MODEL','NEW_VERSION','MMV_MATCHED') then continue;end if;
    if coalesce(f.payload->>'reasonCode','') ~ '(AMBIGUOUS|CONFLICT|GENERATION)' then continue;end if;
    select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'url',e.source_url,'excerpt',e.excerpt)),'[]') into refs
    from public.agent_evidence e where finding_id=f.id and e.source_url like 'https://%' and e.source_type in('MODEL_PAGE','CONFIGURATOR','TECHNICAL_SHEET','BROCHURE','PRESS_RELEASE')
     and exists(select from public.brand_connectors bc join public.brand_connector_targets bt on bt.id=bc.target_id cross join lateral unnest(bc.allowed_domains) domain
      where bc.status='ACTIVE' and bt.market='BR' and public.qa_s28f_key(bt.brand)=public.qa_s28f_key(r.brand)
       and (lower(split_part(e.source_url,'/',3))=lower(domain) or lower(split_part(e.source_url,'/',3)) like '%.'||lower(domain)));
    if jsonb_array_length(refs)=0 then continue;end if;
    for item in select value from jsonb_array_elements(case when jsonb_array_length(public.qa_canonical_finding_identities(f))>0 then public.qa_canonical_finding_identities(f)
     else jsonb_build_array(coalesce(nullif(f.payload->'structuredCandidate','null'::jsonb),f.subject)) end)
     offset case when progress.receipt->>'partialFinding'=f.id::text then coalesce((progress.receipt->>'partialOffset')::int,0) else 0 end limit 10 loop
     idn:=jsonb_build_object('brand',coalesce(item->>'brand',r.brand),'model',coalesce(item->>'model',f.subject->>'model'),
      'version',coalesce(item->>'officialVersionLabel',''),'powertrain',item->>'powertrainLabel','propulsion',item->>'propulsion','bodyStyle',item->>'bodyStyle');
     valid:=coalesce(f.confidence,0)>=0.95 and coalesce(item->'extractionWarnings',f.payload->'warnings','[]')='[]'::jsonb
      and public.qa_s28f_key(idn->>'brand')=public.qa_s28f_key(r.brand)
      and exists(select from jsonb_array_elements(refs)e where position(public.qa_legacy_mmv_label(idn->>'model') in public.qa_legacy_mmv_label(e->>'excerpt'))>0
       and (idn->>'version'='' or position(public.qa_legacy_mmv_label(idn->>'version') in public.qa_legacy_mmv_label(e->>'excerpt'))>0));
     if not valid or idn->>'version' in('ICE','MHEV','HEV','PHEV','BEV') then continue;end if;
     if exists(select from public.qa_mmv_resolution_decisions d where d.action='REJECT'
      and public.qa_s28f_key(d.validated_identity->>'brand')=public.qa_s28f_key(idn->>'brand')
      and public.qa_legacy_mmv_label(d.validated_identity->>'model')=public.qa_legacy_mmv_label(idn->>'model')
      and public.qa_legacy_mmv_label(d.validated_identity->>'version')=public.qa_legacy_mmv_label(idn->>'version')
      and (select md5(coalesce(jsonb_agg(x order by x::text),'[]')::text) from(select distinct jsonb_build_array(e->>'url',e->>'excerpt')x from jsonb_array_elements(coalesce(d.evidence->'references','[]'))e)t)
        =(select md5(coalesce(jsonb_agg(x order by x::text),'[]')::text) from(select distinct jsonb_build_array(e->>'url',e->>'excerpt')x from jsonb_array_elements(refs)e)t)) then continue;end if;
     source:=jsonb_build_object('origin','AUTHORIZED_AGENT_PROOF','findingId',f.id,'runId',r.id,'identityKey',item->>'identityKey','references',refs,'basis','EXPLICIT_OFFICIAL_IDENTITY');
     result:=public.qa_canonical_identity_apply(idn,'ENSURE',null,p.actor_id,source,md5(jsonb_build_array('agent-proof',f.id,idn,refs)::text)::uuid);
    end loop;
    if jsonb_array_length(public.qa_canonical_finding_identities(f))>(case when progress.receipt->>'partialFinding'=f.id::text then coalesce((progress.receipt->>'partialOffset')::int,0) else 0 end)+10 then
     update public.qa_canonical_run_progress set cursor_id=f.id,next_at=now()+interval '1 minute',last_at=clock_timestamp(),attempts=0,
      receipt=jsonb_build_object('partialFinding',f.id,'partialOffset',(case when progress.receipt->>'partialFinding'=f.id::text then coalesce((progress.receipt->>'partialOffset')::int,0) else 0 end)+10,'providerCalls',0) where run_id=r.id;
     return;
    end if;
   end loop;
   update public.qa_canonical_run_progress set cursor_id=coalesce(last_id,cursor_id),last_at=clock_timestamp(),attempts=0,
    next_at=case when exists(select from public.agent_findings where run_id=r.id and (coalesce(last_id,progress.cursor_id) is null or id>coalesce(last_id,progress.cursor_id))) then now()+interval '1 minute' else 'infinity'::timestamptz end,
    receipt=jsonb_build_object('lastIdentity',result,'providerCalls',0) where run_id=r.id;
  exception when query_canceled or others then
   update public.qa_canonical_run_progress set attempts=least(3,attempts+1),next_at=case when attempts>=2 then 'infinity'::timestamptz else now()+interval '1 hour' end,
    receipt=jsonb_build_object('state','BACKOFF','sqlstate',sqlstate) where run_id=r.id;
  end;
 end loop;
end $$;

create function public.qa_canonical_watcher_model() returns trigger language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions;e public.watcher_candidate_evidence;
begin
 if new.status<>'EXPECTED_BR' or nullif(btrim(new.model_hint),'') is null then return new;end if;
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into e from public.watcher_candidate_evidence where candidate_id=new.id and actor_id is not null order by created_at desc limit 1;
 if e.id is null or p.paused or p.mode<>'SUPERVISED' then return new;end if;
 perform public.qa_canonical_identity_apply(jsonb_build_object('brand',new.brand,'model',new.model_hint,'version',''),'ENSURE',null,e.actor_id,
  jsonb_build_object('origin','WATCHER_CONFIRMED_MM','candidateId',new.id,'evidenceId',e.id),md5(jsonb_build_array('watcher-mm',new.id,e.id)::text)::uuid);
 return new;
end $$;
create trigger qa_canonical_watcher_confirmed after insert or update on public.watcher_candidates for each row execute function public.qa_canonical_watcher_model();

-- Evidence commonly arrives after the candidate: confirmation must work in either order.
create function public.qa_canonical_watcher_evidence() returns trigger language plpgsql security definer set search_path='' as $$
declare w public.watcher_candidates;p public.qa_execution_policy_revisions;
begin
 select * into w from public.watcher_candidates where id=new.candidate_id;
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 if w.status='EXPECTED_BR' and nullif(btrim(w.model_hint),'') is not null and new.actor_id is not null and not p.paused and p.mode='SUPERVISED' then
  perform public.qa_canonical_identity_apply(jsonb_build_object('brand',w.brand,'model',w.model_hint,'version',''),'ENSURE',null,new.actor_id,
   jsonb_build_object('origin','WATCHER_CONFIRMED_MM','candidateId',w.id,'evidenceId',new.id),md5(jsonb_build_array('watcher-mm',w.id,new.id)::text)::uuid);
 end if;
 return new;
end $$;
create trigger qa_canonical_watcher_evidence_confirmed after insert on public.watcher_candidate_evidence for each row execute function public.qa_canonical_watcher_evidence();

create function public.qa_canonical_watcher_rejection_guard() returns trigger language plpgsql set search_path='' as $$
begin
 if old.status='DISMISSED' and new.status<>'DISMISSED' and (new.brand,new.model_hint,new.project_code,new.aliases) is not distinct from(old.brand,old.model_hint,old.project_code,old.aliases)
  and not exists(select from public.watcher_candidate_evidence where candidate_id=old.id and created_at>old.updated_at)
 then new.status:='DISMISSED';new.version:=old.version;end if;
 return new;
end $$;
create trigger qa_canonical_watcher_rejection before update on public.watcher_candidates for each row execute function public.qa_canonical_watcher_rejection_guard();

-- Backlog references only: no historical finding, review or source record is rewritten.
insert into public.qa_canonical_run_progress(run_id)
select id from public.agent_runs where status='COMPLETED' and market='BR' and agent_type in('MMV_DISCOVERY','BRAND_CONNECTOR')
 and completed_at>=(select max(archived_at) from public.qa_review_archive_batches where status='APPLIED')
order by completed_at desc limit 20 on conflict do nothing;

do $planner$
declare src text;old text:=$old$    perform public.qa_legacy_mmv_tick(p);$old$;
begin
 src:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 if strpos(src,old)=0 then raise exception 'CANONICAL_PLANNER_HOOK_DRIFT';end if;
 src:=replace(src,old,'    perform public.qa_canonical_identity_tick(p);'||chr(10)||old);
 src:=replace(src,old,old||chr(10)||'    perform public.qa_canonical_cached_gaps(p);');
 execute src;
 src:=pg_get_functiondef('public.qa_review_state(text,uuid)'::regprocedure);
 old:=$old$  select * into f from public.agent_findings where id=ref;$old$;
 if strpos(src,old)=0 then raise exception 'CANONICAL_RESOLUTION_STATE_DRIFT';end if;
 src:=replace(src,old,old||$new$
  if f.id is not null and exists(select from public.qa_canonical_identity_events e where e.source->>'findingId'=f.id::text and e.origin in('AUTHORIZED_AGENT_PROOF','AUTHORIZED_AGENT_APPLY'))
   and ((f.subject->>'productId' is null and coalesce(f.subject->>'officialVersionLabel',f.payload#>>'{structuredCandidate,officialVersionLabel}','')=''
    and jsonb_array_length(public.qa_canonical_finding_identities(f))=0)
    or (exists(select from public.qa_canonical_identity_events e where e.source->>'findingId'=f.id::text and e.mmv_id is not null and e.origin in('AUTHORIZED_AGENT_PROOF','AUTHORIZED_AGENT_APPLY'))
    and not exists(select from jsonb_array_elements(public.qa_canonical_finding_identities(f))i where not exists(
     select from public.qa_canonical_identity_events e where e.source->>'findingId'=f.id::text and e.origin in('AUTHORIZED_AGENT_PROOF','AUTHORIZED_AGENT_APPLY')
      and public.qa_legacy_mmv_label(e.receipt#>>'{requestedIdentity,version}')=public.qa_legacy_mmv_label(i->>'officialVersionLabel')))))
  then return '{"state":"RESOLVED","reason":"CANONICAL_IDENTITY_APPLIED"}';end if;
  if f.subject->>'productId' is null and jsonb_array_length(public.qa_canonical_finding_identities(f))>0
   and exists(select from public.qa_mmv_resolution_decisions d where d.finding_id=f.id) then
   if exists(select from jsonb_array_elements(public.qa_canonical_finding_identities(f))i where not exists(
    select from public.qa_mmv_resolution_decisions d where d.finding_id=f.id and d.scope_key='identity:'||(i->>'identityKey'))
    and not exists(select from public.qa_canonical_identity_events e where e.source->>'findingId'=f.id::text and e.origin in('AUTHORIZED_AGENT_PROOF','AUTHORIZED_AGENT_APPLY')
     and public.qa_legacy_mmv_label(e.receipt#>>'{requestedIdentity,version}')=public.qa_legacy_mmv_label(i->>'officialVersionLabel')))
    then return '{"state":"ACTIVE","reason":"IDENTITY_VARIANTS_PENDING"}';
   else return '{"state":"RESOLVED","reason":"IDENTITY_VARIANTS_DECIDED"}';end if;
  end if;
$new$);
 execute src;
end $planner$;

-- Internal primitives cannot be called directly by the API role.
revoke all on function public.qa_canonical_model_ensure(text,text,jsonb,uuid),public.qa_canonical_identity_apply(jsonb,text,uuid,uuid,jsonb,uuid),
 public.qa_canonical_mmv_from_approved(jsonb,uuid,uuid),public.qa_canonical_observe_legacy_model(jsonb,uuid),public.qa_canonical_cached_gaps(public.qa_execution_policy_revisions),public.qa_canonical_identity_tick(public.qa_execution_policy_revisions),
 public.qa_canonical_finding_identities(public.agent_findings),public.qa_canonical_run_dirty(),public.qa_canonical_watcher_model(),public.qa_canonical_watcher_evidence(),public.qa_canonical_watcher_rejection_guard(),public.qa_canonical_mmv_parent_guard(),public.qa_canonical_product_guard()
 from public,anon,authenticated,service_role;
revoke all on function public.qa_canonical_identity_search(jsonb,text),public.qa_canonical_product_context(bigint,uuid),
 public.qa_canonical_product_save(bigint,uuid,jsonb,text,uuid,boolean,uuid) from public,anon,authenticated,service_role;
grant execute on function public.qa_canonical_identity_search(jsonb,text),public.qa_canonical_product_context(bigint,uuid),
 public.qa_canonical_product_save(bigint,uuid,jsonb,text,uuid,boolean,uuid) to service_role;
revoke all on function public.apply_catalog_mmvs(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.apply_catalog_mmvs(uuid,uuid,jsonb,text) to service_role;
notify pgrst,'reload schema';
