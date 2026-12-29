-- Real QA schema, synthetic snapshots only inside rollback. No jobs or decisions.
begin;
set local statement_timeout='20s';
do $test$
declare pr public.products;m public.catalog_mmvs;base public.agent_source_snapshots;fresh public.agent_source_snapshots;
 content_id uuid:=gen_random_uuid();not_modified_id uuid:=gen_random_uuid();panel jsonb;before_revision text;p public.qa_execution_policy_revisions;
begin
 select * into strict pr from public.products where id=1173;
 select * into strict m from public.catalog_mmvs where id=pr.mmv_id;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict base from public.agent_source_snapshots s where public.qa_s28f_key(s.brand)='GWM'
  and s.http_status=200 and public.qa_commercial_url_allowed('GWM',s.source_url) order by s.observed_at desc limit 1;
 fresh:=jsonb_populate_record(base,jsonb_build_object('id',content_id,'observed_at',now()-interval '1 second','http_status',200,
  'semantic_document',jsonb_build_object('revision','28G.1','text','ROLLBACK_ONLY','fingerprint',repeat('0',64),'vehicles',
   jsonb_build_array(jsonb_build_object('model',m.model,'version',m.official_version_label,'modelYear',pr.model_year,'excerpt','Rollback-only standard equipment')))));
 insert into public.agent_source_snapshots select fresh.*;
 before_revision:=public.qa_runtime_spec_brand_revision(p,'GWM');
 fresh:=jsonb_populate_record(fresh,jsonb_build_object('id',not_modified_id,'observed_at',now(),'http_status',304,
  'content_sha256',repeat('e',64),'semantic_document','{}'::jsonb));
 insert into public.agent_source_snapshots select fresh.*;
 assert public.qa_runtime_spec_brand_revision(p,'GWM')=before_revision,'304_MUST_NOT_CHANGE_EVIDENCE_REVISION';
 panel:=public.qa_runtime_spec_panel(pr);
 assert panel->>'id'=content_id::text,'304_REUSES_LAST_VERIFIED_CONTENT';
 pr.version:='Historical product alias';
 assert public.qa_runtime_spec_panel(pr)->>'id'=content_id::text,'CANONICAL_MMV_LABEL_OWNS_SOURCE_IDENTITY';
 assert public.qa_runtime_spec_target(p,pr)->>'state'<>'IDENTITY_OR_MY_REQUIRED','NO_LITERAL_PRODUCT_ALIAS_GATE';
 update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{vehicles,0,modelYear}',to_jsonb(2025)) where id=content_id;
 assert public.qa_runtime_spec_panel(pr)->>'id' is distinct from content_id::text,'WRONG_MY_REJECTED';
 update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{vehicles,0,modelYear}',to_jsonb(pr.model_year)),observed_at=now()-interval '8 days' where id=content_id;
 assert public.qa_runtime_spec_panel(pr)->>'id' is distinct from content_id::text,'EXPIRED_SPEC_CONTENT_REJECTED';
end $test$;
select 'PASS 304 integrity, stable evidence revision, canonical aliases, wrong MY and expired snapshot; rollback' result;
rollback;
