-- QA only: price-specific MY evidence; never infer applicability from an active product.
do $$ begin
 if not exists(select from public.qa_execution_policy_revisions where version=696 and mode='SUPERVISED' and day_usd=.1 and month_usd=10 and global_slots=1) then raise exception 'QA_696_REQUIRED';end if;
end $$;
create table public.qa_price_my_state (
 finding_id uuid primary key references public.agent_findings(id),revision integer not null default 1,
 input_hash text not null,assessment jsonb not null,operator_id uuid,confirmed_at timestamptz,
 updated_at timestamptz not null default now()
);
create table public.qa_price_my_events (
 id uuid primary key default gen_random_uuid(),finding_id uuid not null references public.agent_findings(id),
 revision integer not null,kind text not null,actor_id uuid,before_subject jsonb,after_subject jsonb,
 assessment jsonb not null,created_at timestamptz not null default now()
);
alter table public.qa_price_my_state enable row level security;
alter table public.qa_price_my_events enable row level security;
revoke all on public.qa_price_my_state,public.qa_price_my_events from public,anon,authenticated;
grant select,insert,update on public.qa_price_my_state to service_role;
grant select,insert on public.qa_price_my_events to service_role;

create function public.qa_price_my_artifact_valid(sid uuid)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.agent_source_snapshots s
 join public.qa_commercial_artifacts a on a.sha256=s.content_sha256
 join public.agent_runs r on r.id::text=s.semantic_document#>>'{commercial,runId}'
 join public.agent_jobs j on j.id::text=r.input->>'jobId'
 where s.id=sid and s.http_status=200 and s.market='BR' and s.observed_at<=now()
  and r.status='COMPLETED' and r.agent_type='PRICE_INTELLIGENCE' and r.provider='commercial-source'
  and j.status='COMPLETED' and j.input->>'commercialRunId'=r.id::text and j.input->>'provider'='commercial-source'
  and s.semantic_document#>>'{commercial,jobId}'=j.id::text
  and s.semantic_document#>>'{commercial,artifactSha256}'=a.sha256
  and public.qa_s28f_key(r.brand)=public.qa_s28f_key(s.brand) and public.qa_s28f_key(j.brand)=public.qa_s28f_key(s.brand)
  and s.observed_at between r.started_at and r.completed_at
  and r.summary->>'consolidated'='true' and r.summary->>'providerCalls'='0'
  and r.summary#>>'{financial,decision}'='ZERO_PROVIDER_NO_RESERVATION_REQUIRED' and r.summary#>>'{financial,actualUsd}'='0'
  and a.compressed_sha256=encode(sha256(decode(a.gzip_base64,'base64')),'hex')
  and public.qa_commercial_url_allowed(s.brand,s.source_url)
  and exists(select from jsonb_array_elements(s.semantic_document#>'{commercial,receipts}') receipt
   where receipt->>'url'=s.source_url and receipt->>'sha256'=a.sha256 and receipt->>'status' in ('OK','EMPTY')
    and receipt->>'httpStatus'='200' and r.summary->'receipts' @> jsonb_build_array(receipt)))
$$;

-- A provisional candidate is never applicability evidence. It only scopes the investigation.
create function public.qa_price_my_target(fid uuid)
returns public.products language sql stable set search_path='' as $$
 select p from public.agent_findings f join public.products p on
  (p.id::text=f.subject->>'productId' or (f.subject->>'productId' is null
   and p.mmv_id::text=f.subject->>'mmvId' and f.subject->'candidateProductIds' ? p.id::text))
 where f.id=fid and p.is_active order by p.model_year desc,p.id limit 1
$$;
create function public.qa_price_my_hash(fid uuid)
returns text language sql stable set search_path='' as $$
 select encode(sha256(convert_to(jsonb_build_array(f.fingerprint,f.subject->'productId',f.subject->'mmvId',f.proposal->'amount',f.proposal->'currencyCode',
  jsonb_build_array(p.id,p.mmv_id,p.brand,p.model,p.version,p.model_year,p.is_active),
  jsonb_build_array(m.id,m.status,m.market,m.brand,m.model,m.official_version_label),
  (select jsonb_agg(to_jsonb(y) order by y.model_year) from public.catalog_mmv_model_years y where y.mmv_id=p.mmv_id),
  (select jsonb_agg(jsonb_build_array(t.id,t.mmv_id,t.model_year,t.is_active,t.version) order by t.id) from public.products t where t.mmv_id=p.mmv_id),
  (select jsonb_agg(jsonb_build_array(c.product_id,c.observed_label,c.confidence) order by c.product_id,c.observed_label) from public.price_identity_reconciliation_cache c join public.products pr on pr.id=c.product_id where public.qa_s28f_key(pr.brand)=public.qa_s28f_key(p.brand)),
  (select jsonb_agg(jsonb_build_array(s.id,s.source_url,s.content_sha256,s.http_status,s.semantic_document,
    (select jsonb_build_array(rr.status,rr.completed_at,rr.summary->'financial') from public.agent_runs rr where rr.id::text=s.semantic_document#>>'{commercial,runId}'),
    a.compressed_sha256,encode(sha256(decode(a.gzip_base64,'base64')),'hex')) order by s.source_url) from (
    select distinct on(source_url) * from public.agent_source_snapshots where market='BR' and public.qa_s28f_key(brand)=public.qa_s28f_key(p.brand)
      and semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1' order by source_url,observed_at desc,id desc) s
    join public.qa_commercial_artifacts a on a.sha256=s.content_sha256),
  (select jsonb_agg(jsonb_build_array(e.id,e.snapshot_id,e.artifact_sha256,e.evidence,e.reconciliation) order by e.id) from public.qa_commercial_evidence e where e.finding_id=f.id)
 )::text,'UTF8')),'hex') from public.agent_findings f cross join lateral public.qa_price_my_target(f.id) p
 join public.catalog_mmvs m on m.id=p.mmv_id where f.id=fid
$$;

create function public.qa_price_my_work(p_run uuid default null,p_limit integer default 8)
returns setof jsonb language plpgsql security definer set search_path='' as $$
declare f public.agent_findings;p public.products;e public.qa_commercial_evidence;targets jsonb;docs jsonb;count_docs int;h text;begin
 for f in select af.* from public.agent_findings af join public.agent_runs r on r.id=af.run_id
  where r.provider='commercial-source' and r.status='COMPLETED' and af.finding_type in ('NEW_PRICE','PRICE_CHANGE')
   and (p_run is null or r.id=p_run or exists(select from public.qa_commercial_evidence ce where ce.run_id=p_run and ce.finding_id=af.id))
   and (af.subject->>'productId' is not null or af.subject->'candidateProductIds' is not null) and public.qa_review_active('FINDING',af.id)
   and not exists(select from public.agent_reviews rv where rv.finding_id=af.id and rv.decision in ('ACCEPT','REJECT'))
   and (af.subject->>'modelYear' is null or exists(select from public.qa_price_my_state state where state.finding_id=af.id))
  order by (select updated_at from public.qa_price_my_state state where state.finding_id=af.id) nulls first,af.created_at,af.id limit least(greatest(p_limit,1),8)
 loop
  h:=public.qa_price_my_hash(f.id);
  if h is null then continue;end if;
  if exists(select from public.qa_price_my_state state where state.finding_id=f.id and state.input_hash=h) then
   update public.qa_price_my_state set updated_at=now() where finding_id=f.id;continue;end if;
  select * into p from public.qa_price_my_target(f.id);
  select * into e from public.qa_commercial_evidence ce where ce.finding_id=f.id order by ce.observed_at desc limit 1;
  if p.id is null or e.id is null then continue;end if;
  select jsonb_agg(jsonb_build_object('productId',t.id::text,'mmvId',t.mmv_id,'brand',t.brand,'model',t.model,'version',t.version,'modelYear',t.model_year,
    'aliases',coalesce((select jsonb_agg(observed_label) from public.price_identity_reconciliation_cache where product_id=t.id and confidence>=.8),'[]'))) into targets
   from public.products t join public.catalog_mmvs m on m.id=t.mmv_id and m.status='ACTIVE' and m.market='BR'
   where t.is_active and public.qa_s28f_key(t.brand)=public.qa_s28f_key(p.brand);
  -- Latest original captures across all official commercial URLs, not just the model page.
  select count(*) into count_docs from (select distinct source_url from public.agent_source_snapshots s where s.market='BR'
    and public.qa_s28f_key(s.brand)=public.qa_s28f_key(p.brand) and s.observed_at>now()-interval '7 days'
    and s.semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1') x;
  select jsonb_agg(jsonb_build_object('snapshotId',s.id,'sourceUrl',s.source_url,'capturedAt',s.observed_at,
    'artifactHash',a.sha256,'compressedHash',a.compressed_sha256,'byteLength',a.byte_length,'gzipBase64',a.gzip_base64,'contentType',a.content_type,
    'textHash',encode(sha256(convert_to(s.semantic_document#>>'{commercial,fullText}','UTF8')),'hex'))) into docs
   from (select distinct on(source_url) * from public.agent_source_snapshots s where s.market='BR'
    and public.qa_s28f_key(s.brand)=public.qa_s28f_key(p.brand) and s.observed_at>now()-interval '7 days'
    and s.semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1'
    order by source_url,observed_at desc,id desc limit 32) s
   join public.qa_commercial_artifacts a on a.sha256=s.content_sha256
   where public.qa_price_my_artifact_valid(s.id);
  return next jsonb_build_object('findingId',f.id,'inputHash',h,'amount',f.proposal->>'amount',
   'target',(select t from jsonb_array_elements(targets) t where t->>'productId'=p.id::text),
   'targets',targets,'targetSelectable',f.subject->>'productId' is null,'primaryUrl',e.evidence->>'sourceUrl','primaryArtifactHash',e.artifact_sha256,
   'documents',coalesce(docs,'[]'),'coverageComplete',count_docs<=32 and count_docs=jsonb_array_length(coalesce(docs,'[]')));
 end loop;
end $$;

create function public.qa_price_my_proof_valid(proof jsonb,p public.products,require_year boolean)
returns boolean language sql stable set search_path='' as $$
 select coalesce(proof->>'revision' in ('COMMERCIAL_PRICE_PROOF_V1','COMMERCIAL_PRICE_BASE_V1')
  and proof->>'productId'=p.id::text and proof->>'mmvId'=p.mmv_id::text
  and (not require_year or proof->>'modelYear'=p.model_year::text)
  and proof->>'currencyCode'='BRL' and proof->>'priceType'='msrp'
  and length(proof->>'commercialTerms') between 1 and 12000
  and proof->>'segmentSha256'=encode(sha256(convert_to(proof->>'commercialTerms','UTF8')),'hex')
  and exists(select from public.agent_source_snapshots s where s.id::text=proof->>'snapshotId'
   and public.qa_price_my_artifact_valid(s.id) and public.qa_s28f_key(s.brand)=public.qa_s28f_key(p.brand)
   and s.source_url=proof->>'sourceUrl' and s.content_sha256=proof->>'artifactHash'
   and position(proof->>'commercialTerms' in btrim(regexp_replace(s.semantic_document#>>'{commercial,fullText}','[[:space:]]+',' ','g')))>0
   and proof->>'textSha256'=encode(sha256(convert_to(btrim(regexp_replace(s.semantic_document#>>'{commercial,fullText}','[[:space:]]+',' ','g')),'UTF8')),'hex')),false)
$$;

create function public.qa_price_my_record(p_finding uuid,p_input_hash text,p_assessment jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare f public.agent_findings;p public.products;q jsonb;before_subject jsonb;rev int;begin
 select * into strict f from public.agent_findings where id=p_finding for update;
 if p_input_hash is null or p_input_hash is distinct from public.qa_price_my_hash(f.id) or p_assessment->>'revision' is distinct from 'PRICE_MY_ASSESSMENT_V1'
  or coalesce(p_assessment->>'status','') not in ('VERIFIED','NEEDS_CONFIRMATION','YEAR_CONFLICT','CONTRADICTORY_SOURCE','INVALID_COMMERCIAL_EVIDENCE','INCOMPLETE_COVERAGE')
  or length(p_assessment::text)>300000 then raise exception 'PRICE_MY_STALE';end if;
 perform public.qa_review_assert_active('FINDING',f.id);
 if exists(select from public.agent_reviews where finding_id=f.id and decision in ('ACCEPT','REJECT')) then raise exception 'PRICE_MY_TERMINAL';end if;
 before_subject:=f.subject;q:=p_assessment->'proof';
 select * into p from public.qa_price_my_target(f.id);
 if f.subject->>'productId' is null and p_assessment->>'status'='VERIFIED' then
  select pr.* into strict p from public.products pr where pr.id::text=q->>'productId' and pr.is_active
    and pr.mmv_id::text=f.subject->>'mmvId' and f.subject->'candidateProductIds' ? pr.id::text for share;
 end if;
 if p.id is null then raise exception 'PRICE_MY_CANONICAL_TARGET_REQUIRED';end if;
 if p_assessment->>'status' in ('VERIFIED','NEEDS_CONFIRMATION') and (
   p_assessment->>'coverageComplete' is distinct from 'true'
   or not public.qa_price_my_proof_valid(p_assessment->'base',p,false)
   or p_assessment#>>'{base,amount}' is distinct from f.proposal->>'amount') then raise exception 'PRICE_MY_BASE_INVALID';end if;
 if p_assessment->>'status'='VERIFIED' then
  if not public.qa_price_my_proof_valid(q,p,true) or q->>'amount' is distinct from f.proposal->>'amount' then raise exception 'PRICE_MY_PROOF_INVALID';end if;
  update public.agent_findings set subject=subject||jsonb_build_object('modelYear',p.model_year,'productId',p.id::text,'mmvIdentity',p.mmv_id),
   proposal=proposal||jsonb_build_object('startsOn',q->'startsOn','endsOn',q->'endsOn','commercialConditions',q->>'commercialTerms','applicabilityReason','OFFICIAL_TRIM_MY_PRICE_PROOF'),
   payload=payload||jsonb_build_object('observedAmount',q->>'amount','priceMyApplicability','OFFICIAL_EVIDENCE') where id=f.id;
 end if;
 insert into public.qa_price_my_state(finding_id,input_hash,assessment) values(f.id,public.qa_price_my_hash(f.id),p_assessment)
 on conflict(finding_id) do update set revision=qa_price_my_state.revision+1,input_hash=excluded.input_hash,assessment=excluded.assessment,
  operator_id=null,confirmed_at=null,updated_at=now() returning revision into rev;
 insert into public.qa_price_my_events(finding_id,revision,kind,before_subject,after_subject,assessment)
 select f.id,rev,'WORKER_ASSESSMENT',before_subject,subject,p_assessment from public.agent_findings where id=f.id;
end $$;
-- Price-specific applicability is separately visible when the original page has no MY.
create function public.qa_price_my_contract(fid uuid)
returns jsonb language plpgsql stable set search_path='' as $my$
declare f public.agent_findings;p public.products;state public.qa_price_my_state;a jsonb;q jsonb;app jsonb;good boolean:=false;seen timestamptz;begin
 select * into f from public.agent_findings where id=fid;
 select * into p from public.qa_price_my_target(f.id);
 select * into state from public.qa_price_my_state where finding_id=f.id;
 if state.finding_id is null or p.id is null then return null;end if;
 a:=state.assessment;q:=a->'proof';
 if state.input_hash is distinct from public.qa_price_my_hash(f.id) then
  return jsonb_build_object('verified',false,'validNow',false,'reason','PRICE_MY_EVIDENCE_CHANGED','period',jsonb_build_object('applicability',
   jsonb_build_object('status','STALE','canConfirm',false,'revision',state.revision,'inputHash',state.input_hash,'choices','[]'::jsonb)));end if;
 if p.mmv_id::text is distinct from coalesce(f.subject->>'mmvId',f.subject->>'mmvIdentity')
  or f.proposal->>'currencyCode'<>'BRL' or f.proposal->>'priceType'<>'msrp'
  or not exists(select from public.catalog_mmvs m where m.id=p.mmv_id and m.status='ACTIVE' and m.market='BR'
   and public.qa_s28f_key(m.brand)=public.qa_s28f_key(p.brand) and public.qa_s28f_key(m.model)=public.qa_s28f_key(p.model))
 then return null;end if;
 app:=jsonb_build_object('status',a->>'status','reason',a->>'reason','revision',state.revision,'inputHash',state.input_hash,
  'canConfirm',a->>'status'='NEEDS_CONFIRMATION' and public.qa_price_my_proof_valid(a->'base',p,false),
  'choices',(select coalesce(jsonb_agg(jsonb_build_object('productId',pr.id::text,'modelYear',pr.model_year) order by pr.model_year,pr.id),'[]') from public.products pr where pr.mmv_id=p.mmv_id and pr.is_active
   and (a->>'reason'<>'MULTIPLE_OFFICIAL_MODEL_YEARS_REQUIRE_SELECTION' or exists(select from jsonb_array_elements(a->'claims') claim where claim->>'productId'=pr.id::text))),
  'sourceUrl',a#>>'{base,sourceUrl}','evidenceText',a#>>'{base,commercialTerms}');
 if a->>'status' in ('VERIFIED','OPERATOR_CONFIRMED') then
  good:=public.qa_price_my_proof_valid(q,p,true) and q->>'amount'=f.proposal->>'amount'
   and q->>'startsOn' is not distinct from f.proposal->>'startsOn' and q->>'endsOn' is not distinct from f.proposal->>'endsOn'
   and f.subject->>'modelYear'=p.model_year::text
   and (a->>'status'='VERIFIED' or state.operator_id is not null and state.confirmed_at is not null);
 end if;
 if not coalesce(good,false) then
  return jsonb_build_object('verified',false,'validNow',false,'reason',a->>'reason','sourceUrl',a#>>'{base,sourceUrl}',
   'observedAmount',a#>'{base,amount}','period',jsonb_build_object('applicability',app));end if;
 select observed_at into seen from public.agent_source_snapshots where id::text=q->>'snapshotId';
 return jsonb_build_object('revision','PRICE_REVIEW_CONTRACT_V1','provider','commercial-source','findingId',f.id,
  'verified',true,'validNow',(now() at time zone 'America/Sao_Paulo')::date between coalesce((q->>'startsOn')::date,(seen at time zone 'America/Sao_Paulo')::date) and coalesce((q->>'endsOn')::date,'infinity'::date),
  'reason','VERIFIED_MY_APPLICABILITY','sourceUrl',q->>'sourceUrl','evidenceAt',seen,'observedAmount',q->'amount',
  'period',q||jsonb_build_object('snapshot',q->>'snapshotId','myApplicabilityVerified',true,'applicability',app,
   'effectiveStartsOn',coalesce(q->>'startsOn',(seen at time zone 'America/Sao_Paulo')::date::text),'myApplicabilityMethod',a->>'status','myConfirmedBy',state.operator_id));
end $my$;

create function public.qa_confirm_price_my(p_finding uuid,p_fingerprint text,p_revision int,p_input_hash text,p_product bigint,p_source text,p_excerpt text)
returns jsonb language plpgsql security definer set search_path='' as $confirm$
declare f public.agent_findings;p public.products;state public.qa_price_my_state;a jsonb;q jsonb;actor uuid:=auth.uid();before_subject jsonb;begin
 if actor is null then raise exception 'S28_PRICE_AUTH_REQUIRED';end if;
 perform public.assert_active_pricing_admin(actor);perform public.qa_review_assert_active('FINDING',p_finding);
 select * into strict f from public.agent_findings where id=p_finding for update;
 select * into strict state from public.qa_price_my_state where finding_id=f.id for update;
 if p_revision is null or p_input_hash is null or p_product is null or f.fingerprint is distinct from p_fingerprint or state.revision<>p_revision or state.input_hash is distinct from p_input_hash
  or state.input_hash is distinct from public.qa_price_my_hash(f.id) then raise exception 'S28_PRICE_REVIEW_STALE';end if;
 if exists(select from public.agent_reviews where finding_id=f.id and decision in ('ACCEPT','REJECT')) then raise exception 'S28_PRICE_REVIEW_STALE';end if;
 a:=state.assessment;
 if a->>'status'<>'NEEDS_CONFIRMATION' or a->>'coverageComplete'<>'true' then raise exception 'S28_PRICE_APPLICABILITY_BLOCKED';end if;
 select * into strict p from public.products where id=p_product and is_active and mmv_id::text=coalesce(f.subject->>'mmvId',f.subject->>'mmvIdentity') for share;
 q:=a->'base';
 if p_excerpt is null or p_source is distinct from q->>'sourceUrl' or length(btrim(p_excerpt)) not between 20 and 4000
  or position(btrim(p_excerpt) in q->>'commercialTerms')=0 then raise exception 'S28_PRICE_APPLICABILITY_EVIDENCE_REQUIRED';end if;
 if a->>'reason'='MULTIPLE_OFFICIAL_MODEL_YEARS_REQUIRE_SELECTION' then
  select claim into q from jsonb_array_elements(a->'claims') claim where claim->>'productId'=p.id::text and claim->>'modelYear'=p.model_year::text limit 1;
  if q is null then raise exception 'S28_PRICE_APPLICABILITY_BLOCKED';end if;
 end if;
 q:=q||jsonb_build_object('productId',p.id::text,'modelYear',p.model_year,'myBasis','OPERATOR_ATTESTATION');
 if not public.qa_price_my_proof_valid(q,p,true) then raise exception 'S28_PRICE_SOURCE_MISSING';end if;
 before_subject:=f.subject;
 update public.agent_findings set subject=subject||jsonb_build_object('productId',p.id::text,'modelYear',p.model_year),
  proposal=proposal||jsonb_build_object('startsOn',q->'startsOn','endsOn',q->'endsOn','commercialConditions',q->>'commercialTerms','applicabilityReason','OPERATOR_CONFIRMED'),
  payload=payload||jsonb_build_object('observedAmount',q->>'amount','priceMyApplicability','OPERATOR_CONFIRMED') where id=f.id;
 a:=a||jsonb_build_object('status','OPERATOR_CONFIRMED','reason','SIGNED_MY_APPLICABILITY_WITH_OFFICIAL_EVIDENCE','proof',q,'operatorExcerpt',btrim(p_excerpt));
 update public.qa_price_my_state set revision=revision+1,input_hash=public.qa_price_my_hash(f.id),assessment=a,operator_id=actor,confirmed_at=now(),updated_at=now()
  where finding_id=f.id returning * into state;
 insert into public.qa_price_my_events(finding_id,revision,kind,actor_id,before_subject,after_subject,assessment)
 select f.id,state.revision,'OPERATOR_CONFIRMED',actor,before_subject,subject,a from public.agent_findings where id=f.id;
 return jsonb_build_object('status','APPLICABILITY_CONFIRMED','findingId',f.id,'published',false);
end $confirm$;

-- Preserve the existing contract and publication safeguards; only the missing applicability branch is new.
do $guard$ begin if md5(pg_get_functiondef('public.qa_commercial_price_review_contract(uuid)'::regprocedure))<>'6f0613d6b2eeeb02e5466fd382ecc63a' then raise exception 'PRICE_MY_PARALLEL_CHANGE:qa_commercial_price_review_contract';end if;end $guard$;
CREATE OR REPLACE FUNCTION public.qa_price_my_previous_qa_commercial_price_review_contract(p_finding uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare f public.agent_findings;p public.products;ce record;q jsonb;today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 select * into f from public.agent_findings where id=p_finding and finding_type in ('NEW_PRICE','PRICE_CHANGE');
 select * into p from public.products where id::text=f.subject->>'productId' and is_active;
 if p.id is null or p.mmv_id::text is distinct from coalesce(f.subject->>'mmvIdentity',f.subject->>'mmvId')
  or p.model_year::text is distinct from f.subject->>'modelYear' or f.proposal->>'currencyCode' is distinct from 'BRL'
  or f.proposal->>'priceType' is distinct from 'msrp'
 then return jsonb_build_object('verified',false,'validNow',false,'reason','IDENTITY_OR_CURRENCY');end if;
 for ce in select e.*,s.source_url,s.observed_at,s.semantic_document,a.compressed_sha256,a.gzip_base64,
   v.proof,v.input_hash,r.input run_input,r.summary run_summary,j.id job_id
  from public.qa_commercial_evidence e join public.qa_commercial_price_proofs v on v.evidence_id=e.id and v.proof is not null
  join public.agent_source_snapshots s on s.id=e.snapshot_id
  join public.qa_commercial_artifacts a on a.sha256=e.artifact_sha256
  join public.agent_runs r on r.id=e.run_id
  join public.agent_jobs j on j.id::text=r.input->>'jobId'
  join public.agent_runs origin on origin.id=f.run_id and origin.provider='commercial-source' and origin.status='COMPLETED'
  where e.finding_id=f.id and v.input_hash=public.qa_commercial_review_input_hash(e.id)
   and r.provider='commercial-source' and r.status='COMPLETED' and r.agent_type='PRICE_INTELLIGENCE' and r.market='BR'
   and j.status='COMPLETED' and j.input->>'provider'='commercial-source' and j.input->>'commercialRunId'=r.id::text
   and r.summary->>'consolidated'='true' and r.summary->>'providerCalls'='0'
   and r.summary#>>'{financial,decision}'='ZERO_PROVIDER_NO_RESERVATION_REQUIRED'
   and r.summary#>>'{financial,actualUsd}'='0'
   and s.semantic_document#>>'{commercial,runId}'=r.id::text and s.semantic_document#>>'{commercial,jobId}'=j.id::text
   and s.http_status=200 and s.market='BR' and public.qa_s28f_key(s.brand)=public.qa_s28f_key(p.brand)
   and public.qa_s28f_key(r.brand)=public.qa_s28f_key(p.brand) and public.qa_s28f_key(j.brand)=public.qa_s28f_key(p.brand)
   and s.observed_at between r.started_at and r.completed_at
   and s.content_sha256=e.artifact_sha256 and s.semantic_document#>>'{commercial,artifactSha256}'=a.sha256
   and a.compressed_sha256=encode(sha256(decode(a.gzip_base64,'base64')),'hex')
   and public.qa_commercial_url_allowed(p.brand,s.source_url) and e.evidence->>'sourceUrl'=s.source_url
   and exists(select from jsonb_array_elements(s.semantic_document#>'{commercial,receipts}') receipt
    where receipt->>'url'=s.source_url and receipt->>'status'='OK' and receipt->>'httpStatus'='200'
     and receipt->>'sha256'=a.sha256 and receipt->>'strategy'=e.evidence->>'method'
     and r.summary->'receipts' @> jsonb_build_array(receipt))
   and e.evidence->>'kind' in ('MSRP','PROMOTIONAL') and e.evidence->>'currency'='BRL'
   and e.evidence->>'amount'=f.proposal->>'amount' and e.evidence->>'modelYear'=p.model_year::text
   and e.evidence->'conflicts'='[]'::jsonb and e.reconciliation->>'status'='PRICE_CANDIDATE'
   and e.reconciliation->'candidateProductIds'=jsonb_build_array(p.id::text)
   and e.reconciliation->'mmvIds'=jsonb_build_array(p.mmv_id)
   and exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
    where m.id=p.mmv_id and m.status='ACTIVE' and m.market='BR' and m.brand=p.brand and m.model=p.model
     and upper(m.official_version_label)=upper(p.version) and y.model_year=p.model_year and y.status='ACTIVE')
  order by (v.proof->>'endsOn' is not null) desc,s.observed_at desc
 loop
  q:=ce.proof;
  if q->>'revision'<>'COMMERCIAL_PRICE_PROOF_V1' or q->>'productId'<>p.id::text
   or q->>'mmvId'<>p.mmv_id::text or q->>'modelYear'<>p.model_year::text
   or q->>'amount'<>f.proposal->>'amount' or q->>'currencyCode'<>'BRL' or q->>'priceType'<>'msrp'
   or q->>'startsOn' is distinct from f.proposal->>'startsOn' or q->>'endsOn' is distinct from f.proposal->>'endsOn'
   or q->>'segmentSha256'<>encode(sha256(convert_to(q->>'commercialTerms','UTF8')),'hex')
   or q->>'textSha256'<>encode(sha256(convert_to(ce.semantic_document#>>'{commercial,fullText}','UTF8')),'hex')
  then continue;end if;
  -- Same applicable identity with a different live advertised vehicle amount is a conflict.
  if exists(select from public.qa_commercial_evidence alt join public.agent_runs ar on ar.id=alt.run_id
    where alt.id<>ce.id and alt.reconciliation->'candidateProductIds'=jsonb_build_array(p.id::text)
     and alt.evidence->>'modelYear'=p.model_year::text and alt.evidence->>'kind' in ('MSRP','PROMOTIONAL')
     and alt.evidence->>'currency'='BRL' and alt.evidence->>'amount'<>q->>'amount'
     and alt.evidence->'conflicts'='[]'::jsonb and ar.status='COMPLETED' and ar.provider='commercial-source'
     and public.qa_commercial_url_allowed(p.brand,alt.evidence->>'sourceUrl')
     and alt.observed_at>=f.created_at
     and coalesce((alt.evidence->>'validFrom')::date,'-infinity'::date)<=coalesce((q->>'endsOn')::date,'infinity'::date)
     and coalesce((alt.evidence->>'validTo')::date,'infinity'::date)>=coalesce((q->>'startsOn')::date,'-infinity'::date))
  then return jsonb_build_object('verified',false,'validNow',false,'reason','CONTRADICTORY_PRICES');end if;
  return jsonb_build_object('revision','PRICE_REVIEW_CONTRACT_V1','provider','commercial-source',
   'findingId',f.id,'sourceUrl',ce.source_url,'evidenceAt',ce.observed_at,'observedAmount',q->'amount',
   'period',q||jsonb_build_object('effectiveStartsOn',coalesce(q->>'startsOn',(ce.observed_at at time zone 'America/Sao_Paulo')::date::text),
    'manufacturerStartsOn',q->'startsOn','firstObservedAt',ce.observed_at,'lastObservedAt',ce.observed_at,
    'snapshot',ce.snapshot_id,'artifactSha256',ce.artifact_sha256,'commercialEvidenceId',ce.id,'workerJobId',ce.job_id),
   'verified',true,'validNow',today between coalesce((q->>'startsOn')::date,(ce.observed_at at time zone 'America/Sao_Paulo')::date)
     and coalesce((q->>'endsOn')::date,'infinity'::date),'reason','VERIFIED_SEGMENT');
 end loop;
 return jsonb_build_object('verified',false,'validNow',false,'reason','MISSING_OR_INVALID_COMMERCIAL_PROOF');
end $function$;
create or replace function public.qa_commercial_price_review_contract(p_finding uuid) returns jsonb language plpgsql stable set search_path='' as $wrap$
declare old jsonb;recovered jsonb;begin
 old:=public.qa_price_my_previous_qa_commercial_price_review_contract(p_finding);
 if old->>'verified'='true' then return old;end if;
 recovered:=public.qa_price_my_contract(p_finding);
 return coalesce(recovered,old);
end $wrap$;
do $guard$ begin if md5(pg_get_functiondef('public.s28_decide_price_finding(uuid,text,uuid,text,date)'::regprocedure))<>'c1f0b4a8276025d4c5d37159c9d2a31e' then raise exception 'PRICE_MY_PARALLEL_CHANGE:s28_decide_price_finding';end if;end $guard$;
CREATE OR REPLACE FUNCTION public.qa_price_my_previous_s28_decide_price_finding(p_finding uuid, p_fingerprint text, p_expected_review uuid, p_decision text, p_starts_on date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE proof record; panel_period jsonb; actor uuid:=auth.uid();f public.agent_findings;r public.agent_runs;p public.products;
 latest public.agent_reviews;price public.product_public_prices;current_price public.product_public_prices;
 reviewed uuid;source_url text;amount numeric;
begin
 perform public.qa_review_assert_active('FINDING',p_finding);
 IF actor IS NULL THEN RAISE EXCEPTION 'S28_PRICE_AUTH_REQUIRED';END IF;
 PERFORM public.assert_active_pricing_admin(actor);
 IF p_decision IS NULL OR p_decision NOT IN ('ACCEPT','REJECT','DEFER') THEN RAISE EXCEPTION 'S28_PRICE_DECISION_INVALID';END IF;
 SELECT * INTO f FROM public.agent_findings WHERE id=p_finding FOR UPDATE;
 SELECT * INTO r FROM public.agent_runs WHERE id=f.run_id;
 IF f.id IS NULL OR f.fingerprint IS DISTINCT FROM p_fingerprint OR NOT f.requires_review
   OR f.finding_type NOT IN ('NEW_PRICE','PRICE_CHANGE') OR r.agent_type IS DISTINCT FROM 'PRICE_INTELLIGENCE'
   OR r.status IS DISTINCT FROM 'COMPLETED' OR r.market IS DISTINCT FROM 'BR'
 THEN RAISE EXCEPTION 'S28_PRICE_FINDING_STALE';END IF;
 SELECT * INTO latest FROM public.agent_reviews WHERE finding_id=f.id ORDER BY created_at DESC,id DESC LIMIT 1;
 IF latest.id IS DISTINCT FROM p_expected_review OR latest.decision IN ('ACCEPT','REJECT')
 THEN RAISE EXCEPTION 'S28_PRICE_REVIEW_STALE';END IF;
 IF coalesce(f.subject->>'productId','') !~ '^[1-9][0-9]*$' THEN RAISE EXCEPTION 'S28_PRICE_IDENTITY_UNVERIFIED';END IF;
 SELECT * INTO p FROM public.products WHERE id=(f.subject->>'productId')::bigint AND is_active FOR SHARE;
 IF p.id IS NULL OR p.mmv_id IS NULL OR p.mmv_id::text IS DISTINCT FROM coalesce(f.subject->>'mmvIdentity',f.subject->>'mmvId')
   OR (f.subject ? 'mmvId' AND f.subject->>'mmvId' IS DISTINCT FROM p.mmv_id::text)
   OR p.model_year::text IS DISTINCT FROM f.subject->>'modelYear' OR lower(p.brand) IS DISTINCT FROM lower(r.brand)
   OR nullif(btrim(p.version),'') IS NULL
   OR NOT EXISTS(SELECT FROM public.catalog_mmvs m WHERE m.id=p.mmv_id AND m.market='BR' AND m.status='ACTIVE' AND m.brand=p.brand AND m.model=p.model)
   OR NOT EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=p.model_year)
 THEN RAISE EXCEPTION 'S28_PRICE_IDENTITY_UNVERIFIED';END IF;
 IF f.proposal->>'currencyCode' IS DISTINCT FROM 'BRL'
   OR coalesce(f.proposal->>'amount','') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$'
 THEN RAISE EXCEPTION 'S28_PRICE_AMOUNT_INVALID';END IF;
 amount:=(f.proposal->>'amount')::numeric;
 IF amount<=0 OR (f.payload ? 'observedAmount' AND (f.payload->>'observedAmount')::numeric IS DISTINCT FROM amount)
   OR (jsonb_typeof(f.payload->'ambiguityReasons')='array' AND jsonb_array_length(f.payload->'ambiguityReasons')>0)
 THEN RAISE EXCEPTION 'S28_PRICE_AMOUNT_INVALID';END IF;
 SELECT * INTO proof FROM public.qa_s28h_price_review_evidence(array[f.id]);
 IF NOT FOUND OR proof.verified IS NOT TRUE THEN RAISE EXCEPTION 'S28_PRICE_SOURCE_MISSING';END IF;
 source_url:=proof.source_url;
 panel_period:=proof.period;
 IF p_decision='ACCEPT' THEN
   IF proof.valid_now IS NOT TRUE THEN RAISE EXCEPTION 'S28_PRICE_PANEL_EXPIRED';END IF;
   p_starts_on:=coalesce((panel_period->>'effectiveStartsOn')::date,(f.proposal->>'startsOn')::date,(proof.evidence_at at time zone 'America/Sao_Paulo')::date);
   IF p_starts_on IS NULL THEN RAISE EXCEPTION 'S28_PRICE_START_DATE_REQUIRED';END IF;
   PERFORM pg_catalog.pg_advisory_xact_lock(9472,p.id::integer);
   SELECT * INTO current_price FROM public.product_public_prices WHERE product_id=p.id AND status='published'
     ORDER BY starts_on DESC,id DESC LIMIT 1 FOR UPDATE;
   IF (f.finding_type='NEW_PRICE' AND current_price.id IS NOT NULL)
     OR (f.finding_type='PRICE_CHANGE' AND current_price.id::text IS DISTINCT FROM f.payload->>'priorPriceId')
   THEN RAISE EXCEPTION 'S28_PRICE_CANONICAL_CHANGED';END IF;
   INSERT INTO public.product_public_prices(product_id,amount,currency_code,starts_on,ends_on,status,source_type,
     source_reference,source_snapshot,price_type,created_by,updated_by)
   VALUES(p.id,amount,'BRL',p_starts_on,(panel_period->>'endsOn')::date,'draft','manual',source_url,
     jsonb_build_object('operatorReviewedFindingId',f.id,'findingFingerprint',f.fingerprint,'mmvId',p.mmv_id,'modelYear',p.model_year,'sourceUrl',source_url,'panel',panel_period,'effectiveStartsOn',p_starts_on,'manufacturerStartsOn',coalesce(panel_period->'manufacturerStartsOn',f.proposal->'startsOn'),'lastObservedAt',proof.evidence_at),
     'msrp',actor,actor) RETURNING * INTO price;
   SELECT * INTO price FROM public.publish_product_public_price(price.id,actor,price.lock_version,gen_random_uuid());
 END IF;
 INSERT INTO public.agent_reviews(finding_id,decision,note,reviewed_by)
 VALUES(f.id,p_decision,CASE WHEN p_decision='ACCEPT' THEN 'Preço canônico publicado nesta decisão: '||price.id::text ELSE 'Decisão humana pela fila de Revisões.' END,actor)
 RETURNING id INTO reviewed;
 RETURN jsonb_build_object('status',CASE p_decision WHEN 'ACCEPT' THEN 'APPROVED' WHEN 'REJECT' THEN 'REJECTED' ELSE 'POSTPONED' END,
   'reviewId',reviewed,'priceId',price.id,'productId',p.id);
END $function$;
CREATE OR REPLACE FUNCTION public.s28_decide_price_finding(p_finding uuid, p_fingerprint text, p_expected_review uuid, p_decision text, p_starts_on date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE proof record; panel_period jsonb; actor uuid:=auth.uid();f public.agent_findings;r public.agent_runs;p public.products;
 latest public.agent_reviews;price public.product_public_prices;current_price public.product_public_prices;
 reviewed uuid;source_url text;amount numeric;
begin
 perform public.qa_review_assert_active('FINDING',p_finding);
 IF actor IS NULL THEN RAISE EXCEPTION 'S28_PRICE_AUTH_REQUIRED';END IF;
 PERFORM public.assert_active_pricing_admin(actor);
 IF p_decision IS NULL OR p_decision NOT IN ('ACCEPT','REJECT','DEFER') THEN RAISE EXCEPTION 'S28_PRICE_DECISION_INVALID';END IF;
 SELECT * INTO f FROM public.agent_findings WHERE id=p_finding FOR UPDATE;
 SELECT * INTO r FROM public.agent_runs WHERE id=f.run_id;
 IF f.id IS NULL OR f.fingerprint IS DISTINCT FROM p_fingerprint OR NOT f.requires_review
   OR f.finding_type NOT IN ('NEW_PRICE','PRICE_CHANGE') OR r.agent_type IS DISTINCT FROM 'PRICE_INTELLIGENCE'
   OR r.status IS DISTINCT FROM 'COMPLETED' OR r.market IS DISTINCT FROM 'BR'
 THEN RAISE EXCEPTION 'S28_PRICE_FINDING_STALE';END IF;
 SELECT * INTO latest FROM public.agent_reviews WHERE finding_id=f.id ORDER BY created_at DESC,id DESC LIMIT 1;
 IF latest.id IS DISTINCT FROM p_expected_review OR latest.decision IN ('ACCEPT','REJECT')
 THEN RAISE EXCEPTION 'S28_PRICE_REVIEW_STALE';END IF;
 -- A rejection retires a bad candidate; source/MY validation remains mandatory for publication.
 IF p_decision='REJECT' THEN
  IF EXISTS(SELECT FROM public.product_public_prices px WHERE px.status='published' AND px.source_snapshot->>'operatorReviewedFindingId'=f.id::text)
   THEN RAISE EXCEPTION 'S28_PRICE_CANONICAL_CHANGED';END IF;
  INSERT INTO public.agent_reviews(finding_id,decision,note,reviewed_by) VALUES(f.id,'REJECT','Rejeição humana; nenhuma publicação.',actor) RETURNING id INTO reviewed;
  RETURN jsonb_build_object('status','REJECTED','reviewId',reviewed,'productId',f.subject->>'productId','priceId',null);
 END IF;
 IF coalesce(f.subject->>'productId','') !~ '^[1-9][0-9]*$' THEN RAISE EXCEPTION 'S28_PRICE_IDENTITY_UNVERIFIED';END IF;
 SELECT * INTO p FROM public.products WHERE id=(f.subject->>'productId')::bigint AND is_active FOR SHARE;
 IF p.id IS NULL OR p.mmv_id IS NULL OR p.mmv_id::text IS DISTINCT FROM coalesce(f.subject->>'mmvIdentity',f.subject->>'mmvId')
   OR (f.subject ? 'mmvId' AND f.subject->>'mmvId' IS DISTINCT FROM p.mmv_id::text)
   OR p.model_year::text IS DISTINCT FROM f.subject->>'modelYear' OR lower(p.brand) IS DISTINCT FROM lower(r.brand)
   OR nullif(btrim(p.version),'') IS NULL
   OR NOT EXISTS(SELECT FROM public.catalog_mmvs m WHERE m.id=p.mmv_id AND m.market='BR' AND m.status='ACTIVE' AND public.qa_s28f_key(m.brand)=public.qa_s28f_key(p.brand) AND public.qa_s28f_key(m.model)=public.qa_s28f_key(p.model))
   OR NOT (EXISTS(SELECT FROM public.catalog_mmv_model_years y WHERE y.mmv_id=p.mmv_id AND y.model_year=p.model_year AND y.status='ACTIVE')
    OR coalesce(public.qa_price_my_contract(f.id)->>'verified'='true',false))
 THEN RAISE EXCEPTION 'S28_PRICE_IDENTITY_UNVERIFIED';END IF;
 IF f.proposal->>'currencyCode' IS DISTINCT FROM 'BRL'
   OR coalesce(f.proposal->>'amount','') !~ '^[0-9]{1,12}([.][0-9]{1,2})?$'
 THEN RAISE EXCEPTION 'S28_PRICE_AMOUNT_INVALID';END IF;
 amount:=(f.proposal->>'amount')::numeric;
 IF amount<=0 OR (f.payload ? 'observedAmount' AND (f.payload->>'observedAmount')::numeric IS DISTINCT FROM amount)
   OR (jsonb_typeof(f.payload->'ambiguityReasons')='array' AND jsonb_array_length(f.payload->'ambiguityReasons')>0)
 THEN RAISE EXCEPTION 'S28_PRICE_AMOUNT_INVALID';END IF;
 SELECT * INTO proof FROM public.qa_s28h_price_review_evidence(array[f.id]);
 IF NOT FOUND OR proof.verified IS NOT TRUE THEN RAISE EXCEPTION 'S28_PRICE_SOURCE_MISSING';END IF;
 source_url:=proof.source_url;
 panel_period:=proof.period;
 IF p_decision='ACCEPT' THEN
   IF proof.valid_now IS NOT TRUE THEN RAISE EXCEPTION 'S28_PRICE_PANEL_EXPIRED';END IF;
   p_starts_on:=coalesce((panel_period->>'effectiveStartsOn')::date,(f.proposal->>'startsOn')::date,(proof.evidence_at at time zone 'America/Sao_Paulo')::date);
   IF p_starts_on IS NULL THEN RAISE EXCEPTION 'S28_PRICE_START_DATE_REQUIRED';END IF;
   PERFORM pg_catalog.pg_advisory_xact_lock(9472,p.id::integer);
   SELECT * INTO current_price FROM public.product_public_prices WHERE product_id=p.id AND status='published'
     ORDER BY starts_on DESC,id DESC LIMIT 1 FOR UPDATE;
   IF (f.finding_type='NEW_PRICE' AND current_price.id IS NOT NULL)
     OR (f.finding_type='PRICE_CHANGE' AND current_price.id::text IS DISTINCT FROM f.payload->>'priorPriceId')
   THEN RAISE EXCEPTION 'S28_PRICE_CANONICAL_CHANGED';END IF;
   INSERT INTO public.product_public_prices(product_id,amount,currency_code,starts_on,ends_on,status,source_type,
     source_reference,source_snapshot,price_type,created_by,updated_by)
   VALUES(p.id,amount,'BRL',p_starts_on,(panel_period->>'endsOn')::date,'draft','manual',source_url,
     jsonb_build_object('operatorReviewedFindingId',f.id,'findingFingerprint',f.fingerprint,'mmvId',p.mmv_id,'modelYear',p.model_year,'sourceUrl',source_url,'panel',panel_period,'effectiveStartsOn',p_starts_on,'manufacturerStartsOn',coalesce(panel_period->'manufacturerStartsOn',f.proposal->'startsOn'),'lastObservedAt',proof.evidence_at),
     'msrp',actor,actor) RETURNING * INTO price;
   SELECT * INTO price FROM public.publish_product_public_price(price.id,actor,price.lock_version,gen_random_uuid());
 END IF;
 INSERT INTO public.agent_reviews(finding_id,decision,note,reviewed_by)
 VALUES(f.id,p_decision,CASE WHEN p_decision='ACCEPT' THEN 'Preço canônico publicado nesta decisão: '||price.id::text ELSE 'Decisão humana pela fila de Revisões.' END,actor)
 RETURNING id INTO reviewed;
 RETURN jsonb_build_object('status',CASE p_decision WHEN 'ACCEPT' THEN 'APPROVED' WHEN 'REJECT' THEN 'REJECTED' ELSE 'POSTPONED' END,
   'reviewId',reviewed,'priceId',price.id,'productId',p.id);
END $function$;
do $guard$ begin if md5(pg_get_functiondef('public.qa_commercial_stage_evidence(agent_jobs,uuid,uuid,text,jsonb,jsonb)'::regprocedure))<>'629f8a6028e297c546d0bb0cc04e1f21' then raise exception 'PRICE_MY_PARALLEL_CHANGE:qa_commercial_stage_evidence';end if;end $guard$;
CREATE OR REPLACE FUNCTION public.qa_price_my_previous_qa_commercial_stage_evidence(j agent_jobs, rid uuid, sid uuid, artifact_sha text, e jsonb, recon jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
       'observed_at',e->>'capturedAt','v',jsonb_build_object('excerpt',concat_ws(' ',e->>'identityText','BRL '||(e->>'amount'),e->>'excerpt'),'locator',e->>'locator')),rid,proposal);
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
     values(gen_random_uuid(),fid,case when e->>'method'='PDF' then 'TECHNICAL_SHEET' else 'MODEL_PAGE' end,e->>'sourceUrl',left(e->>'excerpt',1000),e->>'fingerprint',
      jsonb_build_object('sourceSnapshotId',sid,'artifactSha256',artifact_sha,'locator',e->>'locator',
       'conditions',e->>'conditions','method',e->>'method','modelYear',e->'modelYear'),(e->>'capturedAt')::timestamptz)
     on conflict(finding_id,evidence_fingerprint) do nothing;
    end if;
   end if;
  end if;

 return fid;
end $function$;
CREATE OR REPLACE FUNCTION public.qa_commercial_stage_evidence(j agent_jobs, rid uuid, sid uuid, artifact_sha text, e jsonb, recon jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
   -- Reuse an open price investigation for the same commercial identity/amount.
   select f.id into existing from public.agent_findings f
    where (pid is not null or (recon->>'status'='PRICE_CANDIDATE' and jsonb_array_length(recon->'mmvIds')=1))
     and f.finding_type in ('NEW_PRICE','PRICE_CHANGE') and public.qa_review_active('FINDING',f.id)
     and coalesce(f.subject->>'mmvId',f.subject->>'mmvIdentity')=coalesce(pr.mmv_id::text,recon#>>'{mmvIds,0}')
     and f.proposal->>'amount'=e->>'amount' and f.proposal->>'currencyCode'='BRL'
     and (f.subject->>'modelYear' is null or e->>'modelYear' is null or f.subject->>'modelYear'=e->>'modelYear')
     and (e->>'validFrom' is null or f.proposal->>'startsOn' is null or e->>'validFrom'=f.proposal->>'startsOn')
     and (e->>'validTo' is null or f.proposal->>'endsOn' is null or e->>'validTo'=f.proposal->>'endsOn')
     and not exists(select from public.agent_reviews rv where rv.finding_id=f.id and rv.decision in ('ACCEPT','REJECT'))
    order by f.created_at,f.id limit 1;
   if existing is not null then return existing;end if;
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
       'observed_at',e->>'capturedAt','v',jsonb_build_object('excerpt',concat_ws(' ',e->>'identityText','BRL '||(e->>'amount'),e->>'excerpt'),'locator',e->>'locator')),rid,proposal);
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
     values(gen_random_uuid(),fid,case when e->>'method'='PDF' then 'TECHNICAL_SHEET' else 'MODEL_PAGE' end,e->>'sourceUrl',left(e->>'excerpt',1000),e->>'fingerprint',
      jsonb_build_object('sourceSnapshotId',sid,'artifactSha256',artifact_sha,'locator',e->>'locator',
       'conditions',e->>'conditions','method',e->>'method','modelYear',e->'modelYear'),(e->>'capturedAt')::timestamptz)
     on conflict(finding_id,evidence_fingerprint) do nothing;
    end if;
   end if;
  end if;

 return fid;
end $function$;
do $acl$ declare f record;begin
 for f in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_price_my_%' loop
  execute format('revoke all on function %s from public,anon,authenticated',f.sig);
  execute format('grant execute on function %s to service_role',f.sig);
 end loop;
end $acl$;
revoke all on function public.qa_confirm_price_my(uuid,text,integer,text,bigint,text,text) from public,anon;
grant execute on function public.qa_confirm_price_my(uuid,text,integer,text,bigint,text,text) to authenticated,service_role;
