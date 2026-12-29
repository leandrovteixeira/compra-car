-- QA only. Derived proofs never decide, publish, or rewrite the original finding.
do $$ begin
 if not exists(select from public.qa_execution_policy_revisions where version=696 and mode='SUPERVISED')
 then raise exception 'QA_696_REQUIRED';end if;
end $$;

create table public.qa_commercial_price_proofs (
 id uuid primary key default gen_random_uuid(),
 evidence_id uuid not null references public.qa_commercial_evidence(id),
 input_hash text not null check(input_hash ~ '^[a-f0-9]{64}$'),
 proof jsonb, reason text not null, created_at timestamptz not null default now(),
 unique(evidence_id,input_hash)
);
alter table public.qa_commercial_price_proofs enable row level security;
revoke all on public.qa_commercial_price_proofs from public,anon,authenticated;
grant select,insert on public.qa_commercial_price_proofs to service_role;

create function public.qa_commercial_review_input_hash(p_evidence uuid)
returns text language sql stable set search_path='' as $$
 select encode(sha256(convert_to(jsonb_build_array(to_jsonb(e),to_jsonb(s),
  f.fingerprint,f.subject,f.proposal,a.sha256,a.compressed_sha256,a.byte_length,
  encode(sha256(decode(a.gzip_base64,'base64')),'hex'))::text,'UTF8')),'hex')
 from public.qa_commercial_evidence e join public.agent_source_snapshots s on s.id=e.snapshot_id
 join public.agent_findings f on f.id=e.finding_id
 join public.qa_commercial_artifacts a on a.sha256=e.artifact_sha256 where e.id=p_evidence
$$;

create function public.qa_commercial_review_inputs(p_run uuid default null,p_limit int default 50)
returns setof jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('evidenceId',e.id,'inputHash',h.hash,'sourceUrl',s.source_url,
  'capturedAt',s.observed_at,'amount',f.proposal->>'amount',
  'target',jsonb_build_object('productId',p.id::text,'mmvId',p.mmv_id,'brand',p.brand,'model',p.model,'version',p.version,'modelYear',p.model_year),
  'targets',(select jsonb_agg(jsonb_build_object('productId',t.id::text,'mmvId',t.mmv_id,'brand',t.brand,'model',t.model,'version',t.version,'modelYear',t.model_year))
    from public.products t where t.is_active and public.qa_s28f_key(t.brand)=public.qa_s28f_key(p.brand)),
  'artifactHash',a.sha256,'compressedHash',a.compressed_sha256,'byteLength',a.byte_length,
  'gzipBase64',a.gzip_base64,'contentType',a.content_type,
  'textHash',encode(sha256(convert_to(s.semantic_document#>>'{commercial,fullText}','UTF8')),'hex'))
 from public.qa_commercial_evidence e join public.agent_findings f on f.id=e.finding_id
 join public.agent_source_snapshots s on s.id=e.snapshot_id
 join public.qa_commercial_artifacts a on a.sha256=e.artifact_sha256
 join public.products p on p.id::text=f.subject->>'productId'
 cross join lateral (select public.qa_commercial_review_input_hash(e.id) hash) h
 where (p_run is null or e.run_id=p_run) and f.finding_type in ('NEW_PRICE','PRICE_CHANGE')
  and f.requires_review and public.qa_review_active('FINDING',f.id)
  and not exists(select from public.agent_reviews rv where rv.finding_id=f.id and rv.decision in ('ACCEPT','REJECT'))
  and not exists(select from public.qa_commercial_price_proofs v where v.evidence_id=e.id and v.input_hash=h.hash)
 order by f.created_at,e.id limit least(greatest(p_limit,1),50)
$$;

create function public.qa_commercial_record_review_proof(p_evidence uuid,p_input_hash text,p_proof jsonb,p_reason text)
returns void language plpgsql security definer set search_path='' as $$
declare e public.qa_commercial_evidence;s public.agent_source_snapshots;begin
 select * into strict e from public.qa_commercial_evidence where id=p_evidence for share;
 select * into strict s from public.agent_source_snapshots where id=e.snapshot_id for share;
 if p_input_hash is distinct from public.qa_commercial_review_input_hash(e.id)
  or p_reason not in ('VERIFIED_SEGMENT','UNSUPPORTED_ARTIFACT','COMPRESSED_INTEGRITY','ARTIFACT_INTEGRITY',
    'SNAPSHOT_TEXT_INTEGRITY','INSUFFICIENT_SEGMENT_IDENTITY_MY_OR_PRICE','INVALID_COMPRESSED_ARTIFACT')
 then raise exception 'COMMERCIAL_PROOF_STALE';end if;
 if p_proof is not null and (p_proof->>'revision' is distinct from 'COMMERCIAL_PRICE_PROOF_V1'
  or p_reason<>'VERIFIED_SEGMENT' or length(p_proof->>'commercialTerms')>12000
  or position(p_proof->>'commercialTerms' in s.semantic_document#>>'{commercial,fullText}')=0
  or p_proof->>'segmentSha256' is distinct from encode(sha256(convert_to(p_proof->>'commercialTerms','UTF8')),'hex')
  or p_proof->>'textSha256' is distinct from encode(sha256(convert_to(s.semantic_document#>>'{commercial,fullText}','UTF8')),'hex'))
 then raise exception 'COMMERCIAL_PROOF_INVALID';end if;
 insert into public.qa_commercial_price_proofs(evidence_id,input_hash,proof,reason)
 values(e.id,p_input_hash,p_proof,p_reason) on conflict(evidence_id,input_hash) do nothing;
end $$;

-- Common normalized proof. Legacy source-specific verification remains unchanged.
do $$ declare d text;begin
 select pg_get_functiondef('public.qa_s28h_price_review_evidence(uuid[])'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28h_price_review_evidence(','FUNCTION public.qa_price_previous_review_evidence(');
end $$;

create function public.qa_commercial_price_review_contract(p_finding uuid)
returns jsonb language plpgsql stable set search_path='' as $$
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
end $$;

create function public.qa_price_review_contract(p_finding uuid)
returns jsonb language plpgsql stable set search_path='' as $$
declare v record;begin
 if exists(select from public.agent_findings f join public.agent_runs r on r.id=f.run_id
  where f.id=p_finding and r.provider='commercial-source') then
  return public.qa_commercial_price_review_contract(p_finding);
 end if;
 select * into v from public.qa_price_previous_review_evidence(array[p_finding]);
 return jsonb_build_object('revision','PRICE_REVIEW_CONTRACT_V1','provider','official-panel',
  'findingId',p_finding,'sourceUrl',v.source_url,'evidenceAt',v.evidence_at,'observedAmount',v.observed_amount,
  'period',v.period,'verified',coalesce(v.verified,false),'validNow',coalesce(v.valid_now,false),'bonus',v.bonus);
end $$;

create or replace function public.qa_s28h_price_review_evidence(p_ids uuid[])
returns table(finding_id uuid,source_url text,evidence_at timestamptz,observed_amount numeric,period jsonb,verified boolean,valid_now boolean,bonus text)
language sql stable set search_path='' as $$
 select id,c->>'sourceUrl',(c->>'evidenceAt')::timestamptz,(c->>'observedAmount')::numeric,
  nullif(c->'period','null'::jsonb),coalesce((c->>'verified')::boolean,false),coalesce((c->>'validNow')::boolean,false),c->>'bonus'
 from unnest(p_ids) id cross join lateral (select public.qa_price_review_contract(id) c) proof
$$;

do $$ declare n record;begin
 for n in select oid::regprocedure signature from pg_proc where pronamespace='public'::regnamespace
  and proname in ('qa_commercial_review_input_hash','qa_commercial_review_inputs','qa_commercial_record_review_proof',
    'qa_price_previous_review_evidence','qa_commercial_price_review_contract','qa_price_review_contract') loop
  execute format('revoke all on function %s from public,anon,authenticated',n.signature);
  execute format('grant execute on function %s to service_role',n.signature);
 end loop;
end $$;
