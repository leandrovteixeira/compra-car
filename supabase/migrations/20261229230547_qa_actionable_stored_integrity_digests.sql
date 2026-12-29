-- Generated integrity metadata changes atomically with source/artifact bytes; no cache trust.
set local lock_timeout='3s';
do $guard$ begin
 if current_setting('server_encoding')<>'UTF8' then raise exception 'ACTIONABLE_INTEGRITY_UTF8_REQUIRED';end if;
 if md5(pg_get_functiondef('public.qa_price_my_hash(uuid)'::regprocedure))<>'afbdc34c1bf2beb1a32a2c9a9a5b19cd' then raise exception 'ACTIONABLE_DIGEST_PARALLEL_CHANGE';end if;
end $guard$;
alter table public.qa_commercial_artifacts add column qa_review_compressed_sha256 text
 generated always as (encode(sha256(decode(gzip_base64,'base64')),'hex')) stored;
alter table public.agent_source_snapshots
 add column qa_review_document_sha256 text generated always as (encode(extensions.digest(semantic_document::text,'sha256'),'hex')) stored,
 add column qa_review_run_id text generated always as (semantic_document#>>'{commercial,runId}') stored,
 add column qa_review_commercial_revision text generated always as (semantic_document#>>'{commercial,revision}') stored;
CREATE OR REPLACE FUNCTION public.qa_price_my_hash(fid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select encode(sha256(convert_to(jsonb_build_array(f.fingerprint,f.subject->'productId',f.subject->'mmvId',f.proposal->'amount',f.proposal->'currencyCode',
  jsonb_build_array(p.id,p.mmv_id,p.brand,p.model,p.version,p.model_year,p.is_active),
  jsonb_build_array(m.id,m.status,m.market,m.brand,m.model,m.official_version_label),
  (select jsonb_agg(to_jsonb(y) order by y.model_year) from public.catalog_mmv_model_years y where y.mmv_id=p.mmv_id),
  (select jsonb_agg(jsonb_build_array(t.id,t.mmv_id,t.model_year,t.is_active,t.version) order by t.id) from public.products t where t.mmv_id=p.mmv_id),
  (select jsonb_agg(jsonb_build_array(c.product_id,c.observed_label,c.confidence) order by c.product_id,c.observed_label) from public.price_identity_reconciliation_cache c join public.products pr on pr.id=c.product_id where public.qa_s28f_key(pr.brand)=public.qa_s28f_key(p.brand)),
  (select jsonb_agg(jsonb_build_array(s.id,s.source_url,s.content_sha256,s.http_status,s.qa_review_document_sha256,
    (select jsonb_build_array(rr.status,rr.completed_at,rr.summary->'financial',
      (select jsonb_build_array(j.id,j.status,j.completed_at) from public.agent_jobs j where j.id::text=rr.input->>'jobId')) from public.agent_runs rr where rr.id::text=s.qa_review_run_id),
    a.compressed_sha256,a.qa_review_compressed_sha256) order by s.source_url) from (
    select distinct on(source_url) * from public.agent_source_snapshots where market='BR' and public.qa_s28f_key(brand)=public.qa_s28f_key(p.brand)
      and qa_review_commercial_revision='COMMERCIAL_SOURCE_V1' order by source_url,observed_at desc,id desc) s
    join public.qa_commercial_artifacts a on a.sha256=s.content_sha256),
  (select jsonb_agg(jsonb_build_array(e.id,e.snapshot_id,e.artifact_sha256,e.evidence,e.reconciliation) order by e.id) from public.qa_commercial_evidence e where e.finding_id=f.id)
 )::text,'UTF8')),'hex') from public.agent_findings f cross join lateral public.qa_price_my_target(f.id) p
 join public.catalog_mmvs m on m.id=p.mmv_id where f.id=fid
$function$
;
