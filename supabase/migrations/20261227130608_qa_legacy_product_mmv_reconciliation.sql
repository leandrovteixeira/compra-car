-- QA ONLY. Deterministic, zero-provider work on the existing Flight Control poll.
-- Do not apply to production. Existing products and archive entries are never recreated.
set local lock_timeout='10s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
set local lock_timeout='3s';
create table public.qa_legacy_mmv_reconciliations (
 product_id bigint primary key references public.products(id) on delete restrict,
 evidence_version text not null, outcome text not null,
 receipt jsonb not null, evaluated_at timestamptz not null default clock_timestamp(),
 next_at timestamptz not null, attempts integer not null default 0,
 job_id uuid references public.agent_jobs(id) on delete restrict,
 finding_id uuid references public.agent_findings(id) on delete restrict,
 check(outcome in('EXACT_MATCH','NEW_CANONICAL_MMV','REVIEW_REQUIRED','AWAITING_SOURCE','BACKOFF','WAIT_CHANGED_EVIDENCE'))
);
alter table public.qa_legacy_mmv_reconciliations enable row level security;
revoke all on public.qa_legacy_mmv_reconciliations from public,anon,authenticated,service_role;
grant select on public.qa_legacy_mmv_reconciliations to service_role;
create index qa_legacy_mmv_due on public.qa_legacy_mmv_reconciliations(next_at,product_id);
create index qa_legacy_mmv_products on public.products(public.qa_s28f_key(brand),id)
 where is_active and mmv_id is null;
create index qa_legacy_mmv_sources on public.agent_findings
 (public.qa_s28f_key(subject->>'brand'),lower(btrim(subject->>'model')),created_at desc,id)
 where finding_type in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV');

-- Only case and whitespace normalization: punctuation, trim and powertrain stay distinct.
create function public.qa_legacy_mmv_label(v text) returns text
language sql immutable set search_path='' as $$
 select lower(regexp_replace(btrim(v),'\s+',' ','g'))
$$;
create index qa_legacy_mmv_canonical_identity on public.catalog_mmvs
 (market,public.qa_s28f_key(brand),public.qa_legacy_mmv_label(model),public.qa_legacy_mmv_label(official_version_label))
 where status='ACTIVE';

create function public.qa_legacy_mmv_assess(pid bigint) returns jsonb
language plpgsql stable set search_path='' as $$
declare pr public.products; matches jsonb; sources jsonb; candidate jsonb; m public.catalog_mmvs;
 result jsonb; state text; reason text; proven boolean:=false; yr boolean:=false; collision boolean:=false;
begin
 select * into strict pr from public.products where id=pid;
 if not pr.is_active or pr.mmv_id is not null then
  return jsonb_build_object('state','EXACT_MATCH','reason','ALREADY_LINKED_OR_INACTIVE','productId',pr.id,'mmvId',pr.mmv_id);
 end if;
 -- Limit source findings before reading evidence. Archived rows are evidence only,
 -- never the operator task or a decision to be overwritten.
 select coalesce(jsonb_agg(x order by x->>'findingId',x->>'id'),'[]') into sources from (
  select jsonb_build_object('id',e.id,'findingId',f.id,'fingerprint',e.evidence_fingerprint,
   'url',e.source_url,'type',e.source_type,'excerpt',left(e.excerpt,1000),
   'candidate',f.payload->'structuredCandidate','capturedAt',e.captured_at) x
  from (
   select f.* from public.agent_findings f join public.agent_runs r on r.id=f.run_id
   where f.finding_type in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV')
    and public.qa_s28f_key(f.subject->>'brand')=public.qa_s28f_key(pr.brand)
    and lower(btrim(f.subject->>'model'))=lower(btrim(pr.model))
    and r.market='BR' and r.agent_type='MMV_DISCOVERY' and r.status='COMPLETED'
    and r.provider is distinct from 'legacy-product-reconciliation'
   order by f.created_at desc,f.id limit 5
  ) f join public.agent_evidence e on e.finding_id=f.id
  where e.source_url like 'https://%' and length(btrim(e.excerpt))>0
   and e.source_type in('MODEL_PAGE','CONFIGURATOR','PRESS_RELEASE','PRICE_PAGE','TECHNICAL_SHEET','BROCHURE')
   and exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(pr.brand)
    and exists(select from unnest(c.allowed_domains) d where
     lower(split_part(e.source_url,'/',3))=lower(d)
     or lower(split_part(e.source_url,'/',3)) like '%.'||lower(d)))
  order by e.captured_at desc,e.id limit 12
 ) s;
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'identityKey',c.identity_key,
  'brand',c.brand,'model',c.model,'version',c.official_version_label,
  'powertrain',c.powertrain_label,'propulsion',c.propulsion,'sourceFindingId',c.source_finding_id,
  'confirmedFindingId',c.last_confirmed_finding_id,
  'years',(select jsonb_agg(jsonb_build_array(y.model_year,y.status) order by y.model_year)
    from public.catalog_mmv_model_years y where y.mmv_id=c.id)) order by c.id),'[]') into matches
 from public.catalog_mmvs c where c.market='BR' and c.status='ACTIVE'
  and public.qa_s28f_key(c.brand)=public.qa_s28f_key(pr.brand)
  and public.qa_legacy_mmv_label(c.model)=public.qa_legacy_mmv_label(pr.model)
  and (public.qa_legacy_mmv_label(c.official_version_label)=public.qa_legacy_mmv_label(pr.version)
   or exists(select from public.mmv_aliases a where a.canonical_mmv_id=c.id and a.market='BR'
     and a.status='CONFIRMED' and a.decision_event_id is not null
     and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(pr.version)));
 if jsonb_array_length(matches)=1 then
  select * into m from public.catalog_mmvs where id=(matches->0->>'id')::uuid;
  proven:=exists(select from public.agent_mmv_identity_reviews r
     where r.finding_id in(m.source_finding_id,m.last_confirmed_finding_id) and r.identity_key=m.identity_key and r.decision='ACCEPT'
      and not exists(select from public.agent_mmv_identity_reviews newer where newer.finding_id=r.finding_id
       and newer.identity_key=r.identity_key and (newer.created_at,newer.id)>(r.created_at,r.id)))
   or exists(select from public.agent_reviews r
     where r.finding_id in(m.source_finding_id,m.last_confirmed_finding_id) and r.decision='ACCEPT'
      and not exists(select from public.agent_reviews newer where newer.finding_id=r.finding_id
       and (newer.created_at,newer.id)>(r.created_at,r.id)))
   or exists(select from public.agent_runs r join public.agent_findings f on f.run_id=r.id
     where f.id in(m.source_finding_id,m.last_confirmed_finding_id)
      and r.status='COMPLETED' and r.summary->>'canonicalApplied'='true');
  if exists(select from public.agent_reviews r where r.finding_id in(m.source_finding_id,m.last_confirmed_finding_id)
    and r.decision='REJECT' and not exists(select from public.agent_reviews newer where newer.finding_id=r.finding_id
     and (newer.created_at,newer.id)>(r.created_at,r.id))) then proven:=false;end if;
  if exists(select from public.agent_mmv_identity_reviews r where r.finding_id in(m.source_finding_id,m.last_confirmed_finding_id)
    and r.identity_key=m.identity_key and r.decision='REJECT'
    and not exists(select from public.agent_mmv_identity_reviews newer where newer.finding_id=r.finding_id
     and newer.identity_key=r.identity_key and (newer.created_at,newer.id)>(r.created_at,r.id))) then proven:=false;end if;
  yr:=exists(select from public.catalog_mmv_model_years y where y.mmv_id=m.id
    and y.model_year=pr.model_year and y.status='ACTIVE');
  collision:=exists(select from public.products other where other.id<>pr.id
    and other.mmv_id=m.id and other.model_year=pr.model_year);
 end if;
 -- A complete official extraction is a reviewable proposal, not proof by similarity.
 select s->'candidate' into candidate from jsonb_array_elements(sources) s
 where public.qa_s28f_key(s#>>'{candidate,brand}')=public.qa_s28f_key(pr.brand)
  and public.qa_legacy_mmv_label(s#>>'{candidate,model}')=public.qa_legacy_mmv_label(pr.model)
  and public.qa_legacy_mmv_label(s#>>'{candidate,officialVersionLabel}')=public.qa_legacy_mmv_label(pr.version)
  and nullif(btrim(s#>>'{candidate,officialVersionLabel}'),'') is not null
  and s#>'{candidate,extractionWarnings}'='[]'::jsonb
 order by s->>'capturedAt' desc,s->>'id' limit 1;
 if pr.model_year is null or pr.model_year not between 2001 and 2100 or nullif(btrim(pr.version),'') is null then
  state:='REVIEW_REQUIRED';reason:='LEGACY_IDENTITY_OR_MY_INCOMPLETE';
 elsif collision then state:='REVIEW_REQUIRED';reason:='CONFLICTING_PRODUCT_RECORD';
 elsif jsonb_array_length(matches)>1 then state:='REVIEW_REQUIRED';reason:='MULTIPLE_CANONICAL_IDENTITIES';
 elsif m.id is not null and exists(select from jsonb_array_elements(sources) s
   where public.qa_legacy_mmv_label(s#>>'{candidate,officialVersionLabel}')=public.qa_legacy_mmv_label(pr.version)
    and ((nullif(s#>>'{candidate,propulsion}','') is not null and m.propulsion is not null
     and public.qa_legacy_mmv_label(s#>>'{candidate,propulsion}')<>public.qa_legacy_mmv_label(m.propulsion))
     or (nullif(s#>>'{candidate,powertrainLabel}','') is not null and m.powertrain_label is not null
     and public.qa_legacy_mmv_label(s#>>'{candidate,powertrainLabel}')<>public.qa_legacy_mmv_label(m.powertrain_label))))
  then state:='REVIEW_REQUIRED';reason:='CONTRADICTORY_CONFIGURATION_EVIDENCE';
 elsif m.id is not null and proven and yr and public.qa_s28b_fipe_proposal(m.id)->>'reviewBlocked'='false'
  then state:='EXACT_MATCH';reason:='PROVEN_CANONICAL_IDENTITY_AND_MY';
 elsif m.id is not null then state:='REVIEW_REQUIRED';reason:=case when not proven then 'CANONICAL_PROVENANCE_REQUIRED' else 'CANONICAL_MY_REQUIRED' end;
 elsif candidate is not null then state:='NEW_CANONICAL_MMV';reason:='OFFICIAL_IDENTITY_REQUIRES_SUPERVISED_APPROVAL';
 elsif jsonb_array_length(sources)>0 then state:='REVIEW_REQUIRED';reason:='OFFICIAL_EVIDENCE_DOES_NOT_ESTABLISH_LEGACY_TRIM';
 else state:='AWAITING_SOURCE';reason:='NO_OFFICIAL_IDENTITY_EVIDENCE';end if;
 result:=jsonb_build_object('revision','LEGACY_MMV_V1','state',state,'reason',reason,
  'productId',pr.id,'brand',pr.brand,'model',pr.model,'version',pr.version,'modelYear',pr.model_year,
  'identity',jsonb_build_array(pr.brand,pr.model,pr.version,pr.model_year,pr.mmv_id,pr.is_active),
  'matches',matches,'candidate',candidate,'sources',sources,'canonicalProven',proven,'canonicalMy',yr,
  'collision',collision,'mmvId',m.id);
 -- Canonical fields and relationships, not volatile scan timestamps, drive replay.
 return result||jsonb_build_object('evidenceVersion',md5(jsonb_build_array(result-'sources'-'matches',
  (select jsonb_agg(x order by x::text) from (select distinct s-'id'-'findingId'-'capturedAt' x from jsonb_array_elements(sources)s) signatures),
  (select jsonb_agg(x order by x::text) from (select s-'sourceFindingId'-'confirmedFindingId' x from jsonb_array_elements(matches)s) signatures)
 )::text));
end $$;

-- Apply only the association, under product/MMV locks. Never update identity columns,
-- MY, specs, FIPE or prices. A confirmed canonical MY is mandatory for automatic reuse.
create function public.qa_legacy_mmv_link(pid bigint, expected text) returns jsonb
language plpgsql set search_path='' as $$
declare pr public.products; a jsonb; mid uuid;
begin
 select * into strict pr from public.products where id=pid for update nowait;
 a:=public.qa_legacy_mmv_assess(pid);
 if a->>'evidenceVersion' is distinct from expected or a->>'state'<>'EXACT_MATCH'
  or pr.mmv_id is not null then raise exception 'LEGACY_MMV_STALE_OR_UNPROVEN';end if;
 mid:=(a->>'mmvId')::uuid;
 perform 1 from public.catalog_mmvs where id=mid for update nowait;
 perform 1 from public.catalog_mmv_model_years where mmv_id=mid and model_year=pr.model_year for share nowait;
 perform pg_advisory_xact_lock(hashtextextended(mid::text||':'||pr.model_year::text,928));
 if public.qa_legacy_mmv_assess(pid)->>'evidenceVersion' is distinct from expected
 then raise exception 'LEGACY_MMV_CANONICAL_CHANGED';end if;
 -- Revalidate after acquiring the canonical identity lock.
 if exists(select from public.products p where p.id<>pid and p.mmv_id=mid and p.model_year=pr.model_year)
 then raise exception 'LEGACY_MMV_PRODUCT_CONFLICT';end if;
 update public.products set mmv_id=mid where id=pid and mmv_id is null;
 -- Wake the existing independent Spec/Price evaluator in this same Planner pass.
 update public.qa_s28e_windows set planner_checkpoint=null,enrichment=enrichment-'hour'
  where brand=public.qa_s28f_key(pr.brand);
 return a||jsonb_build_object('linked',true,'productReused',true,'appliedAt',clock_timestamp());
end $$;

-- Current evaluations get their own run, job and finding. Archive entries are read only.
create function public.qa_legacy_mmv_execute(p public.qa_execution_policy_revisions, pid bigint, a jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare pr public.products; j public.agent_jobs; rid uuid:=gen_random_uuid(); fid uuid;
 proposal jsonb; item jsonb; subject jsonb; result jsonb:=a; kind text:='AMBIGUOUS_MMV'; e jsonb;
begin
 select * into strict pr from public.products where id=pid for update nowait;
 if a is distinct from public.qa_legacy_mmv_assess(pid) then raise exception 'LEGACY_MMV_STALE_EVALUATION';end if;
 subject:=jsonb_build_object('productId',pid::text,'brand',pr.brand,'model',pr.model,
  'officialVersionLabel',pr.version,'modelYear',pr.model_year,'mmvId',a->'mmvId');
 if a->>'state'='NEW_CANONICAL_MMV' then
  kind:='NEW_VERSION';
  item:=public.s26_normalize_mmv_identity((a->'candidate')||jsonb_build_object('identityKey',
   jsonb_build_array('mmv-current:v2',lower(pr.brand),lower(pr.model),lower(pr.version),null)::text));
  proposal:=jsonb_build_object('action','STAGE_MMV_IDENTITIES','market','BR','identities',jsonb_build_array(item));
 elsif a->>'reason'='CANONICAL_MY_REQUIRED' and a#>>'{candidate,modelYear}'=pr.model_year::text
  and pr.model_year>=public.qa_s28l_catalog_max((a->>'mmvId')::uuid) then
  kind:='NEW_PRODUCT_YEAR';
  proposal:=jsonb_build_object('action','STAGE_PRODUCT_YEAR','mmvId',a->'mmvId','modelYear',pr.model_year,'status','ACTIVE');
 end if;
 insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
 values(case when kind='NEW_PRODUCT_YEAR' then 'PRODUCT_YEAR' else 'MMV_DISCOVERY' end,'RUNNING','BR',pr.brand,p.actor_id,jsonb_build_object(
  'provider','legacy-product-reconciliation','productId',pid::text,'mmvId',a->'mmvId','modelYear',pr.model_year,
  's28Planner',jsonb_build_object('target',jsonb_build_object('productId',pid::text,'mmvId',a->'mmvId',
   'modelYear',pr.model_year,'model',pr.model,'version',pr.version),
   'origin','S28B_BRAND_PLANNER','reason','MISSING_PRODUCT_MMV','policyRevision',p.version,
   'evidenceVersion',a->>'evidenceVersion','maximumProviderCalls',0,'maximumUsd',0))) returning * into j;
 update public.agent_jobs set claimed_at=now() where id=j.id;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
   started_at,completed_at,input,summary,created_by)
 values(rid,j.job_type,'COMPLETED','BR',pr.brand,'legacy-product-reconciliation',
   'DETERMINISTIC_LEGACY_RECONCILIATION','28.RECONCILE.1',clock_timestamp(),clock_timestamp(),j.input,'{}',p.actor_id);
 if a->>'state'='EXACT_MATCH' then
  result:=public.qa_legacy_mmv_link(pid,a->>'evidenceVersion');
 elsif a->>'state' in('NEW_CANONICAL_MMV','REVIEW_REQUIRED') then
  insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,proposal,payload)
  values(gen_random_uuid(),rid,kind,a->>'evidenceVersion','legacy-product:'||pid::text,
   concat_ws(' ',pr.brand,pr.model,pr.version)||': reconciliar produto existente',
   'Avaliação atual do produto '||pid::text||': '||(a->>'reason')||'. Preservar identidade, ano-modelo e dados; validar evidência oficial antes do vínculo.',
   true,subject,proposal,jsonb_build_object('reasonCode','LEGACY_PRODUCT_IDENTITY_GAP',
    'reconciliation',a-'sources','structuredCandidate',a->'candidate',
    'reassessment',jsonb_build_object('justification','Current bounded evaluation of an active product without canonical MMV; no historical decision is reused.')))
  returning id into fid;
  for e in select value from jsonb_array_elements(a->'sources') loop
   insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,title,excerpt,evidence_fingerprint,metadata,captured_at)
   values(gen_random_uuid(),fid,e->>'type',e->>'url',split_part(e->>'url','/',3),'Evidência oficial reavaliada',e->>'excerpt',e->>'fingerprint',
    jsonb_build_object('sourceEvidenceId',e->>'id','sourceFindingId',e->>'findingId','evaluationVersion',a->>'evidenceVersion'),(e->>'capturedAt')::timestamptz)
   on conflict(finding_id,evidence_fingerprint) do nothing;
  end loop;
  result:=a||jsonb_build_object('findingId',fid,'reviewKind',kind,'automaticIdentityApplied',false);
 end if;
 result:=result||jsonb_build_object('jobId',j.id,'runId',rid,'aiCalls',0,'costUsd',0,'evaluatedAt',clock_timestamp());
 update public.agent_runs set summary=result where id=rid;
 -- Deliberately use the established completion contract; this is executed work,
 -- not a candidate reported as a successful agent run.
 perform public.complete_agent_job(j.id,rid);
 return result;
end $$;

-- A small outbox invalidates evaluations on real dependency/evidence changes.
-- It does not fingerprint the catalog on each Worker poll.
create table public.qa_legacy_mmv_dependency_checks(
 mmv_id uuid primary key references public.catalog_mmvs(id) on delete restrict,
 evaluated_at timestamptz not null default clock_timestamp(),next_at timestamptz not null,
 attempts integer not null default 0,receipt jsonb not null default '{}'
);
alter table public.qa_legacy_mmv_dependency_checks enable row level security;
revoke all on public.qa_legacy_mmv_dependency_checks from public,anon,authenticated,service_role;
grant select on public.qa_legacy_mmv_dependency_checks to service_role;
create index qa_legacy_mmv_dependencies_due on public.qa_legacy_mmv_dependency_checks(next_at,mmv_id);
create table public.qa_legacy_mmv_dirty_brands(brand text primary key,changed_at timestamptz not null default clock_timestamp());
alter table public.qa_legacy_mmv_dirty_brands enable row level security;
revoke all on public.qa_legacy_mmv_dirty_brands from public,anon,authenticated,service_role;
create function public.qa_legacy_mmv_dirty() returns trigger language plpgsql security definer set search_path='' as $$
declare b text; f public.agent_findings;
begin
 if tg_table_name='products' then
  if tg_op='UPDATE' and (new.brand,new.model,new.version,new.model_year,new.mmv_id,new.is_active)
   is not distinct from (old.brand,old.model,old.version,old.model_year,old.mmv_id,old.is_active) then return new;end if;
  b:=new.brand;
  if tg_op='UPDATE' and old.mmv_id is null and new.mmv_id is not null then
   update public.qa_legacy_mmv_reconciliations set outcome='EXACT_MATCH',next_at='infinity',
    receipt=receipt||jsonb_build_object('canonicalResolution',jsonb_build_object(
     'mmvId',new.mmv_id,'productReused',true,'resolvedAt',clock_timestamp())),attempts=0
    where product_id=new.id;
  end if;
 elsif tg_table_name='catalog_mmvs' then b:=new.brand;
 elsif tg_table_name in('catalog_mmv_model_years','catalog_mmv_fipe_mappings') then
  select brand into b from public.catalog_mmvs where id=new.mmv_id;
 elsif tg_table_name='agent_findings' then
  if exists(select from public.agent_runs where id=new.run_id and provider='legacy-product-reconciliation') then return new;end if;
  if new.finding_type not in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV') then return new;end if;
  b:=new.subject->>'brand';
 elsif tg_table_name='agent_evidence' then
  select * into f from public.agent_findings where id=new.finding_id;
  if exists(select from public.agent_runs where id=f.run_id and provider='legacy-product-reconciliation') then return new;end if;
  b:=f.subject->>'brand';
 elsif tg_table_name in('agent_reviews','agent_mmv_identity_reviews') then
  select * into f from public.agent_findings where id=new.finding_id;
  b:=f.subject->>'brand';
 end if;
 if b is not null then
  insert into public.qa_legacy_mmv_dirty_brands(brand) values(public.qa_s28f_key(b))
   on conflict(brand) do update set changed_at=excluded.changed_at;
  update public.qa_s28e_windows set planner_checkpoint=null,enrichment=enrichment-'hour'
   where brand=public.qa_s28f_key(b);
 end if;
 return new;
end $$;
create trigger qa_legacy_mmv_dirty_product after insert or update on public.products for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_canonical after insert or update on public.catalog_mmvs for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_my after insert or update on public.catalog_mmv_model_years for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_fipe after insert or update on public.catalog_mmv_fipe_mappings for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_finding after insert on public.agent_findings for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_evidence after insert on public.agent_evidence for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_review after insert on public.agent_reviews for each row execute function public.qa_legacy_mmv_dirty();
create trigger qa_legacy_mmv_dirty_identity_review after insert on public.agent_mmv_identity_reviews for each row execute function public.qa_legacy_mmv_dirty();

-- Existing decision RPCs remain the only publication path. Reject stale
-- product-specific proposals before either a vote or a canonical write is committed.
create function public.qa_legacy_mmv_review_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare f public.agent_findings; a jsonb;
begin
 select af.* into f from public.agent_findings af join public.agent_runs r on r.id=af.run_id
  where af.id=new.finding_id and r.provider='legacy-product-reconciliation';
 if not found then return new;end if;
 a:=public.qa_legacy_mmv_assess((f.subject->>'productId')::bigint);
 if a->>'evidenceVersion' is distinct from f.fingerprint then
  raise exception using errcode='40001',message='LEGACY_MMV_REVIEW_STALE';
 end if;
 return new;
end $$;
create trigger qa_legacy_mmv_review_guard before insert on public.agent_reviews for each row execute function public.qa_legacy_mmv_review_guard();
create trigger qa_legacy_mmv_identity_review_guard before insert on public.agent_mmv_identity_reviews for each row execute function public.qa_legacy_mmv_review_guard();

create function public.qa_legacy_mmv_tick(p public.qa_execution_policy_revisions) returns void
language plpgsql set search_path='' as $$
declare pr public.products; prev public.qa_legacy_mmv_reconciliations; a jsonb; result jsonb;
 retry integer; b record; next_due timestamptz; started timestamptz:=clock_timestamp();
begin
 if p.paused or p.mode not in('SUPERVISED','AUTONOMOUS') or p.actor_id is null
  or not exists(select from public.qa_budget_policy where singleton and enabled)
  or public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
  or exists(select from public.agent_jobs where status='RUNNING')
  or exists(select from public.watcher_schedule_jobs where status='RUNNING')
  or not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update nowait;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions) then return;end if;
 for b in select * from public.qa_legacy_mmv_dirty_brands order by brand limit 8 for update skip locked loop
  update public.qa_legacy_mmv_reconciliations r set next_at=now()
   from public.products target where target.id=r.product_id and target.is_active and target.mmv_id is null
    and public.qa_s28f_key(target.brand)=b.brand;
  update public.qa_legacy_mmv_dependency_checks d set next_at=now(),attempts=0
   from public.catalog_mmvs cm where cm.id=d.mmv_id and public.qa_s28f_key(cm.brand)=b.brand;
  delete from public.qa_legacy_mmv_dirty_brands where brand=b.brand;
 end loop;
 -- LIMIT is applied to cheap indexed targets BEFORE any evidence/identity computation.
 for pr in select target.* from public.products target
  left join public.qa_legacy_mmv_reconciliations r on r.product_id=target.id
  where target.is_active and target.mmv_id is null and coalesce(r.next_at,'-infinity')<=now()
   and public.qa_s28f_key(target.brand) in(select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true')
   and public.qa_s28_brand_policy_reason(p,target.brand,'MMV_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and exists(select from public.qa_s28e_windows w where w.agent='MMV_DISCOVERY'
    and w.brand=public.qa_s28f_key(target.brand) and w.scanned_at is not null
    and now()<w.scanned_at+interval '1 hour')
  order by coalesce(r.evaluated_at,'-infinity'),target.id limit 8
 loop
  if clock_timestamp()-started>interval '1 second' then exit;end if;
  select * into prev from public.qa_legacy_mmv_reconciliations where product_id=pr.id;
  select coalesce(min(next_at),now()+interval '6 hours') into next_due from public.qa_s28e_windows
   where agent='MMV_DISCOVERY' and brand=public.qa_s28f_key(pr.brand);
  a:=null;
  begin
   a:=public.qa_legacy_mmv_assess(pr.id);
   if prev.evidence_version=a->>'evidenceVersion' and prev.outcome<>'BACKOFF' then
    update public.qa_legacy_mmv_reconciliations set next_at=next_due,evaluated_at=clock_timestamp() where product_id=pr.id;
    continue;
   end if;
   result:=public.qa_legacy_mmv_execute(p,pr.id,a);
   insert into public.qa_legacy_mmv_reconciliations(product_id,evidence_version,outcome,receipt,next_at,job_id,finding_id)
   values(pr.id,a->>'evidenceVersion',a->>'state',result,next_due,(result->>'jobId')::uuid,(result->>'findingId')::uuid)
   on conflict(product_id) do update set evidence_version=excluded.evidence_version,outcome=excluded.outcome,
    receipt=excluded.receipt,evaluated_at=clock_timestamp(),next_at=excluded.next_at,job_id=excluded.job_id,
    finding_id=excluded.finding_id,attempts=0;
  exception when query_canceled or others then
   retry:=least(3,case when prev.evidence_version=coalesce(a->>'evidenceVersion','ASSESSMENT_FAILED') then prev.attempts+1 else 1 end);
   insert into public.qa_legacy_mmv_reconciliations(product_id,evidence_version,outcome,receipt,next_at,attempts)
   values(pr.id,coalesce(a->>'evidenceVersion','ASSESSMENT_FAILED'),case when retry>=3 then 'WAIT_CHANGED_EVIDENCE' else 'BACKOFF' end,
    jsonb_build_object('state','PLAN_ERROR','sqlstate',sqlstate,'productId',pr.id),now()+interval '1 hour'*(2^least(retry,5)),retry)
   on conflict(product_id) do update set evidence_version=excluded.evidence_version,outcome=excluded.outcome,
    receipt=excluded.receipt,evaluated_at=clock_timestamp(),next_at=excluded.next_at,attempts=excluded.attempts;
   if sqlstate='57014' then exit;end if;
  end;
 end loop;
end $$;

create function public.qa_legacy_mmv_dependencies_due(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.catalog_mmvs cm left join public.qa_legacy_mmv_dependency_checks d on d.mmv_id=cm.id
  where cm.status='ACTIVE' and cm.market='BR' and coalesce(d.next_at,'-infinity')<=now()
   and (public.qa_s28_brand_policy_reason(p,cm.brand,'FIPE_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
    or public.qa_s28_brand_policy_reason(p,cm.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'))
$$;
create function public.qa_legacy_mmv_dependencies(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare cm public.catalog_mmvs; stage text; scope jsonb; proposal jsonb; dispatch jsonb;
 next_due timestamptz; attempts integer; started timestamptz:=clock_timestamp();
begin
 if p.paused or p.mode not in('SUPERVISED','AUTONOMOUS') or p.actor_id is null
  or exists(select from public.agent_jobs j where j.status='RUNNING' or (j.status='QUEUED'
   and public.qa_s28_job_start_allowed(p,j) and public.qa_s28e_open(p,j))) then return;end if;
 -- No proposal/fingerprint/year-history function occurs in this target selection.
 for cm in select target.* from public.catalog_mmvs target
  left join public.qa_legacy_mmv_dependency_checks d on d.mmv_id=target.id
  where target.status='ACTIVE' and target.market='BR' and coalesce(d.next_at,'-infinity')<=now()
   and (public.qa_s28_brand_policy_reason(p,target.brand,'FIPE_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
    or public.qa_s28_brand_policy_reason(p,target.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK')
  order by coalesce(d.evaluated_at,'-infinity'),target.id limit 2
 loop
  if clock_timestamp()-started>interval '1 second' then exit;end if;
  select coalesce(min(w.next_at),now()+interval '6 hours') into next_due from public.qa_s28e_windows w
   where w.brand=public.qa_s28f_key(cm.brand) and w.agent in('FIPE_DISCOVERY','PRODUCT_YEAR') and w.next_at>now();
  begin
   foreach stage in array array['FIPE_DISCOVERY','PRODUCT_YEAR'] loop
    if public.qa_s28_brand_policy_reason(p,cm.brand,stage,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
    scope:=public.qa_s28b_fipe_proposal(cm.id);
    if stage='PRODUCT_YEAR' then scope:=public.qa_s28b_stage_proposal(stage,cm.brand,scope->'target',null);end if;
    if scope is null or (stage='FIPE_DISCOVERY' and (scope->>'eligibility' is distinct from 'ELIGIBLE' or scope->>'reviewBlocked' is distinct from 'false'))
     or (stage='PRODUCT_YEAR' and scope->>'eligibility' is distinct from 'true') then continue;end if;
    if stage='FIPE_DISCOVERY' and exists(select from public.agent_jobs prior where prior.job_type=stage
     and prior.status='COMPLETED' and prior.input->>'mmvId'=cm.id::text
     and prior.completed_at>=coalesce((scope->>'fipeWindow')::timestamptz,now()-interval '30 days')) then continue;end if;
    if exists(select from public.agent_jobs prior where prior.job_type=stage and prior.input->>'mmvId'=cm.id::text
     and (prior.status in('QUEUED','RUNNING') or prior.input#>>'{s28Planner,evidenceVersion}'=scope->>'evidenceVersion')) then continue;end if;
    proposal:=jsonb_build_array(jsonb_build_object('agent',stage,'market','BR','brand',upper(btrim(cm.brand)),
     'target',scope->'target','state','READY','reason','INCREMENTAL_CANONICAL_EVIDENCE',
     'priority',coalesce(p.profiles#>>array['brandPlanner','priorityByStage',stage],'P2'),
     'evidenceVersion',scope->>'evidenceVersion','dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,
     'idempotencyKey',encode(sha256(convert_to(jsonb_build_array(stage,scope->'target',scope->>'evidenceVersion')::text,'UTF8')),'hex')));
    dispatch:=public.qa_s28b_materialize_work(p.version,proposal,p.actor_id,false);
    if exists(select from public.agent_jobs j where j.status='RUNNING' or (j.status='QUEUED'
      and public.qa_s28_job_start_allowed(p,j) and public.qa_s28e_open(p,j))) then exit;end if;
   end loop;
   insert into public.qa_legacy_mmv_dependency_checks(mmv_id,next_at,receipt) values(cm.id,next_due,coalesce(dispatch,'{}'))
   on conflict(mmv_id) do update set evaluated_at=clock_timestamp(),next_at=excluded.next_at,attempts=0,receipt=excluded.receipt;
  exception when query_canceled or others then
   select least(3,d.attempts+1) into attempts from public.qa_legacy_mmv_dependency_checks d where d.mmv_id=cm.id;
   attempts:=coalesce(attempts,1);
   insert into public.qa_legacy_mmv_dependency_checks(mmv_id,next_at,attempts,receipt)
   values(cm.id,case when attempts>=3 then 'infinity'::timestamptz else now()+interval '1 hour'*(2^attempts) end,attempts,
    jsonb_build_object('state',case when attempts>=3 then 'WAIT_CHANGED_EVIDENCE' else 'BACKOFF' end,'sqlstate',sqlstate))
   on conflict(mmv_id) do update set evaluated_at=clock_timestamp(),next_at=excluded.next_at,attempts=excluded.attempts,receipt=excluded.receipt;
   if sqlstate='57014' then exit;end if;
  end;
  if exists(select from public.agent_jobs j where j.status='RUNNING' or (j.status='QUEUED'
   and public.qa_s28_job_start_allowed(p,j) and public.qa_s28e_open(p,j))) then exit;end if;
 end loop;
end $$;

-- Integrate before the unchanged-checkpoint early return. No new manual dispatch RPC.
do $bootstrap$
declare src text; a integer; b integer;
begin
 src:=replace(pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure),chr(13),'');
 a:=strpos(src,' -- An operator-enabled brand gets one natural initial read. No schedule/policy mutation.');
 b:=strpos(src,' for e in select ev.*');
 if a=0 or b<=a then raise exception 'LEGACY_MMV_BOOTSTRAP_SELECTION_DRIFT';end if;
 src:=overlay(src placing $new$
 -- Materialize activation history ONCE per enabled connector, not once per historical job.
 if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
 and not exists(select from public.agent_jobs where status='RUNNING') then
  for connector in
   with enabled as materialized (
    select t.brand,c.id,c.fingerprint,public.qa_s28g_enabled_since(t.brand) enabled_at
    from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
    where t.market='BR' and t.enabled
     and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
     and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true'
   )
   select enabled.* from enabled where not exists(select from public.agent_jobs j
    where upper(btrim(j.brand))=upper(btrim(enabled.brand)) and j.job_type='SOURCE_MONITOR'
     and (j.status in('QUEUED','RUNNING') or j.created_at>=coalesce(enabled.enabled_at,'-infinity'::timestamptz)))
   order by enabled.brand limit 1
  loop
   created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
   update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
    'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'bootstrap',true)) where id=created.id;
  end loop;
 end if;
$new$ from a for b-a);
 execute src;
end $bootstrap$;
do $patch$
declare src text; old text:=$old$    checkpoint:=public.qa_s28e_checkpoint(p);$old$; a integer; b integer;
begin
 src:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 if strpos(src,old)=0 or strpos(src,'qa_legacy_mmv_tick')>0 then raise exception 'LEGACY_MMV_CLAIM_DRIFT';end if;
 src:=replace(src,old,'    perform public.qa_legacy_mmv_tick(p);'||chr(10)||old);
 old:=$old$and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j)) then return; end if;$old$;
 if strpos(src,old)=0 then raise exception 'LEGACY_MMV_IDLE_CHECKPOINT_DRIFT';end if;
 src:=replace(src,old,$new$and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j))
      and not public.qa_legacy_mmv_dependencies_due(p) then return; end if;$new$);
 a:=strpos(src,'  -- Reuse the existing materializer for bounded FIPE -> deterministic MY work.');
 b:=strpos(src,'  -- Incremental deterministic Brand work uses the existing SOURCE_MONITOR transport.');
 if a=0 or b<=a then raise exception 'LEGACY_MMV_DEPENDENCY_SELECTION_DRIFT';end if;
 src:=overlay(src placing '  perform public.qa_legacy_mmv_dependencies(p);'||chr(10)||chr(10) from a for b-a);
 execute src;
end $patch$;
-- Extend the existing zero-provider admission branch, preserving every other guard.
do $admission$
declare src text; old text:=$old$j.input->>'provider' in ('official-panel','fipe-reference')$old$;
begin
 src:=pg_get_functiondef('public.qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 if strpos(src,old)=0 then raise exception 'LEGACY_MMV_ADMISSION_DRIFT';end if;
 src:=replace(src,old,$new$j.input->>'provider' in ('official-panel','fipe-reference','legacy-product-reconciliation')$new$);
 old:=$old$or (j.input->>'provider'='fipe-reference' and j.job_type='PRODUCT_YEAR'$old$;
 if strpos(src,old)=0 then raise exception 'LEGACY_MMV_ADMISSION_SCOPE_DRIFT';end if;
 src:=replace(src,old,$new$or (j.input->>'provider'='legacy-product-reconciliation' and j.job_type in('MMV_DISCOVERY','PRODUCT_YEAR')
      and exists(select from public.products lp where lp.id::text=j.input->>'productId' and lp.is_active
       and lp.mmv_id is null and lp.brand=j.brand)
      and exists(select from public.qa_budget_policy where singleton and enabled)
      and exists(select from public.qa_s28e_windows w where w.agent='MMV_DISCOVERY'
       and w.brand=public.qa_s28f_key(j.brand) and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour'))
    or (j.input->>'provider'='fipe-reference' and j.job_type='PRODUCT_YEAR'$new$);
 execute src;
end $admission$;
-- Resolve a product obligation from the association, never merely from an MMV
-- with a similar label. Keep the archive lookup ahead of this live condition.
do $review_state$
declare src text; old text:=$old$  select * into f from public.agent_findings where id=ref;
  if not found then return '{"state":"EXCLUDED","reason":"NOT_FOUND"}';end if;$old$;
begin
 src:=pg_get_functiondef('public.qa_review_state(text,uuid)'::regprocedure);
 if strpos(src,old)=0 then raise exception 'LEGACY_MMV_REVIEW_STATE_DRIFT';end if;
 src:=replace(src,old,old||$new$
  if f.payload->>'reasonCode'='LEGACY_PRODUCT_IDENTITY_GAP' and exists(
   select from public.products lp join public.catalog_mmvs cm on cm.id=lp.mmv_id
   join public.catalog_mmv_model_years cy on cy.mmv_id=cm.id and cy.model_year=lp.model_year and cy.status='ACTIVE'
   where lp.id::text=f.subject->>'productId' and lp.model_year::text=f.subject->>'modelYear'
    and public.qa_s28f_key(lp.brand)=public.qa_s28f_key(cm.brand)
    and cm.market='BR' and cm.status='ACTIVE')
  then return '{"state":"RESOLVED","reason":"EXISTING_PRODUCT_CANONICAL_LINK_CONFIRMED"}';end if;
$new$);
 execute src;
end $review_state$;
do $permissions$
declare f record;
begin
 for f in select oid::regprocedure signature from pg_proc where pronamespace='public'::regnamespace
  and proname like 'qa_legacy_mmv_%' loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
 end loop;
end $permissions$;
notify pgrst,'reload schema';
