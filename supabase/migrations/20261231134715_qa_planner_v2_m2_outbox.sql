-- QA ONLY. Additive capture/shadow metadata; never a job dispatcher or financial gate.
set local lock_timeout = '3s';
set local statement_timeout = '30s';
do $guard$ begin
 if not exists(select from public.qa_execution_policy_revisions where version=701 and mode='SUPERVISED') then
  raise exception 'PLANNER_V2_QA_BASELINE_REQUIRED';
 end if;
end $guard$;
create schema bootsy_planner_v2;
revoke all on schema bootsy_planner_v2 from public,anon,authenticated,service_role;

create table bootsy_planner_v2.sources(
 table_name text primary key, dimension text not null, mode text not null default 'GENERIC',
 primary_columns text[] not null, enabled boolean not null default true
);
create table bootsy_planner_v2.entity_clock(
 entity_key text primary key, entity_ref jsonb not null, revision bigint not null default 0,
 facts_version text not null default 'GENESIS', check(revision>=0)
);
create table bootsy_planner_v2.source_state(
 entity_key text not null references bootsy_planner_v2.entity_clock(entity_key),
 source_table text not null, source_key text not null, semantic_digest text not null,
 primary key(entity_key,source_table,source_key)
);
create table bootsy_planner_v2.outbox(
 event_id uuid primary key default gen_random_uuid(), contract_version text not null default 'FACT_CHANGE_V1' check(contract_version='FACT_CHANGE_V1'),
 entity_key text not null references bootsy_planner_v2.entity_clock(entity_key), entity_ref jsonb not null,
 entity_revision bigint not null check(entity_revision>0), previous_fact_version text not null,new_fact_version text not null,
 changed_dimensions text[] not null, source_table text not null, source_key text not null,
 operation text not null check(operation in('INSERT','UPDATE','DELETE','ACTIVATE')),
 previous_scope jsonb,current_scope jsonb, previous_digest text,new_digest text not null,
 transaction_id text not null default pg_current_xact_id()::text,
 correlation_id text not null,actor_ref text,origin text not null, occurred_at timestamptz not null default transaction_timestamp(),
 unique(entity_key,entity_revision)
);
create index planner_v2_outbox_time on bootsy_planner_v2.outbox(occurred_at,event_id);
create table bootsy_planner_v2.shadow_receipts(
 consumer_id text not null check(length(consumer_id) between 1 and 100),event_id uuid not null references bootsy_planner_v2.outbox(event_id),
 entity_key text not null,entity_revision bigint not null,engine_version text not null,
 decision_digest text not null check(decision_digest ~ '^[a-f0-9]{64}$'),receipt jsonb not null,
 consumed_at timestamptz not null default clock_timestamp(),
 primary key(consumer_id,event_id),unique(consumer_id,entity_key,entity_revision),
 check(receipt->>'authority'='V1' and receipt->>'executionAuthorized'='false' and receipt->>'mode'='SHADOW')
);
create table bootsy_planner_v2.compatibility_revisions(
 contract_id text primary key,revision text not null,capabilities jsonb not null,activated_at timestamptz not null default now()
);
do $rls$ declare n text;begin
 foreach n in array array['sources','entity_clock','source_state','outbox','shadow_receipts','compatibility_revisions'] loop
  execute format('alter table bootsy_planner_v2.%I enable row level security',n);
  execute format('revoke all on bootsy_planner_v2.%I from public,anon,authenticated,service_role',n);
 end loop;
end $rls$;

create function bootsy_planner_v2.strip_noise(j jsonb) returns jsonb language plpgsql immutable set search_path='' as $f$
declare result jsonb;begin
 if jsonb_typeof(j)='object' then
  select coalesce(jsonb_object_agg(key,bootsy_planner_v2.strip_noise(value)),'{}') into result from jsonb_each(j)
  where key not in ('created_at','updated_at','observed_at','captured_at','checked_at','evaluated_at','last_seen_at','last_seen_at','first_seen_at',
   'last_attempt_at','first_observed_at','prepared_at','claimed_at','started_at','completed_at','assessed_at',
   'capturedAt','observedAt','heartbeat','heartbeatAt','poll','planner_checkpoint','s28Planner','s28PlannerRevision');
  return result;
 elsif jsonb_typeof(j)='array' then
  select coalesce(jsonb_agg(bootsy_planner_v2.strip_noise(value) order by ord),'[]') into result from jsonb_array_elements(j) with ordinality a(value,ord);
  return result;
 end if;return j;
end $f$;

create function bootsy_planner_v2.entity_ref(t text,r jsonb) returns jsonb language plpgsql stable set search_path='' as $f$
declare b text:=r->>'brand';k text;v text;pid text;mid text;fid text;rid text;yr text;pr public.products;mr public.catalog_mmvs;fr public.agent_findings;rr public.agent_runs;cr public.watcher_candidates;
begin
 if r is null then return null;end if;
 pid:=coalesce(r->>'product_id',r->>'canonical_product_id',r#>>'{subject,productId}',r#>>'{input,productId}',r#>>'{input,target,productId}',r#>>'{before_subject,productId}',r#>>'{after_subject,productId}');
 mid:=coalesce(r->>'mmv_id',r->>'canonical_mmv_id',r#>>'{subject,mmvId}',r#>>'{input,mmvId}',r#>>'{input,target,mmvId}');
 fid:=r->>'finding_id';rid:=coalesce(r->>'run_id',r->>'source_run_id');
 if fid is null and t='agent_review_cases' and r->>'source_ref' ~ '^[a-f0-9-]{36}$' then fid:=r->>'source_ref';end if;
 if fid is not null then select * into fr from public.agent_findings where id::text=fid;
  b:=coalesce(b,fr.subject->>'brand');pid:=coalesce(pid,fr.subject->>'productId');mid:=coalesce(mid,fr.subject->>'mmvId');rid:=coalesce(rid,fr.run_id::text);end if;
 if rid is not null then select * into rr from public.agent_runs where id::text=rid;b:=coalesce(b,rr.brand);end if;
 if r->>'candidate_id' is not null then select * into cr from public.watcher_candidates where id::text=r->>'candidate_id';b:=coalesce(b,cr.brand);end if;
 if t='products' then pid:=r->>'id';end if;
 if pid is not null then select * into pr from public.products where id::text=pid;b:=coalesce(b,pr.brand);mid:=coalesce(mid,pr.mmv_id::text);end if;
 if mid is not null then select * into mr from public.catalog_mmvs where id::text=mid;b:=coalesce(b,mr.brand);end if;
 if t='brand_connectors' then select brand into b from public.brand_connector_targets where id::text=r->>'target_id';end if;
 if t='brand_identities' then b:=r->>'canonical_name';end if;
 if t='brand_aliases' then select canonical_name into b from public.brand_identities where id::text=r->>'brand_identity_id';end if;
 b:=coalesce(public.qa_s28f_key(b),'*');
 yr:=coalesce(r->>'model_year',pr.model_year::text);
 if t='catalog_models' then k:='MM';v:=r->>'id';
 elsif t='catalog_mmvs' then k:='MMV';v:=r->>'id';
 elsif t='catalog_mmv_model_years' then k:='MMV_MY';v:=mid||':'||yr;
 elsif pid is not null then k:='PRODUCT';v:=pid;
 elsif mid is not null then k:='MMV';v:=mid;
 elsif t in('watcher_candidates','watcher_candidate_evidence','watcher_hints','watcher_intelligence_candidates') then
  k:='SOURCE_OPPORTUNITY';v:=coalesce(r->>'candidate_id',r->>'id',r->>'event_key');
 elsif b<>'*' then k:='BRAND';v:=b;
 else k:='SOURCE_OPPORTUNITY';v:=t||':'||coalesce(r->>'id',r->>'sha256',r->>'job_id',r->>'unit_key',r->>'event_key','GLOBAL');end if;
 return jsonb_build_object('kind',k,'id',v,'brand',b,'market',coalesce(r->>'market','BR'));
end $f$;

create function bootsy_planner_v2.append_event(ref jsonb,src text,sk text,op text,dim text[],before_scope jsonb,after_scope jsonb,digest text,actor text)
returns uuid language plpgsql set search_path='' as $f$
declare ek text:=jsonb_build_array(ref->>'market',ref->>'brand',ref->>'kind',ref->>'id')::text;
 h bootsy_planner_v2.entity_clock;s bootsy_planner_v2.source_state;newver text;eid uuid;
begin
 if ref->>'id' is null then raise exception 'PLANNER_V2_CAPTURE_UNRESOLVED_REF';end if;
 insert into bootsy_planner_v2.entity_clock(entity_key,entity_ref) values(ek,ref) on conflict do nothing;
 select * into strict h from bootsy_planner_v2.entity_clock where entity_key=ek for update;
 select * into s from bootsy_planner_v2.source_state where entity_key=ek and source_table=src and source_key=sk;
 if s.semantic_digest is not distinct from digest then return null;end if;
 newver:=encode(sha256(convert_to(h.facts_version||':'||src||':'||sk||':'||digest,'UTF8')),'hex');
 update bootsy_planner_v2.entity_clock set revision=h.revision+1,facts_version=newver where entity_key=ek;
 insert into bootsy_planner_v2.source_state(entity_key,source_table,source_key,semantic_digest) values(ek,src,sk,digest)
 on conflict(entity_key,source_table,source_key) do update set semantic_digest=excluded.semantic_digest;
 insert into bootsy_planner_v2.outbox(entity_key,entity_ref,entity_revision,previous_fact_version,new_fact_version,
 changed_dimensions,source_table,source_key,operation,previous_scope,current_scope,previous_digest,new_digest,correlation_id,actor_ref,origin)
 values(ek,ref,h.revision+1,h.facts_version,newver,dim,src,sk,op,before_scope,after_scope,s.semantic_digest,digest,
 coalesce(nullif(current_setting('request.headers',true),'')::jsonb->>'x-request-id',pg_current_xact_id()::text),actor,'TRANSACTIONAL_TRIGGER') returning event_id into eid;
 return eid;
end $f$;

create function bootsy_planner_v2.capture() returns trigger language plpgsql security definer set search_path='' as $f$
declare cfg bootsy_planner_v2.sources;oldrow jsonb;newrow jsonb;r jsonb;semantic jsonb;oldsemantic jsonb;
 prev jsonb;curr jsonb;ref jsonb;sk text;pk jsonb;digest text;actor text;src text:=tg_table_name;
begin
 select * into strict cfg from bootsy_planner_v2.sources where table_name=src;
 if not cfg.enabled then return null;end if;
 if tg_op<>'INSERT' then oldrow:=to_jsonb(old);end if;
 if tg_op<>'DELETE' then newrow:=to_jsonb(new);end if;
 r:=coalesce(newrow,oldrow);
 if cfg.mode='SNAPSHOT' and tg_op<>'DELETE' and (r->>'http_status'='304' or r->>'content_sha256' is null) then return null;end if;
 semantic:=bootsy_planner_v2.strip_noise(newrow)-'id';oldsemantic:=bootsy_planner_v2.strip_noise(oldrow)-'id';
 if cfg.mode='WORKER' then semantic:=newrow-'last_seen_at'-'boot_at';oldsemantic:=oldrow-'last_seen_at'-'boot_at';end if;
 if cfg.mode='SNAPSHOT' then
  semantic:=newrow-'id'-'created_at'-'observed_at'-'etag'-'last_modified'-'content_length'-'qa_review_run_id';
  oldsemantic:=oldrow-'id'-'created_at'-'observed_at'-'etag'-'last_modified'-'content_length'-'qa_review_run_id';
  semantic:=bootsy_planner_v2.strip_noise(semantic);oldsemantic:=bootsy_planner_v2.strip_noise(oldsemantic);
  semantic:=semantic#-'{semantic_document,commercial,jobId}'#-'{semantic_document,commercial,runId}'#-'{semantic_document,commercial,snapshotId}';
  oldsemantic:=oldsemantic#-'{semantic_document,commercial,jobId}'#-'{semantic_document,commercial,runId}'#-'{semantic_document,commercial,snapshotId}';
 end if;
 if cfg.mode='WINDOW' then
  semantic:=jsonb_build_object('agent',r->'agent','brand',r->'brand','last_at',r->'last_at','next_at',r->'next_at','admitted',r->>'scanned_at' is not null);
  oldsemantic:=jsonb_build_object('agent',oldrow->'agent','brand',oldrow->'brand','last_at',oldrow->'last_at','next_at',oldrow->'next_at','admitted',oldrow->>'scanned_at' is not null);
 end if;
 if cfg.mode='ARTIFACT' then
  semantic:=(semantic-'gzip_base64')||jsonb_build_object('bytes_digest',md5(newrow->>'gzip_base64'));
  oldsemantic:=(oldsemantic-'gzip_base64')||jsonb_build_object('bytes_digest',md5(oldrow->>'gzip_base64'));
 end if;
 if tg_op='UPDATE' and semantic is not distinct from oldsemantic then return null;end if;
 select jsonb_object_agg(k,r->k) into pk from unnest(cfg.primary_columns) k;
 sk:=case when cfg.mode='SNAPSHOT' then jsonb_build_array(r->>'market',r->>'brand',r->>'source_url',r->>'source_type')::text
  when cfg.mode='WORKER' then r->>'commit_sha' else pk::text end;
 prev:=bootsy_planner_v2.entity_ref(src,oldrow);curr:=bootsy_planner_v2.entity_ref(src,newrow);
 actor:=coalesce(r->>'actor_id',r->>'reviewed_by',r->>'created_by',nullif(current_setting('request.jwt.claim.sub',true),''));
 for ref in select distinct value from jsonb_array_elements(jsonb_build_array(prev,curr)) where value<>'null'::jsonb order by value loop
  digest:=encode(sha256(convert_to(coalesce(case when ref=curr then semantic else null end,'"REMOVED"'::jsonb)::text,'UTF8')),'hex');
  perform bootsy_planner_v2.append_event(ref,src,sk,tg_op,array[cfg.dimension],
   prev||jsonb_build_object('mmvId',oldrow->'mmv_id','modelId',oldrow->'model_id','modelYear',oldrow->'model_year'),
   curr||jsonb_build_object('mmvId',newrow->'mmv_id','modelId',newrow->'model_id','modelYear',newrow->'model_year'),digest,actor);
 end loop;
 return null;
end $f$;

-- Explicit inventory: no heuristic trigger attachment to future tables.
insert into bootsy_planner_v2.sources(table_name,dimension,mode,primary_columns)
select t,dim,mode,array['id'] from (values
 ('products','PRODUCT','GENERIC'),('catalog_models','MM','GENERIC'),('catalog_mmvs','MMV','GENERIC'),
 ('catalog_mmv_model_years','MY','GENERIC'),('catalog_mmv_fipe_mappings','FIPE','GENERIC'),
 ('brand_identities','BRAND','GENERIC'),('brand_aliases','IDENTITY','GENERIC'),('mmv_aliases','IDENTITY','GENERIC'),
 ('brand_connector_targets','SOURCE','GENERIC'),('brand_connectors','SOURCE','GENERIC'),
 ('product_public_prices','PRICE','GENERIC'),('product_specs','SPEC','GENERIC'),
 ('agent_source_snapshots','EVIDENCE','SNAPSHOT'),('agent_source_change_events','EVIDENCE','GENERIC'),
 ('agent_findings','FINDING','GENERIC'),('agent_evidence','EVIDENCE','GENERIC'),('agent_reviews','REVIEW','GENERIC'),
 ('agent_review_cases','REVIEW','GENERIC'),('agent_decision_events','DECISION','GENERIC'),
 ('agent_jobs','ATTEMPT','GENERIC'),('agent_runs','OUTCOME','GENERIC'),
 ('agent_fipe_mapping_candidates','FIPE','GENERIC'),('agent_fipe_model_year_candidates','MY','GENERIC'),
 ('agent_mmv_identity_reviews','DECISION','GENERIC'),('agent_operator_mmv_links','IDENTITY','GENERIC'),
 ('agent_operator_spec_value_bindings','SPEC','GENERIC'),('agent_spec_documents','EVIDENCE','GENERIC'),
 ('agent_spec_observations','SPEC','GENERIC'),('agent_spec_selected_values','SPEC','GENERIC'),
 ('agent_spec_coverage','SPEC','GENERIC'),('agent_spec_source_validities','EVIDENCE','GENERIC'),
 ('agent_spec_source_validity_decisions','DECISION','GENERIC'),('agent_spec_validity_changes','SPEC','GENERIC'),
 ('agent_spec_carryover_applications','SPEC','GENERIC'),('agent_spec_alias_auto_applications','SPEC','GENERIC'),
 ('agent_pbev_source_observations','SPEC','GENERIC'),('agent_price_observations','PRICE','GENERIC'),
 ('watcher_sources','SOURCE','GENERIC'),('watcher_articles','WATCHER','GENERIC'),
 ('watcher_feed_items','WATCHER','GENERIC'),('watcher_article_revisions','EVIDENCE','GENERIC'),
 ('watcher_candidates','OPPORTUNITY','GENERIC'),('watcher_candidate_evidence','EVIDENCE','GENERIC'),
 ('watcher_hints','OPPORTUNITY','GENERIC'),('watcher_intelligence_candidates','OPPORTUNITY','GENERIC'),
 ('watcher_intelligence_units','WATCHER','GENERIC'),('watcher_intelligence_reviews','DECISION','GENERIC'),
 ('qa_canonical_identity_events','IDENTITY','GENERIC'),('qa_canonical_model_aliases','IDENTITY','GENERIC'),
 ('qa_mmv_resolution_decisions','DECISION','GENERIC'),('qa_price_my_events','DECISION','GENERIC'),
 ('qa_commercial_artifacts','EVIDENCE','ARTIFACT'),('qa_commercial_evidence','EVIDENCE','GENERIC'),('qa_commercial_price_proofs','EVIDENCE','GENERIC'),
 ('qa_review_readiness','ACTIONABILITY','GENERIC'),('qa_price_my_state','DECISION','GENERIC'),
 ('agent_dependency_nodes','DEPENDENCY','GENERIC'),('agent_dependency_edges','DEPENDENCY','GENERIC'),('agent_dependency_events','DEPENDENCY','GENERIC'),
 ('agent_handoff_tasks','HANDOFF','GENERIC'),('agent_fipe_valuation_history','FIPE','GENERIC'),
 ('qa_review_archive_entries','REVIEW','GENERIC'),('qa_review_archive_batches','REVIEW','GENERIC'),
 ('watcher_article_images','EVIDENCE','GENERIC'),('watcher_intelligence_receipts','OUTCOME','GENERIC'),
 ('qa_runtime_job_state','RETRY','GENERIC'),('qa_runtime_worker_capabilities','CAPABILITY','WORKER'),
 ('qa_s28e_windows','SCHEDULE','WINDOW'),('qa_execution_policy_revisions','POLICY','GENERIC'),
 ('agent_spend_reservations','FINANCIAL_EXPOSURE','GENERIC')
) v(t,dim,mode);
-- Use actual primary keys, including composite keys. Fail closed if any expected table disappeared.
do $attach$ declare s record;pk text[];begin
 for s in select * from bootsy_planner_v2.sources order by table_name loop
  select array_agg(a.attname order by u.ord) into pk from pg_constraint c
  cross join lateral unnest(c.conkey) with ordinality u(attnum,ord)
  join pg_attribute a on a.attrelid=c.conrelid and a.attnum=u.attnum
  where c.conrelid=to_regclass('public.'||s.table_name) and c.contype='p';
  if pk is null then raise exception 'PLANNER_V2_SOURCE_OR_PRIMARY_KEY_MISSING: %',s.table_name;end if;
  update bootsy_planner_v2.sources set primary_columns=pk where table_name=s.table_name;
  execute format('create trigger zz_planner_v2_fact_change after insert or update or delete on public.%I for each row execute function bootsy_planner_v2.capture()',s.table_name);
 end loop;
end $attach$;

create function bootsy_planner_v2.canonical_json(j jsonb) returns text language plpgsql immutable set search_path='' as $f$
declare result text;begin
 if jsonb_typeof(j)='object' then
  select '{'||coalesce(string_agg(to_json(key)::text||':'||bootsy_planner_v2.canonical_json(value),',' order by key collate "C"),'')||'}' into result from jsonb_each(j);
 elsif jsonb_typeof(j)='array' then
  select '['||coalesce(string_agg(bootsy_planner_v2.canonical_json(value),',' order by ord),'')||']' into result from jsonb_array_elements(j) with ordinality a(value,ord);
 else result:=j::text;end if;return result;
end $f$;

create function public.qa_planner_v2_pending(p_consumer text,p_limit integer default 20) returns jsonb
language plpgsql stable security definer set search_path='' as $f$
begin
 if p_consumer !~ '^[a-zA-Z0-9_.:-]{1,100}$' or p_limit not between 1 and 100 then raise exception 'PLANNER_V2_READ_INVALID';end if;
 return (select coalesce(jsonb_agg(to_jsonb(e) order by e.occurred_at,e.entity_key),'[]') from (
  select o.* from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.shadow_receipts r where r.consumer_id=p_consumer and r.event_id=o.event_id)
  and o.entity_revision=coalesce((select max(r.entity_revision) from bootsy_planner_v2.shadow_receipts r where r.consumer_id=p_consumer and r.entity_key=o.entity_key),0)+1
  order by o.occurred_at,o.entity_key limit p_limit
 ) e);
end $f$;

create function public.qa_planner_v2_ack(p_consumer text,p_event uuid,p_engine text,p_digest text,p_receipt jsonb) returns jsonb
language plpgsql security definer set search_path='' as $f$
declare e bootsy_planner_v2.outbox;r bootsy_planner_v2.shadow_receipts;v bigint;begin
 if p_consumer !~ '^[a-zA-Z0-9_.:-]{1,100}$' or p_engine not in('PLANNER_V2_M2') or p_digest !~ '^[a-f0-9]{64}$'
  or p_receipt->>'authority' is distinct from 'V1' or p_receipt->>'executionAuthorized' is distinct from 'false'
  or p_receipt->>'mode' is distinct from 'SHADOW' or p_receipt->>'eventId' is distinct from p_event::text
 then raise exception 'PLANNER_V2_ACK_INVALID';end if;
 select * into strict e from bootsy_planner_v2.outbox where event_id=p_event;
 perform pg_advisory_xact_lock(hashtextextended('PLANNER_V2_SHADOW:'||p_consumer||':'||e.entity_key,0));
 select * into r from bootsy_planner_v2.shadow_receipts where consumer_id=p_consumer and event_id=p_event;
 if r.event_id is not null then return jsonb_build_object('status','ALREADY_CONSUMED','eventId',p_event,'digest',r.decision_digest);end if;
 select coalesce(max(entity_revision),0) into v from bootsy_planner_v2.shadow_receipts where consumer_id=p_consumer and entity_key=e.entity_key;
 if e.entity_revision<>v+1 then raise exception 'PLANNER_V2_OUT_OF_ORDER';end if;
 if (p_receipt->>'entityRevision')::bigint is distinct from e.entity_revision then raise exception 'PLANNER_V2_REVISION_MISMATCH';end if;
 if octet_length(p_receipt::text)>1000000 or encode(sha256(convert_to(bootsy_planner_v2.canonical_json(p_receipt),'UTF8')),'hex') is distinct from p_digest
 then raise exception 'PLANNER_V2_RECEIPT_DIGEST_MISMATCH';end if;
 insert into bootsy_planner_v2.shadow_receipts(consumer_id,event_id,entity_key,entity_revision,engine_version,decision_digest,receipt)
 values(p_consumer,p_event,e.entity_key,e.entity_revision,p_engine,p_digest,p_receipt);
 return jsonb_build_object('status','CONSUMED','eventId',p_event,'entityRevision',e.entity_revision);
end $f$;
revoke all on all functions in schema bootsy_planner_v2 from public,anon,authenticated,service_role;
revoke all on function public.qa_planner_v2_pending(text,integer),public.qa_planner_v2_ack(text,uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.qa_planner_v2_pending(text,integer),public.qa_planner_v2_ack(text,uuid,text,text,jsonb) to service_role;
