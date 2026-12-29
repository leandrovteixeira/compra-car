-- QA only; no financial or canonical data is changed by this migration.
do $$ begin
 if not exists(select from public.qa_execution_policy_revisions where version=696 and mode='SUPERVISED'
  and day_usd=.1 and month_usd=10 and global_slots=1) then raise exception 'QA_696_REQUIRED';end if;
end $$;
create table public.qa_commercial_artifacts (
 sha256 text primary key check(sha256 ~ '^[a-f0-9]{64}$'),
 gzip_base64 text not null, compressed_sha256 text not null, byte_length int not null check(byte_length between 0 and 8000000),
 content_type text not null, created_at timestamptz not null default now()
);
create table public.qa_commercial_evidence (
 id uuid primary key default gen_random_uuid(), brand text not null,
 fingerprint text not null, run_id uuid not null references public.agent_runs(id),
 snapshot_id uuid not null references public.agent_source_snapshots(id),
 artifact_sha256 text not null references public.qa_commercial_artifacts(sha256),
 evidence jsonb not null, reconciliation jsonb not null,
 finding_id uuid references public.agent_findings(id), observed_at timestamptz not null default now(),
 unique(brand,fingerprint)
);
create index qa_commercial_evidence_brand_seen on public.qa_commercial_evidence(brand,observed_at desc);
create index qa_commercial_snapshots_latest on public.agent_source_snapshots(brand,source_url,observed_at desc)
 where semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1';
alter table public.qa_commercial_artifacts enable row level security;
alter table public.qa_commercial_evidence enable row level security;
revoke all on public.qa_commercial_artifacts,public.qa_commercial_evidence from public,anon,authenticated;
grant select,insert,update on public.qa_commercial_artifacts,public.qa_commercial_evidence to service_role;

create function public.qa_commercial_source_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select coalesce(j.job_type='SOURCE_MONITOR' and j.market='BR' and j.input->>'provider'='commercial-source'
 and j.input->>'revision'=p.version::text and j.created_by=p.actor_id
 and j.input->>'maximumProviderCalls'='0' and j.input->>'maximumUsd'='0'
 and p.mode='SUPERVISED' and not p.paused
 and public.qa_s28_brand_policy_reason(p,j.brand,'PRICE_INTELLIGENCE',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 and (p.profiles#>>'{agentSchedules,PRICE_INTELLIGENCE,autoRun}'='true' or exists(
  select from public.qa_s28e_windows w where w.agent='PRICE_INTELLIGENCE' and w.brand=public.qa_s28f_key(j.brand)
  and w.scanned_at>now()-interval '1 hour'))
 and not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN',false)
$$;
create function public.qa_commercial_url_allowed(b text,u text)
returns boolean language sql stable set search_path='' as $$
 select coalesce(u ~ '^https://[a-zA-Z0-9.-]+/' and exists(
  select from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id
  cross join lateral unnest(c.allowed_domains) d
  where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(b)
  and (lower(substring(u from '^https://([^/]+)'))=lower(d)
    or lower(substring(u from '^https://([^/]+)')) like '%.'||lower(d))),false)
$$;

create function public.qa_commercial_source_context(p_job uuid,p_claimed timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;p public.qa_execution_policy_revisions;rid uuid;c public.brand_connectors;seeds jsonb;targets jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed for update;
 if not public.qa_commercial_source_allowed(p,j) then raise exception 'COMMERCIAL_SCOPE_DENIED';end if;
 select bc.* into strict c from public.brand_connectors bc join public.brand_connector_targets t on t.id=bc.target_id
 where bc.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(j.brand);
 rid:=(j.input->>'commercialRunId')::uuid;
 if rid is null then
  rid:=gen_random_uuid();
  insert into public.agent_runs(id,agent_type,status,market,brand,provider,started_at,input,summary,created_by,schema_version)
  values(rid,'PRICE_INTELLIGENCE','RUNNING','BR',j.brand,'commercial-source',clock_timestamp(),
   jsonb_build_object('jobId',j.id,'policyRevision',p.version,'maximumProviderCalls',0,'maximumUsd',0),
   '{}',j.created_by,'COMMERCIAL_SOURCE_V1');
  update public.agent_jobs set input=input||jsonb_build_object('commercialRunId',rid),updated_at=now() where id=j.id;
 end if;
 select jsonb_agg(jsonb_build_object('url',e->>'url','category',e->>'type')) into seeds from (
  select e from jsonb_array_elements(c.source_entries) e
  where e->>'type' in ('MODEL_INDEX','MODEL_PAGE','PRICE_LIST','MEDIA_CENTER','CONFIGURATOR')
  order by case e->>'type' when 'MODEL_INDEX' then 0 when 'MODEL_PAGE' then 1 else 2 end,(e->>'priority')::int limit 4) q;
 seeds:=coalesce(seeds,'[]')||coalesce((select jsonb_agg(jsonb_build_object('url',known.source_url,
  'category',known.semantic_document#>>'{commercial,category}')) from (
   select distinct on(s.source_url) s.source_url,s.semantic_document from public.agent_source_snapshots s
   where s.market='BR' and s.brand=j.brand and s.observed_at>now()-interval '7 days'
    and s.semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1'
    and public.qa_commercial_url_allowed(j.brand,s.source_url)
    and not exists(select from jsonb_array_elements(seeds) seed where seed->>'url'=s.source_url)
    and exists(select from public.qa_commercial_evidence ce where ce.snapshot_id=s.id and ce.evidence->>'kind' in('MSRP','PROMOTIONAL'))
   order by s.source_url,s.observed_at desc limit 3) known),'[]');
 select coalesce(jsonb_agg(jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'brand',pr.brand,
  'model',pr.model,'version',pr.version,'modelYear',pr.model_year,'aliases',coalesce((
   select jsonb_agg(observed_label) from public.price_identity_reconciliation_cache a
   where a.product_id=pr.id and a.confidence>=.8),'[]'))),'[]') into targets
 from public.products pr join public.catalog_mmvs m on m.id=pr.mmv_id and m.status='ACTIVE'
 where pr.is_active and public.qa_s28f_key(pr.brand)=public.qa_s28f_key(j.brand);
 return jsonb_build_object('runId',rid,'brand',j.brand,'domains',c.allowed_domains,'seeds',seeds,'targets',targets);
end $$;

create function public.qa_commercial_source_capture(p_job uuid,p_claimed timestamptz,p_run uuid,p_capture jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;p public.qa_execution_policy_revisions;sid uuid; item jsonb;e jsonb;recon jsonb;
 fid uuid; existing uuid;key text;subject jsonb;proposal jsonb;pid bigint;pr public.products;
 kind text;model_label text;found_count int:=0;seen_count int:=0;bodyhash text;artifact jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed for update;
 if not public.qa_commercial_source_allowed(p,j) or j.input->>'commercialRunId' is distinct from p_run::text
  or not public.qa_commercial_url_allowed(j.brand,p_capture->>'url')
  or p_capture->>'sha256' !~ '^[a-f0-9]{64}$' or length(p_capture->>'text')>300000
  or length(p_capture->>'gzipBase64')>12000000 or jsonb_array_length(p_capture->'matches')>250
 then raise exception 'COMMERCIAL_CAPTURE_INVALID';end if;
 bodyhash:=encode(sha256(decode(p_capture->>'gzipBase64','base64')),'hex');
 insert into public.qa_commercial_artifacts(sha256,gzip_base64,compressed_sha256,byte_length,content_type)
 values(p_capture->>'sha256',p_capture->>'gzipBase64',bodyhash,(p_capture->>'byteLength')::int,p_capture->>'contentType')
 on conflict(sha256) do nothing;
 for artifact in select value from jsonb_array_elements(coalesce(p_capture->'artifacts','[]')) loop
  if artifact->>'sha256' !~ '^[a-f0-9]{64}$' or (artifact->>'byteLength')::int>4000000
   or length(artifact->>'gzipBase64')>6000000 then raise exception 'COMMERCIAL_RENDER_ARTIFACT_INVALID';end if;
  insert into public.qa_commercial_artifacts(sha256,gzip_base64,compressed_sha256,byte_length,content_type)
  values(artifact->>'sha256',artifact->>'gzipBase64',encode(sha256(decode(artifact->>'gzipBase64','base64')),'hex'),
    (artifact->>'byteLength')::int,artifact->>'contentType') on conflict(sha256) do nothing;
 end loop;
 select ss.id into sid from public.agent_source_snapshots ss where ss.market='BR' and ss.brand=j.brand
  and ss.source_url=p_capture->>'url' and ss.content_sha256=p_capture->>'sha256'
  and ss.semantic_document#>>'{commercial,jobId}'=j.id::text order by ss.observed_at desc limit 1;
 if sid is null then
 insert into public.agent_source_snapshots(market,brand,source_url,source_type,http_status,content_sha256,normalized_sha256,semantic_document,observed_at)
 values('BR',j.brand,p_capture->>'url',case when p_capture->>'contentType' like '%pdf%' then 'TECHNICAL_SHEET' else 'MODEL_PAGE' end,
  200,p_capture->>'sha256',encode(sha256(convert_to(p_capture->>'text','UTF8')),'hex'),
  jsonb_build_object('revision','28G.1','text',coalesce(p_capture#>>'{sourceDocument,text}',p_capture->>'text'),
   'vehicles',coalesce(p_capture#>'{sourceDocument,vehicles}','[]'::jsonb),
   'fingerprint',coalesce(p_capture#>>'{sourceDocument,fingerprint}',encode(sha256(convert_to(p_capture->>'text','UTF8')),'hex')),
   'commercial',jsonb_build_object('revision','COMMERCIAL_SOURCE_V1','jobId',j.id,'runId',p_run,
    'discoveredFrom',p_capture->'discoveredFrom','category',p_capture->>'category','receipts',p_capture->'receipts','fullText',p_capture->>'text',
    'artifactSha256',p_capture->>'sha256','additionalArtifacts',p_capture->'artifacts' #- '{0,gzipBase64}')),clock_timestamp()) returning id into sid;
 end if;
 for item in select value from jsonb_array_elements(p_capture->'matches') loop
  e:=item->'evidence';recon:=item-'evidence';fid:=null;pr:=null;pid:=null;
  if e->>'sourceUrl' is distinct from p_capture->>'url' or e->>'fingerprint' !~ '^[a-f0-9]{64}$'
   or e->>'currency'<>'BRL' then raise exception 'COMMERCIAL_EVIDENCE_INVALID';end if;
  seen_count:=seen_count+1;
  if exists(select from public.qa_commercial_evidence ce where ce.brand=j.brand and ce.fingerprint=e->>'fingerprint'
   and ce.reconciliation=recon) then
   update public.qa_commercial_evidence ce set run_id=p_run,snapshot_id=sid,observed_at=now()
    where ce.brand=j.brand and ce.fingerprint=e->>'fingerprint';
   continue;
  end if;
  insert into public.qa_commercial_evidence(brand,fingerprint,run_id,snapshot_id,artifact_sha256,evidence,reconciliation,finding_id)
  values(j.brand,e->>'fingerprint',p_run,sid,p_capture->>'sha256',e,recon,fid) on conflict(brand,fingerprint) do update
   set reconciliation=excluded.reconciliation,evidence=excluded.evidence,run_id=excluded.run_id,
    snapshot_id=excluded.snapshot_id,finding_id=case when qa_commercial_evidence.reconciliation is distinct from excluded.reconciliation
      then excluded.finding_id else coalesce(excluded.finding_id,qa_commercial_evidence.finding_id) end,observed_at=now();
 end loop;
 return jsonb_build_object('snapshotId',sid,'findings',found_count,'evidence',seen_count);
end $$;

create function public.qa_commercial_stage_evidence(j public.agent_jobs,rid uuid,sid uuid,artifact_sha text,e jsonb,recon jsonb)
returns uuid language plpgsql set search_path='' as $$
declare fid uuid;existing uuid;key text;subject jsonb;proposal jsonb;pid bigint;pr public.products;
kind text;model_label text;result jsonb;
begin
  if e->>'kind' in ('MSRP','PROMOTIONAL') and (e->>'amount')::numeric between 20000 and 5000000
   and (e->>'validTo' is null or (e->>'validTo')::date >= (now() at time zone 'America/Sao_Paulo')::date) then
   if jsonb_array_length(recon->'candidateProductIds')=1 and recon->>'status'='PRICE_CANDIDATE' then
    select prd.* into pr from public.products prd where prd.id::text=recon#>>'{candidateProductIds,0}' and prd.is_active
     and prd.mmv_id is not null and public.qa_s28f_key(prd.brand)=public.qa_s28f_key(j.brand)
     and (e->>'modelYear' is null or prd.model_year::text=e->>'modelYear');
    pid:=pr.id;
   end if;
   if pid is not null and exists(select from public.vw_current_product_public_prices v
    where v.product_id=pid and v.amount=(e->>'amount')::numeric) then kind:='UNCHANGED_CONFIRMED_PRICE';
   else
    select mdl.model into model_label from public.products mdl
     where public.qa_s28f_key(mdl.brand)=public.qa_s28f_key(j.brand)
     and position(upper(mdl.model) in upper(e->>'identityText'))>0 order by length(mdl.model) desc limit 1;
    kind:=case when pid is null then case when recon->>'status'='PRICE_CANDIDATE'
     and jsonb_array_length(recon->'mmvIds')=1 then 'NEW_PRICE' else 'AMBIGUOUS_MMV' end else
     case when exists(select from public.product_public_prices where product_id=pid and status='published')
      then 'PRICE_CHANGE' else 'NEW_PRICE' end end;
    subject:=case when pid is null then jsonb_build_object('brand',j.brand,'model',model_label,
     'officialVersionLabel',e->>'versionHint','modelYear',e->'modelYear','mmvId',case when kind='NEW_PRICE' then recon#>'{mmvIds,0}' end,
     'candidateProductIds',recon->'candidateProductIds') else
     jsonb_build_object('productId',pid::text,'mmvIdentity',pr.mmv_id,'mmvId',pr.mmv_id,
      'brand',pr.brand,'model',pr.model,'officialVersionLabel',pr.version,'modelYear',e->'modelYear') end;
    proposal:=case when kind='AMBIGUOUS_MMV' then null else jsonb_build_object('amount',e->>'amount','currencyCode','BRL',
     'priceType','msrp','startsOn',e->'validFrom','endsOn',e->'validTo','commercialConditions',e->>'conditions',
     'manufacturerAdvertised',true,'workflowStatus','needs_review','publicationBlocked',true,
     'applicabilityReason',recon->>'reason') end;
    if pid is not null and e->>'modelYear' is not null then
     result:=public.qa_s28h_record_price(pr,jsonb_build_object('id',sid,'source_url',e->>'sourceUrl',
       'observed_at',e->>'capturedAt','v',jsonb_build_object('excerpt',e->>'excerpt','locator',e->>'locator')),rid,proposal);
     return (result->>'finding')::uuid;
    end if;
    key:=encode(sha256(convert_to(jsonb_build_array('COMMERCIAL_SOURCE_V1',j.brand,subject,
     e->>'amount',e->>'kind',e->'validFrom',e->'validTo',e->>'conditions')::text,'UTF8')),'hex');
    select f.id into existing from public.agent_findings f where f.fingerprint=key order by created_at limit 1;
    if existing is null and model_label is not null then
     fid:=gen_random_uuid();
     insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,requires_review,subject,proposal,payload,confidence)
     values(fid,rid,kind,key,coalesce(pid::text,concat_ws(':',j.brand,model_label,e->>'versionHint')),
      left(concat_ws(' ',j.brand,model_label,coalesce(pr.version,e->>'versionHint'),'preço oficial candidato'),220),true,
      subject,proposal,jsonb_build_object('sourceSnapshotId',sid,'commercialEvidence',e,'reconciliation',recon,
       'automaticPublication',false,'reasonCode',recon->>'reason'),(e->>'confidence')::numeric);
    else fid:=existing;end if;
    if fid is not null then
     insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
     values(gen_random_uuid(),fid,case when e->>'method'='PDF' then 'TECHNICAL_SHEET' else 'MODEL_PAGE' end,e->>'sourceUrl',left(e->>'excerpt',4000),e->>'fingerprint',
      jsonb_build_object('sourceSnapshotId',sid,'artifactSha256',artifact_sha,'locator',e->>'locator',
       'conditions',e->>'conditions','method',e->>'method','modelYear',e->'modelYear'),(e->>'capturedAt')::timestamptz)
     on conflict(finding_id,evidence_fingerprint) do nothing;
    end if;
   end if;
  end if;

 return fid;
end $$;

create function public.qa_commercial_source_finish(p_job uuid,p_claimed timestamptz,p_run uuid,p_receipt jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;ce public.qa_commercial_evidence;fid uuid;receipt_summary jsonb;new_findings int;product_key bigint;begin
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed for update;
 if j.input->>'commercialRunId' is distinct from p_run::text then raise exception 'COMMERCIAL_RUN_SCOPE';end if;
 select r.summary into receipt_summary from public.agent_runs r where r.id=p_run and r.status='COMPLETED';
 if found then return receipt_summary;end if;
 if j.status<>'RUNNING' then raise exception 'COMMERCIAL_JOB_NOT_RUNNING';end if;
 if p_receipt->>'outcome'<>'EXTRACTION_FAILED' then
  -- Gather all sources first. A stronger explicit MY/validity source wins over
  -- an undated landing page for the same commercial price; no MMV per MY.
  for ce in
   select (q.row_data).* from (
    select source_row row_data,row_number() over(partition by jsonb_build_array(
     source_row.reconciliation->'candidateProductIds',source_row.reconciliation->'mmvIds',
     source_row.evidence->>'versionHint',source_row.evidence->>'amount',source_row.evidence->>'kind')
     order by (source_row.evidence->>'modelYear') is not null desc,
      (source_row.evidence->>'validFrom') is not null desc,(source_row.evidence->>'validTo') is not null desc,
      (source_row.evidence->>'confidence')::numeric desc,source_row.observed_at desc) rn
    from public.qa_commercial_evidence source_row where source_row.run_id=p_run
     and source_row.evidence->>'kind' in ('MSRP','PROMOTIONAL')) q where rn=1 limit 60
  loop
   if ce.finding_id is not null then continue;end if;
   fid:=public.qa_commercial_stage_evidence(j,p_run,ce.snapshot_id,ce.artifact_sha256,ce.evidence,ce.reconciliation);
   if fid is not null then
    update public.qa_commercial_evidence related set finding_id=fid where related.run_id=p_run
     and related.reconciliation->'candidateProductIds'=ce.reconciliation->'candidateProductIds'
     and related.reconciliation->'mmvIds'=ce.reconciliation->'mmvIds'
     and related.evidence->>'versionHint' is not distinct from ce.evidence->>'versionHint'
     and related.evidence->>'amount'=ce.evidence->>'amount' and related.evidence->>'kind'=ce.evidence->>'kind';
    if jsonb_array_length(ce.reconciliation->'candidateProductIds')=1 and public.qa_review_active('FINDING',fid) then
     product_key:=(ce.reconciliation#>>'{candidateProductIds,0}')::bigint;
     insert into public.qa_price_chain_state(product_id,evidence_key,state,reason,job_id,details,checked_at,retry_at)
     values(product_key,ce.fingerprint,'AWAITING_REVIEW','OFFICIAL_COMMERCIAL_PRICE_CANDIDATE',j.id,
       jsonb_build_object('runId',p_run,'findingId',fid,'amount',ce.evidence->>'amount','source',ce.evidence->>'sourceUrl',
        'publicationBlocked',true,'costUsd',0),clock_timestamp(),now()+interval '1 hour')
     on conflict(product_id) do update set evidence_key=excluded.evidence_key,state=excluded.state,reason=excluded.reason,
      job_id=excluded.job_id,details=excluded.details,checked_at=excluded.checked_at,retry_at=excluded.retry_at;
     update public.qa_s28e_windows set enrichment=jsonb_set(enrichment,
       array['products',product_key::text,'PRICE_INTELLIGENCE'],jsonb_build_object('state','AWAITING_REVIEW',
        'finding',fid,'published',false,'costUsd',0,'source',ce.evidence->>'sourceUrl'))
      where brand=j.brand and enrichment#>array['products',product_key::text] is not null;
    end if;
   end if;
  end loop;
 end if;
 select count(*) into new_findings from public.agent_findings where run_id=p_run;
 receipt_summary:=p_receipt||jsonb_build_object('findings',new_findings,'consolidated',true,'financial',
  jsonb_build_object('decision','ZERO_PROVIDER_NO_RESERVATION_REQUIRED','policyRevision',j.input->'revision','actualUsd',0));
 update public.agent_runs set status=case when p_receipt->>'outcome'='EXTRACTION_FAILED' then 'FAILED' else 'COMPLETED' end,
  completed_at=clock_timestamp(),summary=receipt_summary where id=p_run and input->>'jobId'=j.id::text;
 if not found then raise exception 'COMMERCIAL_RUN_MISSING';end if;
 update public.agent_jobs set input=input||jsonb_build_object('sourceMonitorReceipt',receipt_summary),updated_at=now() where id=j.id;
 return receipt_summary;
end $$;

-- Snapshot exact previous behavior. No old permit is broadened.
do $$ declare n text;ddl text;begin
 foreach n in array array['qa_s28_job_start_allowed','qa_s28_paid_plan','qa_s28h_panel','qa_s28k_sources','qa_price_chain_candidate'] loop
  select pg_get_functiondef(oid) into strict ddl from pg_proc where pronamespace='public'::regnamespace and proname=n;
  execute replace(ddl,'FUNCTION public.'||n||'(','FUNCTION public.qa_commercial_previous_'||n||'(');
 end loop;
end $$;
-- Commercial collection is a Price observation, not a replacement for Spec/MY
-- observations. Keep their latest-source selectors in their own namespace.
do $$ declare ddl text;original text;begin
 select pg_get_functiondef('public.qa_s28h_panel(public.products)'::regprocedure) into original;
 ddl:=replace(original,'where ss.market=''BR'' and ss.source_url=u.url',
  'where ss.semantic_document#>>''{commercial,revision}'' is null and ss.market=''BR'' and ss.source_url=u.url');
 if ddl=original then raise exception 'PANEL_SELECTOR_REQUIRES_REVIEW';end if;execute ddl;
 select pg_get_functiondef('public.qa_s28k_sources(text,text)'::regprocedure) into original;
 ddl:=replace(original,'and x.source_url=u.url and x.source_url like',
  'and x.semantic_document#>>''{commercial,revision}'' is null and x.source_url=u.url and x.source_url like');
 if ddl=original then raise exception 'SOURCE_SELECTOR_REQUIRES_REVIEW';end if;execute ddl;
 select pg_get_functiondef('public.qa_price_chain_candidate(text)'::regprocedure) into original;
 ddl:=replace(original,'select s.* from public.qa_s28j_sources(public.qa_s28f_key(pr.brand)) s',
  'select s.* from (select distinct on(all_sources.source_url) all_sources.* from (
   select * from public.qa_s28j_sources(public.qa_s28f_key(pr.brand))
   union all select css.* from public.agent_source_snapshots css where css.market=''BR''
    and css.brand=public.qa_s28f_key(pr.brand) and css.semantic_document#>>''{commercial,revision}''=''COMMERCIAL_SOURCE_V1''
    and public.qa_commercial_url_allowed(pr.brand,css.source_url)
   ) all_sources order by all_sources.source_url,all_sources.observed_at desc) s');
 if ddl=original then raise exception 'PRICE_SELECTOR_REQUIRES_REVIEW';end if;
 ddl:=replace(ddl,'s.semantic_document->>''text''',
  'coalesce(s.semantic_document#>>''{commercial,fullText}'',s.semantic_document->>''text'')');
 execute ddl;
end $$;
create or replace function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select case when j.input->>'provider'='commercial-source' then public.qa_commercial_source_allowed(p,j)
 else public.qa_commercial_previous_qa_s28_job_start_allowed(p,j) end
$$;
create or replace function public.qa_s28_paid_plan(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare b text;j public.agent_jobs;fingerprint text;begin
 update public.agent_jobs set status='CANCELLED',completed_at=now(),updated_at=now(),error='{"code":"STALE_COMMERCIAL_POLICY"}'
  where status='QUEUED' and input->>'provider'='commercial-source' and input->>'revision' is distinct from p.version::text;
 if p.paused or p.mode<>'SUPERVISED' or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  if public.qa_s28_brand_policy_reason(p,b,'PRICE_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  fingerprint:=md5(jsonb_build_array('COMMERCIAL_SOURCE_V1',b,
   (select c.fingerprint from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=b),
   (select jsonb_agg(jsonb_build_array(id,mmv_id,model_year,version) order by id) from public.products
    where is_active and public.qa_s28f_key(brand)=b),
   (select max(confirmed_at) from public.agent_source_change_events ev where ev.market='BR'
    and public.qa_s28f_key(ev.brand)=b and ev.confirmation_status='CONFIRMED'))::text);
  if exists(select from public.agent_jobs prior where prior.input->>'provider'='commercial-source' and prior.brand=b
   and (prior.status in ('RUNNING','QUEUED') or
    (prior.status<>'FAILED' and prior.input#>>'{sourceMonitorReceipt,outcome}' is distinct from 'EXTRACTION_FAILED'
      and prior.input->>'evidenceVersion'=fingerprint and prior.created_at>now()-interval '6 hours')
    or ((prior.status='FAILED' or prior.input#>>'{sourceMonitorReceipt,outcome}'='EXTRACTION_FAILED')
      and prior.created_at>now()-interval '1 hour'))) then continue;end if;
  j.id:=gen_random_uuid();j.job_type:='SOURCE_MONITOR';j.market:='BR';j.brand:=b;j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','commercial-source','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
    'evidenceVersion',fingerprint,'origin','PRICE_ADAPTIVE_SOURCE_RECOVERY');
  if not public.qa_commercial_source_allowed(p,j) then continue;end if;
  insert into public.agent_jobs(id,job_type,market,brand,created_by,input)
  values(j.id,j.job_type,j.market,j.brand,j.created_by,j.input);return;
 end loop;
 perform public.qa_commercial_previous_qa_s28_paid_plan(p);
end $$;

do $$ declare f record;begin
 for f in select oid::regprocedure ident from pg_proc where pronamespace='public'::regnamespace
  and (proname like 'qa_commercial_%') loop
  execute format('revoke all on function %s from public,anon,authenticated',f.ident);
  execute format('grant execute on function %s to service_role',f.ident);
 end loop;
end $$;
