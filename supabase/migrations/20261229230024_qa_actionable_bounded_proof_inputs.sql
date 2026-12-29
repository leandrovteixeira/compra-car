-- Keep complete artifact validation within one Data API request deadline; rotate fairly.
do $guard$ begin
 if md5(pg_get_functiondef('public.qa_price_my_work(uuid,integer)'::regprocedure))<>'2695c7a584e60486c9e090d1893ea48f' then raise exception 'ACTIONABLE_PROOF_BOUND_PARALLEL_CHANGE';end if;
end $guard$;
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
  order by (select updated_at from public.qa_price_my_state state where state.finding_id=af.id) nulls first,af.created_at,af.id limit least(greatest(p_limit,1),1)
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
