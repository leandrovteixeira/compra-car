do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_price_my_hash(uuid)'::regprocedure))<>'bee340a28fc83d8deaeb8b4eb18ad049' then raise exception 'ACTIONABLE_RECEIPT_PARALLEL_CHANGE:qa_price_my_hash';end if;
 select pg_get_functiondef('public.qa_price_my_hash(uuid)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_price_my_hash(','FUNCTION public.qa_actionable_prev_price_my_hash(');
end $save$;
do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_price_my_work(uuid,integer)'::regprocedure))<>'e98218170089b60650e01804318d4e24' then raise exception 'ACTIONABLE_RECEIPT_PARALLEL_CHANGE:qa_price_my_work';end if;
 select pg_get_functiondef('public.qa_price_my_work(uuid,integer)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_price_my_work(','FUNCTION public.qa_actionable_prev_price_my_work(');
end $save$;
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
  (select jsonb_agg(jsonb_build_array(s.id,s.source_url,s.content_sha256,s.http_status,s.semantic_document,
    (select jsonb_build_array(rr.status,rr.completed_at,rr.summary->'financial',
      (select jsonb_build_array(j.id,j.status,j.completed_at) from public.agent_jobs j where j.id::text=rr.input->>'jobId')) from public.agent_runs rr where rr.id::text=s.semantic_document#>>'{commercial,runId}'),
    a.compressed_sha256,encode(sha256(decode(a.gzip_base64,'base64')),'hex')) order by s.source_url) from (
    select distinct on(source_url) * from public.agent_source_snapshots where market='BR' and public.qa_s28f_key(brand)=public.qa_s28f_key(p.brand)
      and semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1' order by source_url,observed_at desc,id desc) s
    join public.qa_commercial_artifacts a on a.sha256=s.content_sha256),
  (select jsonb_agg(jsonb_build_array(e.id,e.snapshot_id,e.artifact_sha256,e.evidence,e.reconciliation) order by e.id) from public.qa_commercial_evidence e where e.finding_id=f.id)
 )::text,'UTF8')),'hex') from public.agent_findings f cross join lateral public.qa_price_my_target(f.id) p
 join public.catalog_mmvs m on m.id=p.mmv_id where f.id=fid
$function$
;
CREATE OR REPLACE FUNCTION public.qa_price_my_work(p_run uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 8)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- A collection in progress is not an invalid finding; wait for its committed receipt.
  if exists(select from public.agent_jobs j where j.input->>'provider'='commercial-source'
   and j.status in('RUNNING','QUEUED') and public.qa_s28f_key(j.brand)=public.qa_s28f_key(p.brand)) then continue;end if;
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
end $function$
;
revoke all on function public.qa_actionable_prev_price_my_hash(uuid),public.qa_actionable_prev_price_my_work(uuid,integer) from public,anon,authenticated;
grant execute on function public.qa_actionable_prev_price_my_hash(uuid),public.qa_actionable_prev_price_my_work(uuid,integer) to service_role;
