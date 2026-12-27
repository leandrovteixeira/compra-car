-- QA ONLY. Controlled contract validation, not documentary certification.
-- Reuses actual source references. All decisions, fixtures and links ROLLBACK.
begin;
set local lock_timeout='10s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
create temp table mmv_before as select public.qa_review_archive_snapshot() snapshot;
create temp table mmv_archive_before as select md5(string_agg(to_jsonb(e)::text,'' order by batch_id,entity_kind,entity_id)) checksum from public.qa_review_archive_entries e;
create temp table mmv_receipts(kind text,receipt jsonb);
create function pg_temp.mmv_fixture_finding(pid bigint) returns uuid language plpgsql as $$
declare f public.agent_findings; fid uuid:=gen_random_uuid(); pr public.products;
begin
 select * into f from public.agent_findings where id='43003708-0fac-45e5-8402-6c43d9d916aa';
 select * into pr from public.products where id=pid;
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,payload)
 values(fid,f.run_id,'AMBIGUOUS_MMV',md5(fid::text),'qa-rollback:'||fid::text,'HOMOLOGACAO COM ROLLBACK',
  'Contract validation fixture; not an observed manufacturer claim',true,
  jsonb_build_object('productId',pid::text,'brand',pr.brand,'model',pr.model,'officialVersionLabel',pr.version,'modelYear',pr.model_year),
  '{"reasonCode":"LEGACY_PRODUCT_IDENTITY_GAP","simulation":true}');
 insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,title,excerpt,evidence_fingerprint,metadata,captured_at)
 select gen_random_uuid(),fid,source_type,source_url,source_domain,title,excerpt,evidence_fingerprint,
  jsonb_build_object('simulation',true,'originalEvidenceId',id),captured_at from public.agent_evidence where finding_id=f.id;
 return fid;
end $$;
create function pg_temp.mmv_command(ctx jsonb,action text,mid uuid default null) returns jsonb language sql as $$
 select jsonb_build_object('action',action,'idempotencyKey',gen_random_uuid(),'confirmed',true,'distinctConfirmed',true,'sameProductConfirmed',false,
  'note','HOMOLOGACAO COM ROLLBACK: teste de contrato; nao constitui atestado documental real.',
  'identity',ctx->'currentIdentity','contextToken',ctx->>'contextToken','findingFingerprint',ctx->>'findingFingerprint','mmvId',mid,
  'evidenceIds',jsonb_build_array(ctx#>>'{evidence,0,id}'))
$$;
do $tests$
declare actor uuid; ctx jsonb; search jsonb; cmd jsonb; result jsonb; mid uuid; fid uuid; pid bigint; evt uuid;
 caught boolean; n integer; identity jsonb; before_state jsonb; after_state jsonb;
 policy public.qa_execution_policy_revisions; dependency jsonb;
begin
 select actor_id into actor from public.qa_execution_policy_revisions order by version desc limit 1;
 ctx:=public.qa_mmv_resolution_context('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor);
 if ctx#>>'{currentIdentity,version}'<>'BEV58' or ctx#>>'{agentIdentity,version}'<>'BEV' or ctx->>'staleFinding'<>'true'
 then raise exception 'STALE_FINDING_CONTEXT_NOT_CURRENT';end if;
 search:=public.qa_mmv_resolution_search((ctx->>'findingId')::uuid,null,actor,ctx->'currentIdentity','');
 if search->>'status'<>'NONE' or exists(select from jsonb_array_elements(search->'matches')m where m->>'model'='Ora 03')
 then raise exception 'ORA5_SEARCH_WRONG_MODEL_OR_NONEXISTENT_RESULT';end if;
 cmd:=pg_temp.mmv_command(ctx,'CREATE');
 -- Current product version is checked, not just the immutable finding fingerprint.
 update public.products set version='BEV58 STALE TEST' where id=1173;
 caught:=false;
 begin perform public.qa_mmv_resolution_commit((ctx->>'findingId')::uuid,null,actor,cmd);
 exception when others then if sqlerrm='MMV_REVIEW_STALE' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'STALE_PRODUCT_ACCEPTED';end if;
 update public.products set version='BEV58' where id=1173;
 -- Token also includes the row update version, so refresh after restoration.
 ctx:=public.qa_mmv_resolution_context('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor);
 cmd:=pg_temp.mmv_command(ctx,'CREATE');
 result:=public.qa_mmv_resolution_commit((ctx->>'findingId')::uuid,null,actor,cmd);
 mid:=(result->>'mmvId')::uuid;
 insert into pg_temp.mmv_receipts values('CREATE_CONTROLLED_ROLLBACK',result);
 if (select mmv_id from public.products where id=1173) is distinct from mid or (select count(*) from public.product_specs where product_id=1173)<>151
 then raise exception 'CREATE_LINK_NOT_ATOMIC_OR_SPEC_LOSS';end if;
 if public.qa_review_state('FINDING',(ctx->>'findingId')::uuid)->>'state'<>'RESOLVED' then raise exception 'FINDING_NOT_RESOLVED';end if;
 if public.qa_mmv_resolution_commit((ctx->>'findingId')::uuid,null,actor,cmd)->>'replayed'<>'true' then raise exception 'DOUBLE_SUBMIT_NOT_IDEMPOTENT';end if;
 caught:=false;
 begin perform public.qa_mmv_resolution_commit((ctx->>'findingId')::uuid,null,actor,cmd||jsonb_build_object('note','changed command must conflict with the same key'));
 exception when others then if sqlerrm='MMV_IDEMPOTENCY_CONFLICT' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'IDEMPOTENCY_PAYLOAD_CONFLICT_IGNORED';end if;
 if not exists(select from public.qa_legacy_mmv_dirty_brands where brand='GWM') then raise exception 'PLANNER_NOT_WOKEN';end if;
 if (select count(*) from public.catalog_mmv_model_years where mmv_id=mid)<>0 then raise exception 'MODEL_YEAR_INVENTED';end if;
 -- Exercise the real dependency Planner in this isolated transaction, without provider execution.
 -- Other canonical targets are postponed only inside this rollback to make target selection deterministic.
 select * into policy from public.qa_execution_policy_revisions order by version desc limit 1;
 if exists(select from public.agent_jobs where status='RUNNING') then raise exception 'TEST_REQUIRES_IDLE_QA_WORKER';end if;
 insert into public.qa_legacy_mmv_dependency_checks(mmv_id,next_at,receipt)
 select id,'infinity'::timestamptz,'{}'::jsonb from public.catalog_mmvs where id<>mid
 on conflict(mmv_id) do update set next_at='infinity';
 if not public.qa_legacy_mmv_dependencies_due(policy) then raise exception 'NEW_MMV_DEPENDENCIES_NOT_DUE';end if;
 perform public.qa_legacy_mmv_dependencies(policy);
 select receipt into dependency from public.qa_legacy_mmv_dependency_checks where mmv_id=mid and next_at>now() and attempts=0;
 if dependency is null then raise exception 'PLANNER_DID_NOT_REEVALUATE_NEW_MMV';end if;
 insert into pg_temp.mmv_receipts values('PLANNER_REEVALUATION_CONTROLLED_ROLLBACK',jsonb_build_object(
  'mmvId',mid,'dependencyReceipt',dependency,'FIPE',public.qa_s28b_fipe_proposal(mid),
  'MY',public.qa_s28b_stage_proposal('PRODUCT_YEAR','GWM',jsonb_build_object('mmvId',mid),null),
  'providerCalls',0,'committed',false));
 select event_id into evt from public.qa_mmv_resolution_decisions where id=(result->>'decisionId')::uuid;
 -- A different MY uses exactly the same MMV identity; no MY goes into the key.
 insert into public.products(brand,model,version,model_year,is_active,is_public) values('GWM','Ora 5','BEV 58',2028,true,false) returning id into pid;
 fid:=pg_temp.mmv_fixture_finding(pid);
 ctx:=public.qa_mmv_resolution_context(fid,null,actor);
 identity:=jsonb_set(ctx->'currentIdentity','{version}','"BEV58"');
 search:=public.qa_mmv_resolution_search(fid,null,actor,identity,'no-matching-search-text');
 if search->>'status'<>'EXACT' then raise exception 'SEARCH_FILTER_BYPASSED_EXACT_DEDUPE';end if;
 cmd:=pg_temp.mmv_command(ctx,'CREATE')||jsonb_build_object('identity',identity,'sameProductConfirmed',true);
 caught:=false;
 begin perform public.qa_mmv_resolution_commit(fid,null,actor,cmd);
 exception when others then if sqlerrm='MMV_EXACT_EXISTS' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'DUPLICATE_CREATE_ACCEPTED';end if;
 insert into public.mmv_aliases(market,brand_key,model_key,commercial_powertrain_key,alias,alias_key,canonical_mmv_id,decision_event_id,source_finding_id,source_reference)
 values('BR','gwm','ora 5','','BEV 58','bev 58',mid,evt,fid,'CONTROLLED ROLLBACK: existing-source contract validation');
 search:=public.qa_mmv_resolution_search(fid,null,actor,ctx->'currentIdentity','');
 if search->>'status'<>'ALIAS' then raise exception 'CONFIRMED_ALIAS_NOT_FOUND';end if;
 -- A verified canonical body style cannot be silently replaced by an incompatible one.
 update public.catalog_mmvs set body_style='SUV' where id=mid;
 identity:=jsonb_set(ctx->'currentIdentity','{bodyStyle}','"Sedan"');
 search:=public.qa_mmv_resolution_search(fid,null,actor,identity,'');
 if exists(select from jsonb_array_elements(search->'matches') m where m->>'compatible'='true')
  or search#>>'{matches,0,differences,bodyStyle}'<>'SUV' then raise exception 'BODY_STYLE_CONFLICT_IGNORED';end if;
 caught:=false;
 begin perform public.qa_mmv_resolution_commit(fid,null,actor,pg_temp.mmv_command(ctx,'LINK',mid)||jsonb_build_object('identity',identity));
 exception when others then if sqlerrm='MMV_TARGET_INCOMPATIBLE' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'INCOMPATIBLE_BODY_STYLE_LINKED';end if;
 update public.catalog_mmvs set body_style=null where id=mid;
 result:=public.qa_mmv_resolution_commit(fid,null,actor,pg_temp.mmv_command(ctx,'LINK',mid));
 insert into pg_temp.mmv_receipts values('LINK_ALIAS_OTHER_MY_CONTROLLED_ROLLBACK',result);
 if result->>'mmvId'<>mid::text then raise exception 'MY_DUPLICATED_MMV';end if;
 -- A distinct trim is a possible duplicate, never a directly linkable exact option.
 insert into public.products(brand,model,version,model_year,is_active,is_public) values('GWM','Ora 5','CONTROLLED DISTINCT TRIM',2029,true,false) returning id into pid;
 fid:=pg_temp.mmv_fixture_finding(pid);ctx:=public.qa_mmv_resolution_context(fid,null,actor);
 search:=public.qa_mmv_resolution_search(fid,null,actor,ctx->'currentIdentity','');
 if search->>'status'<>'POSSIBLE_DUPLICATE' or exists(select from jsonb_array_elements(search->'matches')m where m->>'compatible'='true')
 then raise exception 'DISTINCT_TRIM_COLLAPSED';end if;
 cmd:=pg_temp.mmv_command(ctx,'CREATE')||'{"distinctConfirmed":false}';
 caught:=false;
 begin perform public.qa_mmv_resolution_commit(fid,null,actor,cmd);
 exception when others then if sqlerrm='MMV_DISTINCT_CONFIRMATION_REQUIRED' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'DISTINCT_IDENTITY_UNCONFIRMED';end if;
 -- Permissions and official provenance are enforced again in the database.
 caught:=false;
 begin perform public.qa_mmv_resolution_commit(fid,null,'00000000-0000-0000-0000-000000000000',cmd);
 exception when others then if sqlerrm='MMV_OPERATOR_NOT_AUTHORIZED' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'OPERATOR_AUTHORIZATION_BYPASSED';end if;
 cmd:=pg_temp.mmv_command(ctx,'CREATE')||'{"evidenceIds":[],"reference":null}';
 caught:=false;
 begin perform public.qa_mmv_resolution_commit(fid,null,actor,cmd);
 exception when others then if sqlerrm='MMV_OFFICIAL_REFERENCE_REQUIRED' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'NO_EVIDENCE_ACCEPTED';end if;
 -- A later database failure must roll back MMV, decision, event and association together.
 select count(*) into n from public.catalog_mmvs;
 execute 'create function pg_temp.mmv_force_failure() returns trigger language plpgsql as $body$ begin if new.id='||pid||' and new.mmv_id is not null then raise exception ''CONTROLLED_DB_FAILURE'';end if;return new;end $body$';
 execute 'create trigger qa_mmv_test_failure before update on public.products for each row execute function pg_temp.mmv_force_failure()';
 caught:=false;
 begin perform public.qa_mmv_resolution_commit(fid,null,actor,pg_temp.mmv_command(ctx,'CREATE'));
 exception when others then if sqlerrm='CONTROLLED_DB_FAILURE' then caught:=true;else raise;end if;end;
 if not caught or (select count(*) from public.catalog_mmvs)<>n or exists(select from public.qa_mmv_resolution_decisions where finding_id=fid)
 then raise exception 'PARTIAL_WRITE_AFTER_DATABASE_FAILURE';end if;
 execute 'drop trigger qa_mmv_test_failure on public.products';
 select snapshot into before_state from pg_temp.mmv_before;
 after_state:=public.qa_review_archive_snapshot();
 if after_state->'product_specs'<>before_state->'product_specs' or after_state->'product_public_prices'<>before_state->'product_public_prices'
  or after_state->'catalog_mmv_model_years'<>before_state->'catalog_mmv_model_years' or after_state->'catalog_mmv_fipe_mappings'<>before_state->'catalog_mmv_fipe_mappings'
  or after_state->'agent_spend_reservations'<>before_state->'agent_spend_reservations' or after_state->'agent_ai_usage_events'<>before_state->'agent_ai_usage_events'
  or after_state->'qa_execution_policy_revisions'<>before_state->'qa_execution_policy_revisions'
 then raise exception 'PROTECTED_DATA_CHANGED';end if;
 if (select checksum from pg_temp.mmv_archive_before) is distinct from(select md5(string_agg(to_jsonb(e)::text,'' order by batch_id,entity_kind,entity_id)) from public.qa_review_archive_entries e)
 then raise exception 'ARCHIVE_CHANGED';end if;
end $tests$;
select jsonb_build_object('controlledHomologation',true,'committed',false,'evidence','EXISTING REFERENCES; NOT DOCUMENTARY CERTIFICATION',
 'receipts',(select jsonb_agg(jsonb_build_object('kind',kind,'receipt',receipt)) from pg_temp.mmv_receipts),
 'result','PASS: current context, stale guard, create+link, exact/alias dedupe, MY independent, explicit distinct trim, idempotency, permissions, provenance, failure rollback, planner wake, archive and protected data') homologation;
rollback;
