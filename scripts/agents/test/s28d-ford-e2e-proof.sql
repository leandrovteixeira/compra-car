-- Synthetic transaction in isolated PostgreSQL only.
begin;
insert into public.profiles(id,status,role) values('10000000-0000-4000-8000-000000000001','active','admin');
insert into public.qa_budget_policy(singleton,enabled) values(true,false);
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,actor_id,profiles,reason)
values('SUPERVISED',false,10,1,.5,1,1,'10000000-0000-4000-8000-000000000001',
'{"agentControls":{"PRODUCT_YEAR":true,"SPEC_INTELLIGENCE":false,"PRICE_INTELLIGENCE":false},"brandControls":{"FORD":{"enabled":true,"mode":"SUPERVISED","agents":{"PRODUCT_YEAR":true,"SPEC_INTELLIGENCE":true}}}}','Synthetic isolated proof');
insert into public.catalog_mmvs(id,market,brand,model,official_version_label,status,identity_key)
values('20000000-0000-4000-8000-000000000002','BR','Ford','Transit Chassi','350E MT','ACTIVE','literal-identity');
insert into public.agent_source_snapshots(id,market,brand,source_url,source_type,http_status,content_sha256)
values('30000000-0000-4000-8000-000000000003','BR','Ford','https://www.ford.com.br/ford-pro/transit-chassi/','MODEL_PAGE',200,repeat('a',64));
insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,started_at,completed_at)
values('40000000-0000-4000-8000-000000000004','BRAND_CONNECTOR','COMPLETED','BR','Ford','classified-sources',
jsonb_build_object('classificationRevision','FORD_LITERAL_IDENTITY_V1','classifiedSources',jsonb_build_array(jsonb_build_object(
'brand','Ford','sourceType','MODEL_PAGE','status','VERIFIED','snapshotId','30000000-0000-4000-8000-000000000003',
'sha256',repeat('a',64),'url','https://www.ford.com.br/ford-pro/transit-chassi/',
'variants',jsonb_build_array(jsonb_build_object('model','Transit Chassi','version','350E MT','modelYear',2026,'yearObservations','[2026]'::jsonb,'evidence','Literal MY2026 Transit Chassi 350E MT'))))), '{}',now(),now());
insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,started_at,completed_at)
values('50000000-0000-4000-8000-000000000005','MMV_DISCOVERY','COMPLETED','BR','Ford','classified-sources',
'{"sourceBrandRunId":"40000000-0000-4000-8000-000000000004","classifiedCandidates":[{"candidate":{"resolvedMmvId":"20000000-0000-4000-8000-000000000002","model":"Transit Chassi","officialVersionLabel":"350E MT","modelYear":2026}}]}','{"canonicalApplied":true}',now(),now()),
('60000000-0000-4000-8000-000000000006','PRODUCT_YEAR','COMPLETED','BR','Ford','reused-evidence','{}','{}',now(),now());
insert into public.agent_jobs(id,job_type,status,market,brand,created_by,run_id,input,claimed_at,completed_at)
values('70000000-0000-4000-8000-000000000007','PRODUCT_YEAR','COMPLETED','BR','Ford','10000000-0000-4000-8000-000000000001',
'60000000-0000-4000-8000-000000000006','{"mmvId":"20000000-0000-4000-8000-000000000002","provider":"reused-evidence","s28Planner":{"evidenceVersion":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}',now(),now());
insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,subject,proposal,payload,requires_review,title)
values('80000000-0000-4000-8000-000000000008','60000000-0000-4000-8000-000000000006','NEW_PRODUCT_YEAR',repeat('f',64),'scoped-year',
'{"brand":"Ford","mmvId":"20000000-0000-4000-8000-000000000002","model":"Transit Chassi","officialVersionLabel":"350E MT","modelYear":2026}',
'{"action":"STAGE_PRODUCT_YEAR","mmvId":"20000000-0000-4000-8000-000000000002","modelYear":2026,"productionYear":null,"status":"ACTIVE"}','{}',true,'Synthetic MY');
insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt)
values(gen_random_uuid(),'80000000-0000-4000-8000-000000000008','MODEL_PAGE','https://www.ford.com.br/ford-pro/transit-chassi/','Literal MY2026 Transit Chassi 350E MT');
-- Dependency outputs are controlled here; full real functions are tested in QA rollback.
create or replace function public.qa_s28b_fipe_proposal(p_mmv uuid) returns jsonb language sql as $f$
select jsonb_build_object('target',jsonb_build_object('mmvId',p_mmv),'evidenceVersion',repeat('a',32),'eligibility','ELIGIBLE') $f$;
create or replace function public.qa_s28b_stage_proposal(p_agent text,p_brand text,p_target jsonb,p_handoff uuid default null)
returns jsonb language sql as $f$ select jsonb_build_object('target',p_target,'brand','FORD','eligibility',true,'evidenceVersion',repeat('a',32)) $f$;
create or replace function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql as $f$ select j.status='RUNNING' and j.brand='Ford' and j.input->>'provider'='source-first' $f$;
insert into public.brand_connector_targets(id,brand,market,enabled) values('90000000-0000-4000-8000-000000000009','Ford','BR',true);
insert into public.brand_connectors(id,target_id,status,allowed_domains) values(gen_random_uuid(),'90000000-0000-4000-8000-000000000009','ACTIVE',array['ford.com.br']);
set local role service_role;
do $$ declare f public.agent_findings; before_hash text; first_time timestamptz; result jsonb; mf jsonb; pr public.products; source jsonb; wire text; v uuid; n int;
begin
 select * into strict f from public.agent_findings where id='80000000-0000-4000-8000-000000000008';
 before_hash:=md5(to_jsonb(f)::text);
 begin perform public.apply_catalog_mmv_model_year(f.id,'10000000-0000-4000-8000-000000000001',f.proposal,'stale');
   raise exception 'STALE_ACCEPTED';exception when others then if SQLERRM<>'PRODUCT_YEAR_AUTOMATIC_SCOPE_DENIED' then raise;end if;end;
 update public.qa_execution_policy_revisions set paused=true;
 begin perform public.apply_catalog_mmv_model_year(f.id,'10000000-0000-4000-8000-000000000001',f.proposal,f.fingerprint);
   raise exception 'PAUSE_BYPASSED';exception when others then if SQLERRM<>'PRODUCT_YEAR_AUTOMATIC_SCOPE_DENIED' then raise;end if;end;
 update public.qa_execution_policy_revisions set paused=false;
 update public.agent_source_snapshots set http_status=404;
 begin perform public.apply_catalog_mmv_model_year(f.id,'10000000-0000-4000-8000-000000000001',f.proposal,f.fingerprint);
   raise exception 'UNPROVEN_ACCEPTED';exception when others then if SQLERRM<>'PRODUCT_YEAR_AUTOMATIC_LITERAL_PROOF_REQUIRED' then raise;end if;end;
 update public.agent_source_snapshots set http_status=200;
 begin
 insert into public.agent_reviews(id,finding_id,decision,reviewed_by) values(gen_random_uuid(),f.id,'REJECT','10000000-0000-4000-8000-000000000001');
 perform public.apply_catalog_mmv_model_year(f.id,'10000000-0000-4000-8000-000000000001',f.proposal,f.fingerprint);
   raise exception 'HUMAN_REJECT_BYPASSED';exception when others then if SQLERRM<>'PRODUCT_YEAR_APPLY_NOT_ALLOWED' then raise;end if;end;
 perform public.apply_catalog_mmv_model_year(f.id,'10000000-0000-4000-8000-000000000001',f.proposal,f.fingerprint);
 select * into strict pr from public.products where mmv_id='20000000-0000-4000-8000-000000000002';
 if pr.model_year<>2026 or pr.production_year is not null or pr.is_public or not pr.is_active then raise exception 'CANONICAL_PRODUCT_INVALID';end if;
 select updated_at into first_time from public.catalog_mmv_model_years where mmv_id=pr.mmv_id;
 perform public.apply_catalog_mmv_model_year(f.id,'10000000-0000-4000-8000-000000000001',f.proposal,f.fingerprint);
 if (select count(*) from public.products)<>1 or (select count(*) from public.catalog_mmv_model_years)<>1
  or (select updated_at from public.catalog_mmv_model_years where mmv_id=pr.mmv_id) is distinct from first_time then raise exception 'NON_IDEMPOTENT_MY';end if;
 if (select md5(to_jsonb(af)::text) from public.agent_findings af where id=f.id)<>before_hash then raise exception 'FINDING_MUTATED';end if;
 mf:=public.qa_s28d_ford_document_manifest(pr.model,pr.version,pr.model_year);
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,input,summary,started_at,completed_at)
 values('a0000000-0000-4000-8000-00000000000a','SPEC_INTELLIGENCE','COMPLETED','BR','Ford','deterministic','OFFICIAL_SPEC_SOURCE_BINDING',
 jsonb_build_object('targetProductId',pr.id,'pdfUrl',mf->>'pdfUrl','pdfSha256',mf->>'pdfSha256'),
 jsonb_build_object('sourceQualityGate','FORD_VERIFIED_DOCUMENT_V1','snapshot',jsonb_build_object('productId',pr.id,'mmvId',pr.mmv_id,
 'model',pr.model,'version',pr.version,'modelYear',pr.model_year,'manifest',mf,'htmlSnapshotId','30000000-0000-4000-8000-000000000003',
 'htmlSha256',repeat('a',64),'technicalSha256',repeat('d',64))),now(),now());
 source:=public.s27f_stage_ford_source_validity(pr.id,'a0000000-0000-4000-8000-00000000000a');
 if source->>'classification'<>'APPLICABLE' or source->>'requiresSourceReview'<>'false' then raise exception 'SOURCE_NOT_CLASSIFIED';end if;
 v:=(source->>'sourceValidityId')::uuid;
 if public.qa_s28b_classify_spec_source(v)->>'status'<>'REUSED_CLASSIFICATION' then raise exception 'SOURCE_NOT_REUSED';end if;
 wire:=jsonb_build_object('kind','SPEC_SOURCE_FIRST','brand','Ford','maximumUsd',0,'maximumProviderCalls',0,'target',
 jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'model',pr.model,'version',pr.version,'modelYear',pr.model_year),
 'extractionRevision','FORD_VERIFIED_DOCUMENT_V1','sourceValidityId',v,'sourceRunId','a0000000-0000-4000-8000-00000000000a',
 'pdfSha256',mf->>'pdfSha256','technicalSha256',repeat('d',64),'rasterClaimsHash',mf->>'hash','manifest',mf)::text;
 result:=jsonb_build_object('agent','SPEC_INTELLIGENCE','mmvId',pr.mmv_id,'target',wire::jsonb->'target','wire',wire,'hash',encode(sha256(convert_to(wire,'UTF8')),'hex'));
 if not public.qa_s28b_spec_source_entry_valid(result,true) then raise exception 'VALID_ENTRY_REJECTED';end if;
 if public.qa_s28b_spec_source_entry_valid(jsonb_set(result,'{hash}','"bad"'),true) then raise exception 'TAMPERED_ENTRY_ACCEPTED';end if;
 insert into public.agent_jobs(id,job_type,status,market,brand,input,created_at,claimed_at)
 values('b0000000-0000-4000-8000-00000000000b','SPEC_INTELLIGENCE','RUNNING','BR','Ford',
 jsonb_build_object('provider','source-first','specSourceValidityId',v,'frozenSpec',jsonb_build_object('wire',wire),
 's28Planner',jsonb_build_object('target',wire::jsonb->'target','evidenceVersion',repeat('a',32))),now(),now());
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,input,summary,started_at,completed_at)
 values('b0000000-0000-4000-8000-00000000000b','SPEC_INTELLIGENCE','COMPLETED','BR','Ford','deterministic',
 'OFFICIAL_VERIFIED_SPEC_DOCUMENT','FORD_VERIFIED_DOCUMENT_V1',jsonb_build_object('productId',pr.id,'pdfUrl',mf->>'pdfUrl','pdfSha256',mf->>'pdfSha256'),
 jsonb_build_object('rasterClaims',mf->'claims','claimsHash',mf->>'hash'),now(),now());
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,payload,proposal,requires_review)
 select gen_random_uuid(),'b0000000-0000-4000-8000-00000000000b','UNMATCHED_SPEC',encode(sha256(convert_to(value::text,'UTF8')),'hex'),
 jsonb_build_object('sourceOrdinal',value->'ordinal'),'{}',true from jsonb_array_elements(mf->'claims');
 insert into public.product_specs(product_id,equipment_id,value,is_present,input_unit)
 select pr.id,id,9999,null,'mm' from public.specs where code='DM_0001';
 result:=public.qa_s28b_reconcile_spec_document('b0000000-0000-4000-8000-00000000000b');
 if result->>'applied'<>'16' or result->>'pending'<>'1' then raise exception 'RECONCILIATION_UNEXPECTED: %',result;end if;
 if (select ps.value from public.product_specs ps join public.specs s on s.id=ps.equipment_id where ps.product_id=pr.id and s.code='DM_0001')<>9999 then raise exception 'EXISTING_VALUE_OVERWRITTEN';end if;
 select count(*) into n from public.agent_spec_observations;
 if public.qa_s28b_reconcile_spec_document('b0000000-0000-4000-8000-00000000000b') is distinct from result
  or (select count(*) from public.agent_spec_observations)<>n then raise exception 'RECONCILIATION_NOT_IDEMPOTENT';end if;
 if exists(select from public.agent_reviews) or exists(select from public.agent_spend_reservations)
  or exists(select from public.qa_budget_policy where enabled) then raise exception 'HUMAN_OR_FINANCIAL_WRITE';end if;
end $$;
select 'PASS immutable findings, literal MY, idempotence, human rejection, pause, source classification, exact spec values, conflict preservation and zero financial writes';
rollback;
