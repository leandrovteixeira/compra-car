-- Real QA database contracts, synthetic evidence only, all effects rolled back.
begin;
set local lock_timeout='3s';
set local statement_timeout='20s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$
declare p public.qa_execution_policy_revisions;j public.agent_jobs;ctx jsonb;capture jsonb;rec jsonb;
 target public.products;source_url text;rid uuid;fp text;before_prices bigint;before_products bigint;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 assert p.version=696 and p.mode='SUPERVISED' and p.global_slots=1,'PRESERVE_POLICY';
 select count(*) into before_prices from public.product_public_prices;
 select count(*) into before_products from public.products;
 select * into strict target from public.products where id=1173;
 select c.source_entries->0->>'url' into strict source_url from public.brand_connectors c
  join public.brand_connector_targets t on t.id=c.target_id where c.status='ACTIVE' and public.qa_s28f_key(t.brand)='GWM';
 insert into public.agent_jobs(job_type,status,market,brand,created_by,claimed_at,input)
 values('SOURCE_MONITOR','RUNNING','BR','GWM',p.actor_id,now(),jsonb_build_object('provider','commercial-source',
  'revision',p.version,'maximumProviderCalls',0,'maximumUsd',0)) returning * into j;
 ctx:=public.qa_commercial_source_context(j.id,j.claimed_at);rid:=(ctx->>'runId')::uuid;
 assert ctx->>'brand'='GWM' and jsonb_array_length(ctx->'seeds')>0,'SCOPED_CONTEXT';
 assert not public.qa_commercial_url_allowed('GWM','https://gwmmotors.com.br.evil.example/'),'DOMAIN_SUFFIX_REJECTED';
 fp:=encode(sha256(convert_to('QA_ROLLBACK_ONLY_COMMERCIAL','UTF8')),'hex');
 capture:=jsonb_build_object('url',source_url,'discoveredFrom',source_url,'category','MODEL_PAGE','contentType','text/html',
  'sha256',encode(sha256(convert_to('QA rollback fixture','UTF8')),'hex'),'byteLength',19,
  'gzipBase64','H4sIAAAAAAAACgt0VCjKz8lJSkzOVkjLrCgpLUoFAGjh54QTAAAA','text','QA rollback fixture',
  'receipts','[]'::jsonb,'matches',jsonb_build_array(jsonb_build_object('status','PRICE_CANDIDATE',
   'reason','MODEL_YEAR_NOT_EXPLICIT','candidateProductIds','[]'::jsonb,'mmvIds',jsonb_build_array(target.mmv_id),
   'publicationEligible',false,'evidence',jsonb_build_object('fingerprint',fp,'sourceUrl',source_url,'capturedAt',now(),
    'locator','QA_ROLLBACK_ONLY','method','HTML','amount','123450.00','currency','BRL','kind','MSRP',
    'identityText',concat_ws(' ',target.brand,target.model,target.version),'versionHint',target.version,
    'excerpt','QA synthetic price, not manufacturer evidence','conditions','QA rollback only',
    'modelYear',null,'validFrom',null,'validTo',null,'confidence',.85,'conflicts','[]'::jsonb))));
 rec:=public.qa_commercial_source_capture(j.id,j.claimed_at,rid,capture);
 assert rec->>'findings'='0','GATHER_BEFORE_REVIEW';
 rec:=public.qa_commercial_source_capture(j.id,j.claimed_at,rid,capture);
 assert rec->>'findings'='0','DEDUPE_REEXECUTION';
 assert (select count(*) from public.qa_commercial_artifacts where sha256=capture->>'sha256')=1,'CONTENT_DEDUPE';
 -- Correlated source supplies explicit MY. Gather before review and prefer it.
 capture:=jsonb_set(jsonb_set(capture,'{matches,0,evidence,modelYear}','2027'),
  '{matches,0,evidence,fingerprint}',to_jsonb(encode(sha256(convert_to('QA_EXPLICIT_YEAR','UTF8')),'hex')));
 rec:=public.qa_commercial_source_capture(j.id,j.claimed_at,rid,capture);
 rec:=public.qa_commercial_source_finish(j.id,j.claimed_at,rid,
  '{"outcome":"PRICE_CANDIDATE","providerCalls":0,"costUsd":0,"coverage":{"strategy":"HTML"}}');
 assert rec->>'findings'='1','CONSOLIDATED_REVIEW_CREATED';
 assert exists(select from public.agent_findings f where f.run_id=rid and f.proposal->>'publicationBlocked'='true'), 'PUBLICATION_BLOCKED';
 assert exists(select from public.agent_findings f where f.run_id=rid and f.subject->>'modelYear'='2027'),'EXPLICIT_MY_PREFERRED';
 rec:=public.qa_commercial_source_finish(j.id,j.claimed_at,rid,'{"outcome":"PRICE_CANDIDATE"}');
 assert rec->>'findings'='1','FINISH_IDEMPOTENT';
 assert (select count(*) from public.product_public_prices)=before_prices,'NO_PRICE_PUBLICATION';
 assert (select count(*) from public.products)=before_products,'NO_CANONICAL_CHANGE';
 assert (select max(version) from public.qa_execution_policy_revisions)=696,'NO_POLICY_REVISION';
end $$;
select 'PASS commercial capture, provenance, canonical candidates, dedupe and publication guard; rolled back' result;
rollback;
