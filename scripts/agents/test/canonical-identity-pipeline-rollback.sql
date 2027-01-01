-- AUTOMATED DATABASE REGRESSION ONLY. No operational or visual acceptance.
-- Run after the staged migration inside BEGIN. Every fixture/decision/job ROLLBACK.
create temp table identity_before as select public.qa_review_archive_snapshot() snapshot;
create temp table identity_receipts(stage text,receipt jsonb);
create function pg_temp.identity_command(ctx jsonb,action text,identity jsonb default null,target uuid default null) returns jsonb language sql as $$
 select jsonb_build_object('action',action,'identity',coalesce(identity,ctx->'currentIdentity'),'mmvId',target,
  'contextToken',ctx->>'contextToken','findingFingerprint',ctx->>'findingFingerprint','idempotencyKey',gen_random_uuid())
$$;
do $regression$
declare actor uuid;wid uuid:=gen_random_uuid();wid2 uuid:=gen_random_uuid();ctx jsonb;cmd jsonb;receipt jsonb;identity jsonb;
 parent_id uuid;mid uuid;result jsonb;pid bigint;token text;caught boolean;before_count integer;
 p public.qa_execution_policy_revisions;counts jsonb;alias_event uuid;attempt uuid;cached_model public.catalog_models;snapshot_id uuid;variant_finding uuid:=gen_random_uuid();
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;actor:=p.actor_id;
 select count(*) into before_count from public.products;
 insert into public.watcher_candidates(id,identity_key,brand,model_hint,aliases,status)
 values(wid,'watcher-candidate/1:sha256:'||md5(wid::text)||md5(wid::text),'GWM','CONTROLLED IDENTITY MODEL','[]','OBSERVED');
 ctx:=public.qa_mmv_resolution_context(wid,null,actor);
 if ctx->>'identityLevel'<>'MM' or ctx#>>'{currentIdentity,version}'<>'' then raise exception 'MM_WITHOUT_VERSION_NOT_SUPPORTED';end if;
 receipt:=public.qa_mmv_resolution_commit(wid,null,actor,pg_temp.identity_command(ctx,'CREATE'));
 parent_id:=(receipt->>'modelId')::uuid;
 if parent_id is null or receipt->>'mmvId' is not null or (select count(*) from public.products)<>before_count then raise exception 'MM_CREATED_FAKE_VERSION_OR_PRODUCT';end if;
 if (select status from public.watcher_candidates where id=wid)<>'EXPECTED_BR' then raise exception 'WATCHER_NOT_RESOLVED';end if;
 insert into pg_temp.identity_receipts values('A_MM_BEFORE_VERSION',receipt);
 ctx:=public.qa_mmv_resolution_context(parent_id,null,actor);
 identity:=ctx->'currentIdentity'||'{"version":"CONTROLLED TRIM","propulsion":"BEV"}';
 cmd:=pg_temp.identity_command(ctx,'CREATE',identity);
 receipt:=public.qa_mmv_resolution_commit(parent_id,null,actor,cmd);mid:=(receipt->>'mmvId')::uuid;
 if (select model_id from public.catalog_mmvs where id=mid) is distinct from parent_id then raise exception 'MMV_LOST_PARENT_MM';end if;
 if exists(select from public.catalog_mmv_model_years where mmv_id=mid) or exists(select from public.products where mmv_id=mid) then raise exception 'MY_OR_PRODUCT_FABRICATED';end if;
 if public.qa_mmv_resolution_commit(parent_id,null,actor,cmd)->>'replayed'<>'true' then raise exception 'REPLAY_NOT_IDEMPOTENT';end if;
 insert into pg_temp.identity_receipts values('B_MMV_LATER',receipt);
 receipt:=public.qa_canonical_product_save(null,actor,jsonb_build_object('brand','GWM','model','CONTROLLED IDENTITY MODEL','version','CONTROLLED TRIM','modelYear',2027,'isActive',true,'isPublic',false),'',gen_random_uuid(),false,mid);
 pid:=(receipt->>'productId')::bigint;
 if (select mmv_id from public.products where id=pid) is distinct from mid then raise exception 'ADMIN_NOT_CANONICAL';end if;
 receipt:=public.qa_canonical_product_save(null,actor,jsonb_build_object('brand','GWM','model','CONTROLLED IDENTITY MODEL','version','CONTROLLED TRIM','modelYear',2028,'isActive',true,'isPublic',false),'',gen_random_uuid(),false,null);
 if receipt->>'mmvId'<>mid::text then raise exception 'MY_DUPLICATED_MMV';end if;
 insert into pg_temp.identity_receipts values('C_ADMIN_SAME_MMV_OTHER_MY',receipt);
 select event_id into alias_event from public.qa_mmv_resolution_decisions where mmv_id=mid limit 1;
 insert into public.mmv_aliases(market,brand_key,model_key,commercial_powertrain_key,alias,alias_key,canonical_mmv_id,decision_event_id,source_reference)
 values('BR','gwm','controlled identity model','','CONTROLLED ALIAS','controlled alias',mid,alias_event,'CONTROLLED ROLLBACK ONLY');
 result:=public.qa_canonical_identity_search(identity||'{"version":"CONTROLLED ALIAS"}','');
 if result->>'status'<>'ALIAS' then raise exception 'CONFIRMED_ALIAS_NOT_REUSED';end if;
 result:=public.qa_canonical_identity_search(identity,'no-matching-query');
 if result->>'status'<>'EXACT' then raise exception 'QUERY_BYPASSED_DEDUPE';end if;
 result:=public.qa_canonical_identity_search(identity||'{"version":"OTHER TRIM"}','');
 if result->>'status'<>'POSSIBLE_DUPLICATE' or exists(select from jsonb_array_elements(result->'matches')m where m->>'compatible'='true') then raise exception 'TRIMS_COLLAPSED';end if;
 token:=public.qa_canonical_product_context(pid,actor)->>'contextToken';
 receipt:=public.qa_canonical_product_save(pid,actor,jsonb_build_object('brand','GWM','model','CONTROLLED IDENTITY MODEL','version','OTHER TRIM','modelYear',2027,'isActive',true,'isPublic',false),token,gen_random_uuid(),true,null);
 if receipt->>'mmvId'=mid::text or (select official_version_label from public.catalog_mmvs where id=mid)<>'CONTROLLED TRIM'
  or not exists(select from public.products where mmv_id=mid and model_year=2028) then raise exception 'EDIT_MUTATED_SHARED_MMV';end if;
 caught:=false;
 begin perform public.qa_canonical_product_save(pid,actor,jsonb_build_object('brand','GWM','model','CONTROLLED IDENTITY MODEL','version','OTHER TRIM','modelYear',2027,'isActive',true,'isPublic',false),token,gen_random_uuid(),true,null);
 exception when others then if sqlerrm='MMV_REVIEW_STALE' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'STALE_ADMIN_CONTEXT_ACCEPTED';end if;
 -- Forced failure after canonical creation must roll back both event and target identity.
 select count(*) into before_count from public.catalog_mmvs;attempt:=gen_random_uuid();
 execute 'create function pg_temp.identity_force_failure() returns trigger language plpgsql as $fn$ begin if new.id='||pid||' then raise exception ''CONTROLLED_STORAGE_FAILURE'';end if;return new;end $fn$';
 execute 'create trigger identity_controlled_failure before update on public.products for each row execute function pg_temp.identity_force_failure()';
 caught:=false;token:=public.qa_canonical_product_context(pid,actor)->>'contextToken';
 begin perform public.qa_canonical_product_save(pid,actor,jsonb_build_object('brand','GWM','model','CONTROLLED IDENTITY MODEL','version','FAILURE TRIM','modelYear',2027,'isActive',true,'isPublic',false),token,attempt,true,null);
 exception when others then if sqlerrm='CONTROLLED_STORAGE_FAILURE' then caught:=true;else raise;end if;end;
 execute 'drop trigger identity_controlled_failure on public.products';
 if not caught or (select count(*) from public.catalog_mmvs)<>before_count or exists(select from public.qa_canonical_identity_events where command_id=attempt) then raise exception 'PARTIAL_WRITE_ON_FAILURE';end if;
 insert into public.watcher_candidates(id,identity_key,brand,model_hint,aliases,status)
 values(wid2,'watcher-candidate/1:sha256:'||md5(wid2::text)||md5(wid2::text),'GWM','CONTROLLED REJECTED MODEL','[]','OBSERVED');
 ctx:=public.qa_mmv_resolution_context(wid2,null,actor);cmd:=pg_temp.identity_command(ctx,'REJECT');
 receipt:=public.qa_mmv_resolution_commit(wid2,null,actor,cmd);
 update public.watcher_candidates set status='OBSERVED',version=version+1 where id=wid2;
 if (select status from public.watcher_candidates where id=wid2)<>'DISMISSED' or exists(select from public.catalog_models where model='CONTROLLED REJECTED MODEL') then raise exception 'REJECT_REOPENED_OR_CREATED_MODEL';end if;
 insert into pg_temp.identity_receipts values('C_REJECT_WITHOUT_DELETE',receipt);
 -- Grouped observations resolve each version independently, including a corrected label.
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,payload)
 select variant_finding,run_id,'NEW_MODEL',md5(variant_finding::text),'controlled-variants:'||variant_finding,'CONTROLLED VARIANT REGRESSION','Not documentary evidence',true,
  '{"brand":"GWM","model":"CONTROLLED VARIANT MODEL"}',
  '{"resolvedVariants":[{"brand":"GWM","model":"CONTROLLED VARIANT MODEL","officialVersionLabel":"ONE"},{"brand":"GWM","model":"CONTROLLED VARIANT MODEL","officialVersionLabel":"TWO"}]}'
 from public.agent_findings where id='43003708-0fac-45e5-8402-6c43d9d916aa';
 ctx:=public.qa_mmv_resolution_context(variant_finding,null,actor);
 if ctx#>>'{currentIdentity,version}'<>'ONE' then raise exception 'GROUPED_VERSION_NOT_PREFILLED';end if;
 perform public.qa_mmv_resolution_commit(variant_finding,'resolved-variant:0',actor,pg_temp.identity_command(ctx,'REJECT'));
 if public.qa_review_state('FINDING',variant_finding)->>'state'<>'ACTIVE' then raise exception 'GROUP_RESOLVED_PREMATURELY';end if;
 ctx:=public.qa_mmv_resolution_context(variant_finding,'resolved-variant:1',actor);
 receipt:=public.qa_mmv_resolution_commit(variant_finding,'resolved-variant:1',actor,pg_temp.identity_command(ctx,'CREATE',ctx->'currentIdentity'||'{"version":"TWO CORRECTED"}'));
 if public.qa_review_state('FINDING',variant_finding)->>'state'<>'RESOLVED' then raise exception 'GROUP_NOT_RESOLVED_AFTER_ALL_DECISIONS';end if;
 insert into pg_temp.identity_receipts values('C_GROUPED_VERSIONS',receipt);
 ctx:=public.qa_mmv_resolution_context('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor);
 if ctx#>>'{currentIdentity,version}'<>'BEV58' or ctx#>>'{agentIdentity,version}'<>'BEV' then raise exception 'ORA_CONTEXT_FROZEN';end if;
 result:=public.qa_canonical_identity_search(ctx->'currentIdentity','');
 if exists(select from jsonb_array_elements(result->'matches')m where m->>'model'='Ora 03') then raise exception 'WRONG_MODEL_SUGGESTED';end if;
 if result#>>'{productContexts,0,kind}'<>'PRODUCT_CONTEXT' or result#>>'{productContexts,0,canonical}'<>'false' then raise exception 'PRODUCT_MISREPRESENTED_AS_CANONICAL';end if;
 cmd:=pg_temp.identity_command(ctx,'CREATE');
 receipt:=public.qa_mmv_resolution_commit('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor,cmd);
 if (select count(*) from public.product_specs where product_id=1173)<>151 or (select model_year from public.products where id=1173)<>2027 then raise exception 'ORA_DATA_CHANGED';end if;
 if public.qa_review_state('FINDING','43003708-0fac-45e5-8402-6c43d9d916aa')->>'state'<>'RESOLVED' then raise exception 'REVIEW_NOT_RESOLVED';end if;
 if not exists(select from public.qa_legacy_mmv_dirty_brands where brand='GWM') then raise exception 'PLANNER_NOT_WOKEN';end if;
 insert into pg_temp.identity_receipts values('D_ORA_CONTROLLED_NOT_DOCUMENTARY_PROOF',receipt);
 -- A canonical gap can be reevaluated from an unchanged semantic source document.
 cached_model:=public.qa_canonical_model_ensure('GWM','CONTROLLED CACHED MODEL','{"origin":"TEST_ONLY"}',actor);
 insert into public.qa_canonical_model_checks(model_id,next_at) select id,'infinity'::timestamptz from public.catalog_models where id<>cached_model.id
 on conflict(model_id) do update set next_at='infinity';
 update public.qa_s28e_windows set scanned_at=now(),next_at=now()+interval '6 hours' where agent='MMV_DISCOVERY' and brand='GWM';
 insert into public.agent_source_snapshots(market,brand,source_url,source_type,http_status,content_sha256,semantic_document)
 values('BR','GWM','https://www.gwmmotors.com.br/qa/controlled-cached-model','MODEL_PAGE',200,repeat('a',64),
  jsonb_build_object('revision','28G.1','text','CONTROLLED CACHED MODEL TEST TRIM','fingerprint',repeat('b',64),'vehicles',jsonb_build_array(
   jsonb_build_object('model','CONTROLLED CACHED MODEL','version','TEST TRIM','modelYear',null,'locator','schema.org/Vehicle','excerpt','CONTROLLED CACHED MODEL TEST TRIM')))) returning id into snapshot_id;
 perform public.qa_canonical_cached_gaps(p);
 if not exists(select from public.catalog_mmvs where model_id=cached_model.id and official_version_label='TEST TRIM')
  or not exists(select from public.qa_canonical_model_checks where model_id=cached_model.id and status='APPLIED') then raise exception 'UNCHANGED_SOURCE_GAP_NOT_APPLIED';end if;
 if exists(select from public.products pr join public.catalog_mmvs m on m.id=pr.mmv_id where m.model_id=cached_model.id) then raise exception 'CACHED_SOURCE_FABRICATED_PRODUCT';end if;
 insert into pg_temp.identity_receipts select 'E_CACHED_GAP_PLANNER',c.receipt from public.qa_canonical_model_checks c where c.model_id=cached_model.id;
 caught:=false;
 begin perform public.qa_canonical_product_context(1173,'00000000-0000-0000-0000-000000000000');
 exception when others then if sqlerrm='MMV_OPERATOR_NOT_AUTHORIZED' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'ACTOR_BYPASSED';end if;
 if has_function_privilege('anon','public.qa_canonical_identity_search(jsonb,text)','execute')
  or has_function_privilege('authenticated','public.qa_canonical_product_save(bigint,uuid,jsonb,text,uuid,boolean,uuid)','execute')
 then raise exception 'PUBLIC_PRIVILEGE_LEAK';end if;
 select snapshot into counts from pg_temp.identity_before;result:=public.qa_review_archive_snapshot();
 if result->'product_specs' is distinct from counts->'product_specs' or result->'product_public_prices' is distinct from counts->'product_public_prices'
  or result->'catalog_mmv_model_years' is distinct from counts->'catalog_mmv_model_years' or result->'catalog_mmv_fipe_mappings' is distinct from counts->'catalog_mmv_fipe_mappings'
  or result->'agent_spend_reservations' is distinct from counts->'agent_spend_reservations' or result->'agent_ai_usage_events' is distinct from counts->'agent_ai_usage_events'
  or result->'qa_execution_policy_revisions' is distinct from counts->'qa_execution_policy_revisions'
 then raise exception 'PROTECTED_DATA_MODIFIED';end if;
end $regression$;
do $approved_regression$
declare aid uuid;fid uuid:=gen_random_uuid();proposed jsonb;got uuid;rid uuid:=gen_random_uuid();
begin
 select actor_id into aid from public.qa_execution_policy_revisions order by version desc limit 1;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,created_by)
 values(rid,'MMV_DISCOVERY','COMPLETED','BR','GWM','controlled-test','CONTROLLED_ROLLBACK','28.IDENTITY',now(),now(),'{}','{}',aid);
 proposed:=jsonb_build_object('action','STAGE_MMV_IDENTITIES','market','BR','identities',jsonb_build_array(jsonb_build_object('identityKey','controlled-api:'||fid,'brand','GWM','model','CONTROLLED APPROVED API','officialVersionLabel','TEST ONLY')));
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,payload,proposal)
 select fid,rid,'NEW_VERSION',md5(fid::text),'controlled-api:'||fid,'CONTROLLED API TEST','Not documentary proof',true,'{"brand":"GWM","model":"CONTROLLED APPROVED API"}','{"reasonCode":"NEW_COMMERCIAL_VARIANT"}',proposed
 from public.agent_findings where id='43003708-0fac-45e5-8402-6c43d9d916aa';
 insert into public.agent_reviews(finding_id,decision,reviewed_by,note) values(fid,'ACCEPT',aid,'CONTROLLED ROLLBACK ONLY');
 perform set_config('role','service_role',true);
 select id into got from public.apply_catalog_mmvs(fid,aid,proposed,md5(fid::text));
 perform set_config('role','postgres',true);
 if got is null or not exists(select from public.qa_canonical_identity_events where mmv_id=got and origin='AUTHORIZED_AGENT_APPLY') then raise exception 'APPROVED_API_NOT_SHARED';end if;
 insert into pg_temp.identity_receipts values('B_APPROVED_SERVICE_ROLE_API',jsonb_build_object('mmvId',got,'role','service_role'));
end $approved_regression$;
select jsonb_build_object('kind','AUTOMATED_DATABASE_REGRESSION','committed',false,'visualEvidence',false,'operationalAcceptance','PENDENTE',
 'receipts',(select jsonb_agg(jsonb_build_object('stage',stage,'receipt',receipt)) from pg_temp.identity_receipts),'result','PASS') regression;
rollback;
