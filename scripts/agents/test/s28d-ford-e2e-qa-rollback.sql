-- QA integration using actual completed evidence. All writes are rolled back.
begin;
set local role service_role;
do $$ declare p public.qa_execution_policy_revisions;v bigint;a text;j record;n int:=0;
 products_before int;years_before int;reviews_before int;jobs_before int;reserve_hash text;findings_hash text;
 pr public.products; mf jsonb; snap public.agent_source_snapshots; binding uuid:=gen_random_uuid();
 src jsonb; target jsonb; wire text; entry jsonb; scope jsonb; sj public.agent_jobs; result jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled)
  or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')) then raise exception 'QA_NOT_IDLE';end if;
 select count(*) into products_before from public.products;
 select count(*) into years_before from public.catalog_mmv_model_years;
 select count(*) into reviews_before from public.agent_reviews;
 select count(*) into jobs_before from public.agent_jobs;
 select md5(jsonb_agg(to_jsonb(r) order by id)::text) into reserve_hash from public.agent_spend_reservations r;
 select md5(jsonb_agg(to_jsonb(f) order by id)::text) into findings_hash from public.agent_findings f
  where created_at between '2026-12-13T22:10:15Z' and '2026-12-13T22:14:00Z';
 v:=p.version;
 foreach a in array array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'agent',a,false);
 end loop;
 v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'brand','Ford',true);
 v:=public.qa_s28_edit_flight_policy(v,p.actor_id,'S28D Ford integration proof; complete rollback; no provider',
  '{"mode":"SUPERVISED","paused":false,"aiGate":false}');
 for j in select id from public.agent_jobs where job_type='PRODUCT_YEAR' and brand='Ford' and status='COMPLETED'
  and created_at between '2026-12-13T22:10:15Z' and '2026-12-13T22:14:00Z' order by id loop
  perform public.qa_s28b_reassess_completed_job(j.id);n:=n+1;
 end loop;
 -- Actual source binding, existing batch/dispatcher and canonical Spec transaction.
 select * into strict pr from public.products where brand='Ford' and model='Transit Chassi' and version='350E MT' and model_year=2026;
 mf:=public.qa_s28d_ford_document_manifest(pr.model,pr.version,pr.model_year);
 select * into strict snap from public.agent_source_snapshots where source_url=mf->>'htmlUrl' and http_status=200 order by observed_at desc limit 1;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,input,summary,started_at,completed_at)
 values(binding,'SPEC_INTELLIGENCE','COMPLETED','BR','Ford','deterministic','OFFICIAL_SPEC_SOURCE_BINDING','FORD_VERIFIED_DOCUMENT_V1',
 jsonb_build_object('targetProductId',pr.id,'pdfUrl',mf->>'pdfUrl','pdfSha256',mf->>'pdfSha256'),
 jsonb_build_object('sourceQualityGate','FORD_VERIFIED_DOCUMENT_V1','snapshot',jsonb_build_object('productId',pr.id,'mmvId',pr.mmv_id,
 'model',pr.model,'version',pr.version,'modelYear',pr.model_year,'manifest',mf,'htmlSnapshotId',snap.id,
 'htmlSha256',snap.content_sha256,'technicalSha256',mf->>'hash')),now(),now());
 src:=public.s27f_stage_ford_source_validity(pr.id,binding);
 if src->>'classification'<>'APPLICABLE' then raise exception 'QA_SOURCE_CLASSIFICATION_FAILED';end if;
 target:=jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'model',pr.model,'version',pr.version,'modelYear',pr.model_year);
 scope:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE','Ford',target,null);
 wire:=jsonb_build_object('kind','SPEC_SOURCE_FIRST','brand','Ford','market','BR','maximumUsd',0,'maximumProviderCalls',0,
 'target',target,'sourceRunId',binding,'sourceValidityId',src->>'sourceValidityId','extractionRevision','FORD_VERIFIED_DOCUMENT_V1',
 'pdfSha256',mf->>'pdfSha256','technicalSha256',mf->>'hash','rasterClaimsHash',mf->>'hash','manifest',mf)::text;
 entry:=jsonb_build_object('agent','SPEC_INTELLIGENCE','mmvId',pr.mmv_id,'target',target,'wire',wire,
 'hash',encode(sha256(convert_to(wire,'UTF8')),'hex'),'evidenceVersion',scope->>'evidenceVersion');
 v:=public.qa_s28_edit_flight_policy(v,p.actor_id,'S28D rollback: prepare existing deterministic source batch','{"mode":"DISABLED","paused":true,"aiGate":false}');
 v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'agent','SPEC_INTELLIGENCE',true);
 v:=public.qa_s28_authorize_fipe_batch(v,p.actor_id,gen_random_uuid(),jsonb_build_array(entry),'S28D rollback-only Spec integration; no provider');
 select * into strict sj from public.claim_next_agent_job();
 if sj.job_type<>'SPEC_INTELLIGENCE' or sj.brand<>'Ford' or sj.status<>'RUNNING' then raise exception 'QA_WRONG_DISPATCH';end if;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,input,summary,started_at,completed_at)
 values(sj.id,'SPEC_INTELLIGENCE','COMPLETED','BR','Ford','deterministic','OFFICIAL_VERIFIED_SPEC_DOCUMENT','FORD_VERIFIED_DOCUMENT_V1',
 jsonb_build_object('productId',pr.id,'modelYear',pr.model_year,'pdfUrl',mf->>'pdfUrl','pdfSha256',mf->>'pdfSha256'),
 jsonb_build_object('rasterClaims',mf->'claims','claimsHash',mf->>'hash'),now(),now());
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,subject,proposal,payload,requires_review)
 select gen_random_uuid(),sj.id,'UNMATCHED_SPEC',encode(sha256(convert_to(value::text,'UTF8')),'hex'),
 'rollback-spec-'||(value->>'ordinal'),'QA rollback-only Spec','Synthetic integration result, rolled back',
 jsonb_build_object('productId',pr.id,'mmvId',pr.mmv_id,'modelYear',pr.model_year),
 '{"action":"SPEC_AMBIGUOUS"}',jsonb_build_object('sourceOrdinal',value->'ordinal'),true from jsonb_array_elements(mf->'claims');
 result:=public.qa_s28b_reconcile_spec_document(sj.id);
 if result->>'applied'<>'17' or result->>'pending'<>'0' then raise exception 'QA_SPEC_APPLY_FAILED: %',result;end if;
 perform public.qa_s28b_refresh_spec_coverage(pr.id,sj.id);
 update public.agent_jobs set status='COMPLETED',completed_at=now(),run_id=sj.id where id=sj.id;
 perform public.claim_next_agent_job();
 if n<>9 or (select count(*) from public.products)<>products_before+9
  or (select count(*) from public.catalog_mmv_model_years)<>years_before+9
  or (select count(*) from public.agent_reviews)<>reviews_before or (select count(*) from public.agent_jobs)<>jobs_before+1
  or exists(select from public.qa_budget_policy where enabled)
  or (select md5(jsonb_agg(to_jsonb(r) order by id)::text) from public.agent_spend_reservations r)<>reserve_hash
  or (select md5(jsonb_agg(to_jsonb(f) order by id)::text) from public.agent_findings f
    where created_at between '2026-12-13T22:10:15Z' and '2026-12-13T22:14:00Z')<>findings_hash
 then raise exception 'QA_CANONICAL_OR_AUDIT_PROOF_FAILED';end if;
end $$;
select 'QA_SERVICE_ROLE_NINE_MY_AND_SPEC_SOURCE_DISPATCH_APPLY_ZERO_PROVIDER_ROLLBACK_PASS' as result;
rollback;
