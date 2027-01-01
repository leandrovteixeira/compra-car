-- Real QA read/inspection functions; fixture schema, no operational QA writes.
create table bootsy_planner_v2.execution_evidence(goal_key text primary key references bootsy_planner_v2.obligations(goal_key),facts_revision text not null,evidence_revision text,proof jsonb,state text not null check(state in('REQUEST_READY','WAITING_EVIDENCE')),reason text not null,candidate_hash text,checked_at timestamptz not null,next_at timestamptz not null);
alter table bootsy_planner_v2.execution_evidence enable row level security;
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION bootsy_planner_v2.inspect_one_execution_evidence()
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 return coalesce((st='REQUEST_READY' and (old_state is distinct from st or old_hash is distinct from j.input->>'hash'))
  or (old_state='REQUEST_READY' and st<>'REQUEST_READY'),false);
end $function$
;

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
set check_function_bodies=on;
revoke all on table bootsy_planner_v2.execution_evidence from public,anon,authenticated,service_role;
