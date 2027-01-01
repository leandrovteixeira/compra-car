-- QA-only M2 hardening. No V1 function is replaced.
set local lock_timeout='3s';
set local statement_timeout='30s';
create function bootsy_planner_v2.snapshot_semantics(r jsonb) returns jsonb language sql immutable set search_path='' as $f$
 select bootsy_planner_v2.strip_noise(r-'id'-'created_at'-'observed_at'-'etag'-'last_modified'-'content_length'-'qa_review_run_id')
 #-'{semantic_document,commercial,jobId}'#-'{semantic_document,commercial,runId}'#-'{semantic_document,commercial,snapshotId}'
$f$;
create or replace function bootsy_planner_v2.capture() returns trigger language plpgsql security definer set search_path='' as $f$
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
  semantic:=bootsy_planner_v2.snapshot_semantics(newrow);oldsemantic:=bootsy_planner_v2.snapshot_semantics(oldrow);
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

-- Establish only the latest existing source state, not historical/fictional FactChange events.
-- ON CONFLICT never overwrites a concurrently captured source version.
do $baseline$ declare s record;ref jsonb;ek text;sk text;begin
 for s in select * from (select distinct on(market,brand,source_url,source_type) x.*
  from public.agent_source_snapshots x where http_status=200 and content_sha256 ~ '^[a-f0-9]{64}$'
  order by market,brand,source_url,source_type,observed_at desc,id desc)t order by brand,source_url,source_type loop
  ref:=bootsy_planner_v2.entity_ref('agent_source_snapshots',to_jsonb(s));
  ek:=jsonb_build_array(ref->>'market',ref->>'brand',ref->>'kind',ref->>'id')::text;
  sk:=jsonb_build_array(s.market,s.brand,s.source_url,s.source_type)::text;
  insert into bootsy_planner_v2.entity_clock(entity_key,entity_ref) values(ek,ref) on conflict do nothing;
  perform 1 from bootsy_planner_v2.entity_clock where entity_key=ek for update;
  insert into bootsy_planner_v2.source_state(entity_key,source_table,source_key,semantic_digest)
  values(ek,'agent_source_snapshots',sk,encode(sha256(convert_to(bootsy_planner_v2.snapshot_semantics(to_jsonb(s))::text,'UTF8')),'hex'))
  on conflict do nothing;
 end loop;
end $baseline$;
create function bootsy_planner_v2.capture_compatibility() returns trigger language plpgsql security definer set search_path='' as $f$
declare before_row jsonb;after_row jsonb;r jsonb;b text;ref jsonb;begin
 if tg_op<>'INSERT' then before_row:=to_jsonb(old)-'activated_at';end if;
 if tg_op<>'DELETE' then after_row:=to_jsonb(new)-'activated_at';end if;
 if before_row is not distinct from after_row then return null;end if;
 r:=coalesce(after_row,before_row);
 for b in select key from public.qa_execution_policy_revisions p,jsonb_each(p.profiles->'brandControls')
 where p.version=(select max(version) from public.qa_execution_policy_revisions) and value->>'enabled'='true' order by key loop
  ref:=jsonb_build_object('kind','BRAND','id',b,'brand',b,'market','BR');
  perform bootsy_planner_v2.append_event(ref,'compatibility_revisions',r->>'contract_id',tg_op,array['CAPABILITY'],
   before_row,after_row,encode(sha256(convert_to(coalesce(after_row,'"REMOVED"'::jsonb)::text,'UTF8')),'hex'),null);
 end loop;return null;
end $f$;
revoke all on function bootsy_planner_v2.snapshot_semantics(jsonb),bootsy_planner_v2.capture_compatibility() from public,anon,authenticated,service_role;
create trigger planner_v2_compatibility_fact after insert or update or delete on bootsy_planner_v2.compatibility_revisions
 for each row execute function bootsy_planner_v2.capture_compatibility();

-- Pure public read context; excluded from the structural local capture fixture.
create or replace function public.qa_planner_v2_read_context() returns jsonb language sql stable security definer set search_path='' as $f$
with p as materialized(select * from public.qa_execution_policy_revisions order by version desc limit 1),
b as materialized(select key as brand from p,jsonb_each(profiles->'brandControls') where value->>'enabled'='true'),
a as(select * from unnest(array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE']) agent),
schedule as materialized(select b.brand,a.agent,
 public.qa_s28_brand_policy_reason(p,b.brand,a.agent,false) as policy_reason,
 public.qa_s28e_open(public.qa_runtime_planning_policy(p),jsonb_populate_record(null::public.agent_jobs,
  jsonb_build_object('job_type',a.agent,'brand',b.brand,'market','BR','input',jsonb_build_object('provider',case a.agent when 'SPEC_INTELLIGENCE' then 'runtime-spec-source' else 'flight-paid' end)))) as is_open,
 (select next_at from public.qa_s28e_windows w where w.agent=a.agent and w.brand=b.brand) as next_at
 from p cross join b cross join a),
sources as materialized(select b.brand,a.agent,
 case when a.agent='FIPE_DISCOVERY' then true else exists(
  select from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id
  cross join lateral jsonb_array_elements(c.source_entries) e where t.enabled and t.market='BR' and c.status='ACTIVE'
  and public.qa_s28f_key(t.brand)=b.brand and public.qa_commercial_url_allowed(b.brand,e->>'url')
 ) end as configured,
 case when a.agent='FIPE_DISCOVERY' then 'SECONDARY_DISCOVERY' else 'REGISTERED_OFFICIAL_RESEARCH' end as authority,
 (select count(*) from public.agent_source_snapshots ss where public.qa_s28f_key(ss.brand)=b.brand and ss.market='BR'
   and ss.http_status=200 and ss.content_sha256 ~ '^[a-f0-9]{64}$' and public.qa_commercial_url_allowed(b.brand,ss.source_url)) as snapshot_count
 from b cross join a),
review_targets as materialized(select q.entity_kind,q.entity_id from public.qa_review_readiness q
 where q.entity_kind in('CASE','FINDING','FIPE') and public.qa_review_active(q.entity_kind,q.entity_id)
 order by q.entity_kind,q.entity_id limit 100),
reviews as materialized(select q.entity_kind,q.entity_id,public.qa_review_actionability(q.entity_kind,q.entity_id) as contract,
 coalesce(f.subject->>'productId',sr.input->>'targetProductId') as product_id,
 coalesce(f.subject->>'mmvId',v.mmv_id::text,fc.mmv_id::text) as mmv_id,
 coalesce(f.subject->>'modelYear',sr.input->>'modelYear') as model_year
 from review_targets q
 left join public.agent_review_cases c on q.entity_kind='CASE' and c.id=q.entity_id
 left join public.agent_findings f on f.id=case when q.entity_kind='FINDING' then q.entity_id
  when c.source_ref ~ '^[a-f0-9-]{36}$' then c.source_ref::uuid end
 left join public.agent_spec_source_validities v on v.source_review_case_id=c.id
 left join public.agent_runs sr on sr.id=v.source_run_id
 left join public.agent_fipe_mapping_candidates fc on q.entity_kind='FIPE' and fc.id=q.entity_id),
jobs as materialized(select j.* from public.agent_jobs j join b on public.qa_s28f_key(j.brand)=b.brand
 order by j.created_at desc,j.id limit 500),
attempts as materialized(select j.id,j.job_type,j.brand,j.status,j.input->>'provider' as provider,
 coalesce(j.input->>'productId',j.input#>>'{target,productId}') as product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') as mmv_id,
 coalesce(j.input->>'scope',j.input->>'evidenceVersion') as evidence_revision,
 coalesce(s.contract->>'failureClass',j.error->>'failureClass') as failure_class,
 coalesce(s.contract->>'code',j.error->>'code') as failure_code,s.retry_at,
 null::timestamptz as lease_valid_until,
 r.summary->>'outcome' as outcome,
 exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED') as paid_send_recorded,
 exists(select from public.agent_spend_reservations x where x.job_id=j.id and x.status in('PENDING','UNKNOWN')) as unresolved_reservation
 from jobs j left join public.qa_runtime_job_state s on s.job_id=j.id left join public.agent_runs r on r.id=j.run_id)
select jsonb_build_object('version','PLANNER_V2_M2_CONTEXT_V1','projectId','shfsjyjxmgwnlexmdkcs','capturedAt',statement_timestamp(),
 'policyVersion',(select version from p),'schedules',coalesce((select jsonb_agg(to_jsonb(s) order by brand,agent) from schedule s),'[]'),
 'watcherSchedule',public.qa_watcher_schedule_contract(),
 'sources',coalesce((select jsonb_agg(to_jsonb(s) order by brand,agent) from sources s),'[]'),
 'reviews',coalesce((select jsonb_agg(to_jsonb(r) order by entity_kind,entity_id) from reviews r),'[]'),
 'reviewReadLimit',100,'attemptReadLimit',500,
 'attempts',coalesce((select jsonb_agg(to_jsonb(j) order by id) from attempts j),'[]'),
 'workers',coalesce((select jsonb_agg(jsonb_build_object('commit',commit_sha,'capabilities',capabilities,
  'live',disabled_at is null and last_seen_at>now()-interval '3 minutes') order by boot_at)
  from public.qa_runtime_worker_capabilities),'[]'),
 'priceOutcomes',coalesce((select jsonb_agg(jsonb_build_object('product_id',s.product_id,'job_id',s.job_id,'state',s.state,'reason',s.reason,'retry_at',s.retry_at) order by s.product_id)
  from public.qa_price_chain_state s join public.products pr on pr.id=s.product_id join b on public.qa_s28f_key(pr.brand)=b.brand),'[]'),
 'sharedFipeCooldown',(select max(s.retry_at) from public.qa_runtime_job_state s join public.agent_jobs j on j.id=s.job_id
  where j.job_type='FIPE_DISCOVERY' and s.contract->>'code'='FIPE_RATE_LIMITED' and s.retry_at>now()),
 'authority','V1','executionAuthorized',false)
$f$;
update bootsy_planner_v2.compatibility_revisions set revision='M2_READ_SEMANTICS_2',
 capabilities=capabilities||'["SOURCE_BASELINE_DEDUP","PRICE_OUTCOME_READ","SHARED_FIPE_COOLDOWN_READ"]'::jsonb
 where contract_id='READ_ADAPTERS';
