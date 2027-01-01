-- QA read adapter. Candidate inspection never inserts agent_jobs, reserves or sends.
set local lock_timeout='2s';set local statement_timeout='8s';
CREATE OR REPLACE FUNCTION bootsy_planner_v2.read_candidate_request(o bootsy_planner_v2.obligations, p qa_execution_policy_revisions)
 RETURNS agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs;r bootsy_planner_v2.execution_contracts;c jsonb;m uuid;model_label text;pid text;yr int;
begin
 select * into strict r from bootsy_planner_v2.execution_contracts where capability=o.decision->>'capability';
 if r.executor='HUMAN_REVIEW' then raise exception 'V2_ACTIONABLE_REVIEW_NOT_A_JOB';end if;
 if o.decision->>'isObligation' is distinct from 'true'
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
  j.input:=c||jsonb_build_object('provider','flight-paid','revision',p.version,
   'executionContract',r.version,'maximumProviderCalls',1);
 end if;
 return j;
end $function$
;
revoke all on function bootsy_planner_v2.read_candidate_request(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
do $guard$ begin if md5(pg_get_functiondef('public.qa_planner_v2_m3_snapshot()'::regprocedure))<>'39dd267a647160647ebbb7c9dd6ad81b' then raise exception 'M42A1_SNAPSHOT_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION bootsy_planner_v2.m42a1_previous_snapshot()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with old as materialized(select bootsy_authority.m3_snapshot_v3() snapshot),
 new as materialized(with b as (with baseline as (
with policy as materialized (
 select * from public.qa_execution_policy_revisions order by version desc limit 1
), brands as materialized (
 select key as brand from policy, jsonb_each(profiles->'brandControls') where value->>'enabled'='true'
), models as materialized (
 select m.id,m.brand,m.market,m.model from public.catalog_models m join brands b on public.qa_s28f_key(m.brand)=b.brand
 where m.status='ACTIVE' and m.market='BR'
), mmvs as materialized (
 select m.id,m.model_id,m.brand,m.market,m.model,m.official_version_label
 from public.catalog_mmvs m join brands b on public.qa_s28f_key(m.brand)=b.brand where m.status='ACTIVE' and m.market='BR'
), products as materialized (
 select p.id,p.brand,p.model,p.version,p.model_year,p.mmv_id,p.is_public,
 (select md5(coalesce(string_agg((to_jsonb(s)-'created_at'-'updated_at')::text,'' order by (to_jsonb(s)-'created_at'-'updated_at')::text),''))
  from public.product_specs s where s.product_id=p.id) as spec_values_revision
 from public.products p join brands b on public.qa_s28f_key(p.brand)=b.brand where p.is_active
), years as materialized (
 select y.id,y.mmv_id,y.model_year,y.source_finding_id,y.last_confirmed_finding_id
 from public.catalog_mmv_model_years y join mmvs m on m.id=y.mmv_id where y.status='ACTIVE'
), jobs as materialized (
 select j.id,j.job_type,j.status,j.brand,j.input->>'productId' as product_id,
 coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') as mmv_id,
 coalesce(j.input->>'scope',j.input->>'evidenceVersion') as evidence_revision,
 j.created_at,j.completed_at,j.error->>'code' as error_code
 from public.agent_jobs j join brands b on public.qa_s28f_key(j.brand)=b.brand
 where j.input->>'productId' in (select id::text from products)
 or coalesce(j.input->>'mmvId',j.input#>>'{target,mmvId}') in (select id::text from mmvs)
), relevant_jobs as materialized (
 select * from (select j.*,row_number() over(partition by job_type,product_id,mmv_id order by created_at desc,id) as rn from jobs j) x where rn<=5
)
select jsonb_build_object(
 'version','PLANNER_V2_QA_READ_V1','projectId','shfsjyjxmgwnlexmdkcs','capturedAt',statement_timestamp(),
 'policy',(select jsonb_build_object('version',version,'hash',md5(row_to_json(policy)::text),'paused',paused,'mode',mode,
  'dayUsd',day_usd,'monthUsd',month_usd,'globalSlots',global_slots,
  'agents',profiles->'agentControls','schedules',profiles->'agentSchedules','limits',profiles#>'{brandPlanner,limitsByStage}') from policy),
 'brands',coalesce((select jsonb_agg(brand order by brand) from brands),'[]'),
 'models',coalesce((select jsonb_agg(to_jsonb(m) order by id) from models m),'[]'),
 'mmvs',coalesce((select jsonb_agg(to_jsonb(m) order by id) from mmvs m),'[]'),
 'years',coalesce((select jsonb_agg(to_jsonb(y) order by id) from years y),'[]'),
 'fipe',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'mmv_id',f.mmv_id,'fipe_code',f.fipe_code,
  'reference_period',f.reference_period,'source_kind',f.source_kind,'source_finding_id',f.source_finding_id) order by f.id)
  from public.catalog_mmv_fipe_mappings f join mmvs m on m.id=f.mmv_id where f.status='CONFIRMED'),'[]'),
 'products',coalesce((select jsonb_agg(to_jsonb(p) order by id) from products p),'[]'),
 'prices',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'product_id',v.product_id,'starts_on',v.starts_on,'ends_on',v.ends_on,
  'next_starts_on',v.next_starts_on,'is_current',coalesce(c.is_current,false),
  'value_revision',md5(jsonb_build_object('amount',v.amount,'currency',v.currency_code,'source',v.source,'terms',v.commercial_terms)::text)) order by v.id)
  from public.vw_product_public_price_periods v join products p on p.id=v.product_id
  left join public.vw_current_product_public_prices c on c.id=v.id),'[]'),
 'spec',coalesce((select jsonb_agg(jsonb_build_object('product_id',c.product_id,'model_year',c.model_year,'status',c.status,'reason',c.status_reason,
  'confirmed',c.confirmed_count,'pending',c.pending_count,'inherited',c.inherited_count) order by c.product_id)
  from public.agent_spec_coverage c join products p on p.id=c.product_id and p.model_year=c.model_year),'[]'),
 'opportunities',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'brand',c.brand,'market',c.market,'model',c.model_hint,'status',c.status) order by c.id)
  from public.watcher_candidates c join brands b on public.qa_s28f_key(c.brand)=b.brand where c.market='BR'),'[]'),
 'v1Products',coalesce((select jsonb_agg(jsonb_build_object('product_id',o.product_id,'policy_version',o.policy_version,'checked_at',o.checked_at,'stages',o.stages) order by o.product_id)
  from public.qa_autonomy_gap_owners o join products p on p.id=o.product_id),'[]'),
 'v1Models',coalesce((select jsonb_agg(jsonb_build_object('id',c.model_id,'status',c.status,'next_at',c.next_at) order by c.model_id)
  from public.qa_canonical_model_checks c join models m on m.id=c.model_id),'[]'),
 'v1Mmvs',coalesce((select jsonb_agg(jsonb_build_object('id',c.mmv_id,'next_at',c.next_at,'attempts',c.attempts,'receipt',c.receipt) order by c.mmv_id)
  from public.qa_legacy_mmv_dependency_checks c join mmvs m on m.id=c.mmv_id),'[]'),
 'jobs',coalesce((select jsonb_agg(to_jsonb(j) order by id) from relevant_jobs j),'[]'),
 'reservations',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'job_id',r.job_id,'status',r.status,'actual_cost_usd',r.actual_cost_usd) order by r.id)
  from public.agent_spend_reservations r join relevant_jobs j on j.id=r.job_id),'[]'),
 'controls',jsonb_build_object('jobs',(select count(*) from public.agent_jobs),'reservations',(select count(*) from public.agent_spend_reservations),
  'unknown',(select count(*) from public.agent_spend_reservations where status='UNKNOWN'),
  'financialHistoryHash',(select md5(coalesce(string_agg(row_to_json(r)::text,'' order by id),'')) from public.agent_spend_reservations r),
  'catalogHash',(select md5(coalesce(string_agg(to_jsonb(p)::text,'' order by id),'')) from products p))
) as snapshot)
select jsonb_build_object('snapshot',baseline.snapshot,'context',public.qa_planner_v2_read_context()) as compatible_snapshot from baseline),
certificates as (
 select j.id job_id,p.id::text product_id,p.mmv_id::text mmv_id,j.input->>'scope' evidence_revision,
  a.request_hash,r.id reservation_id,r.actual_cost_usd,
  'TERMINAL_PAID_NO_REPLAY_V1'::text contract,false satisfies_coverage,false authorizes_execution
 from public.agent_jobs j join public.products p on p.id::text=j.input->>'productId'
 join public.qa_execution_authorizations a on a.job_id=j.id and a.request_hash=j.input->>'hash'
 join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
 where j.status in ('COMPLETED','FAILED') and j.input->>'provider'='flight-paid'
  and j.input->>'mmvId'=p.mmv_id::text and nullif(j.input->>'scope','') is not null
  and r.status='COMPLETED' and r.actual_cost_usd is not null and r.actual_cost_usd>=0
  and (select count(*) from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')=1
)
select compatible_snapshot||jsonb_build_object('m41',jsonb_build_object(
 'version','PLANNER_V2_M41_READ_V1','certificates',coalesce((select jsonb_agg(to_jsonb(c) order by job_id) from certificates c),'[]'),
 'researchAttempts',coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'scope',j.input->'entityResearch',
  'status',j.status,'outcome',j.input#>>'{entityResearchReceipt,outcome}','evidence_revision',j.input->>'evidenceRevision',
  'paid',exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED'),
  'unknown',exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status in ('PENDING','UNKNOWN'))))
  from (select id,input,status from public.agent_jobs where input->>'provider'='entity-source-research' order by created_at desc,id limit 1000) j),'[]'),
 'authority',(select jsonb_build_object('authority',authority,'epoch',epoch,'revision',revision) from bootsy_authority.control where singleton)
)) as compatible_snapshot from b)
 select old.snapshot||new.compatible_snapshot from old cross join new
$function$
;
revoke all on function bootsy_planner_v2.m42a1_previous_snapshot() from public,anon,authenticated,service_role;

create table bootsy_planner_v2.execution_evidence (
 goal_key text primary key references bootsy_planner_v2.obligations(goal_key),
 facts_revision text not null,evidence_revision text,proof jsonb,
 state text not null check(state in ('REQUEST_READY','WAITING_EVIDENCE')),reason text not null,
 candidate_hash text,checked_at timestamptz not null,next_at timestamptz not null
);
alter table bootsy_planner_v2.execution_evidence enable row level security;
revoke all on bootsy_planner_v2.execution_evidence from public,anon,authenticated,service_role;

create function bootsy_planner_v2.inspect_one_execution_evidence() returns boolean
language plpgsql security definer set search_path='' as $f$
declare o bootsy_planner_v2.obligations;p public.qa_execution_policy_revisions;j public.agent_jobs;
 old_state text;old_hash text;why text;st text:='WAITING_EVIDENCE';proof jsonb;digests text[];source_time timestamptz;rev text;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select a.* into o from bootsy_planner_v2.obligations a join bootsy_planner_v2.execution_contracts r on r.capability=a.decision->>'capability'
 left join bootsy_planner_v2.execution_evidence e on e.goal_key=a.goal_key
 where a.decision->>'workRequired'='true' and a.decision->>'isObligation'='true'
  and a.decision->>'financialClass'='PREFLIGHT_REQUIRED'
  and a.decision->>'state' in ('READY','WAITING_EVIDENCE','RETRY_WAIT','WAITING_SCHEDULE','WAITING_BUDGET')
  and p.profiles#>>array['brandControls',public.qa_s28f_key(a.entity_ref->>'brand'),'enabled']='true'
  and (e.goal_key is null or e.facts_revision is distinct from a.decision->>'factsRevision' or e.next_at<=clock_timestamp())
 order by e.checked_at nulls first,a.goal_key limit 1 for update of a skip locked;
 if not found then return false;end if;
 select state,candidate_hash into old_state,old_hash from bootsy_planner_v2.execution_evidence where goal_key=o.goal_key;
 begin
  j:=bootsy_planner_v2.read_candidate_request(o,p);
  select array_agg(distinct s.content_sha256),min(s.observed_at) into digests,source_time
  from public.agent_source_snapshots s where s.market=j.market and public.qa_s28f_key(s.brand)=public.qa_s28f_key(j.brand)
   and s.http_status=200 and s.content_sha256 ~ '^[a-f0-9]{64}$'
   and s.observed_at>clock_timestamp()-interval '7 days' and s.observed_at<=clock_timestamp()
   and public.qa_commercial_url_allowed(j.brand,s.source_url)
   and (s.id::text=j.input->>'snapshotId' or s.id::text=j.input#>>'{panel,id}'
    or exists(select from jsonb_array_elements(coalesce(((((j.input->>'wire')::jsonb)->>'input')::jsonb)->'officialSources','[]')) x
     where x->>'snapshotId'=s.id::text and x->>'fingerprint'=s.content_sha256));
  if digests is null then raise exception 'V2_OFFICIAL_SNAPSHOT_INTEGRITY_REQUIRED';end if;
  rev:=concat('EXECUTION:',j.input->>'scope',':',j.input->>'hash');
  proof:=jsonb_build_object('version','PLANNER_EVIDENCE_V1','semanticRevision',rev,
   'reference',concat('official-request:',j.input->>'hash'),
   'entityKey',bootsy_planner_v2.canonical_json(jsonb_build_array(o.entity_ref->>'market',o.entity_ref->>'brand',o.entity_ref->>'kind',o.entity_ref->>'id')),
   'goals',jsonb_build_array(o.goal),'validatedFactsRevision',o.decision->>'factsRevision','authority','OFFICIAL',
   'snapshotDigest',digests[1],'verifier','BOUNDED_OFFICIAL_INVESTIGATION_V1','verdict','VERIFIED',
   'applicableModelYears',null,'validFrom',source_time,'validUntil',source_time+interval '7 days',
   'purpose','INVESTIGATION_NOT_APPLICATION','applicationAuthorized',false);
  st:='REQUEST_READY';why:='BOUNDED_OFFICIAL_INVESTIGATION_VERIFIED';
 exception when others then
  why:=case when sqlerrm ~ '^V2_[A-Z0-9_]+$' then sqlerrm else 'V2_EVIDENCE_INSPECTION_FAILED' end;
 end;
 insert into bootsy_planner_v2.execution_evidence(goal_key,facts_revision,evidence_revision,proof,state,reason,candidate_hash,checked_at,next_at)
 values(o.goal_key,o.decision->>'factsRevision',rev,proof,st,why,j.input->>'hash',clock_timestamp(),clock_timestamp()+interval '5 minutes')
 on conflict(goal_key) do update set facts_revision=excluded.facts_revision,evidence_revision=excluded.evidence_revision,
 proof=excluded.proof,state=excluded.state,reason=excluded.reason,candidate_hash=excluded.candidate_hash,
 checked_at=excluded.checked_at,next_at=excluded.next_at;
 -- Negative observations do not wake their own collector. Positive semantic changes do.
 return (st='REQUEST_READY' and (old_state is distinct from st or old_hash is distinct from j.input->>'hash'))
  or (old_state='REQUEST_READY' and st<>'REQUEST_READY');
end $f$;
revoke all on function bootsy_planner_v2.inspect_one_execution_evidence() from public,anon,authenticated,service_role;

create or replace function public.qa_planner_v2_m3_snapshot() returns jsonb
language sql stable security definer set search_path='' as $f$
 select bootsy_planner_v2.m42a1_previous_snapshot()||jsonb_build_object('m42a1',jsonb_build_object(
  'version','PLANNER_V2_M42A1_READ_V1','contracts',coalesce((select jsonb_object_agg(capability,to_jsonb(c)) from bootsy_planner_v2.execution_contracts c),'{}'),
  'executionEvidence',coalesce((select jsonb_agg(to_jsonb(e) order by goal_key) from bootsy_planner_v2.execution_evidence e),'[]'),
  'liveV1',coalesce((select jsonb_agg(jsonb_build_object('jobId',id,'status',status,'claimedAt',claimed_at,
   'disposition','MUST_DRAIN_V1_NO_AUTOMATIC_ADOPTION')) from public.agent_jobs where status in ('QUEUED','RUNNING')),'[]'),
  'liveV2',coalesce((select jsonb_agg(jsonb_build_object('jobId',l.job_id,'epoch',l.epoch,'claimedAt',l.claimed_at,
   'leaseUntil',l.expires_at,'workerBoot',l.worker_boot,'workerCommit',l.worker_commit,'state',l.state)) from bootsy_planner_v2.job_leases l where l.state='RUNNING'),'[]'),
  'executionAuthorized',false))
$f$;

do $guard$ begin if md5(pg_get_functiondef('public.qa_planner_v2_shadow_acquire(timestamptz,text)'::regprocedure))<>'2f452b991d4ac7f49d6e6868c667c543' then raise exception 'M42A1_CONTINUOUS_EVIDENCE_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION public.qa_planner_v2_shadow_acquire(p_boot timestamp with time zone, p_commit text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c bootsy_planner_v2.shadow_cycle;f bootsy_planner_v2.ledger_frames;s jsonb;i uuid:=gen_random_uuid();t uuid:=gen_random_uuid();n bigint;evidence_changed boolean:=false;
begin
 if public.qa_planner_assert_v1()<>1 then raise exception 'SHADOW_V1_EPOCH_REQUIRED';end if;
 perform bootsy_planner_v2.m3_check_enabled();
 if not exists(select from public.qa_runtime_worker_capabilities where boot_at=p_boot and commit_sha=p_commit
  and disabled_at is null and last_seen_at>clock_timestamp()-interval '3 minutes') then raise exception 'SHADOW_REGISTERED_WORKER_REQUIRED';end if;
 if not pg_try_advisory_xact_lock(hashtextextended('PLANNER_V2_CONTINUOUS_SHADOW',0)) then return jsonb_build_object('phase','BUSY');end if;
 select * into c from bootsy_planner_v2.shadow_cycle where singleton for update;
 if found and c.phase not in ('COMPLETE','FAILED') then
  if c.lease_until>clock_timestamp() and (c.worker_boot<>p_boot or c.worker_commit<>p_commit) then return jsonb_build_object('phase','BUSY');end if;
  update bootsy_planner_v2.shadow_cycle set token=t,worker_boot=p_boot,worker_commit=p_commit,
   lease_until=clock_timestamp()+interval '90 seconds',updated_at=clock_timestamp() where singleton returning * into c;
 else
  if c.phase='FAILED' and c.next_at>clock_timestamp() then return jsonb_build_object('phase','RETRY_WAIT','nextAt',c.next_at);end if;
  evidence_changed:=bootsy_planner_v2.inspect_one_execution_evidence();
  if c.phase='COMPLETE' and not evidence_changed and c.next_at>clock_timestamp()
   and not exists(select from bootsy_planner_v2.outbox o where not exists(select from bootsy_planner_v2.ledger_event_receipts r where r.event_id=o.event_id))
   and not exists(select from bootsy_planner_v2.obligations where decision->>'state' in ('RETRY_WAIT','WAITING_SCHEDULE','WAITING_BUDGET')
    and (decision->>'nextAssessmentAt')::timestamptz>c.started_at and (decision->>'nextAssessmentAt')::timestamptz<=clock_timestamp())
  then return jsonb_build_object('phase','IDLE','nextAt',c.next_at);end if;
  s:=public.qa_planner_v2_m3_snapshot();
  insert into bootsy_planner_v2.shadow_cycle(singleton,id,token,worker_boot,worker_commit,lease_until,snapshot,phase)
   values(true,i,t,p_boot,p_commit,clock_timestamp()+interval '90 seconds',s,'NEW')
  on conflict(singleton) do update set id=excluded.id,token=excluded.token,worker_boot=excluded.worker_boot,
   worker_commit=excluded.worker_commit,lease_until=excluded.lease_until,snapshot=excluded.snapshot,
   phase='NEW',started_at=clock_timestamp(),updated_at=clock_timestamp(),next_at=clock_timestamp(),error_code=null returning * into c;
 end if;
 select * into f from bootsy_planner_v2.ledger_frames where id=c.id;
 select count(*) into n from bootsy_planner_v2.ledger_stage where frame_id=c.id;
 return jsonb_build_object('id',c.id,'token',c.token,'phase',c.phase,'snapshot',c.snapshot,
  'frameStatus',f.status,'cursor',f.cursor,'staged',n,'expected',f.expected_count,'executionAuthorized',false);
end $function$
;

