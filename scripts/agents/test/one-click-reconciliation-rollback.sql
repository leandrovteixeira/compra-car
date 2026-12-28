-- AUTOMATED REGRESSION. Run after staged migration within BEGIN; no acceptance claim.
create temp table one_click_before as select public.qa_review_archive_snapshot() snapshot;
create temp table one_click_receipts(kind text,receipt jsonb);
do $test$
declare actor uuid;wid uuid:=gen_random_uuid();ctx jsonb;cmd jsonb;idn jsonb;results jsonb;hit jsonb;receipt jsonb;again jsonb;
 pid bigint;other bigint;mmv uuid;token text;caught boolean;before_reject jsonb;now_snapshot jsonb;before_snapshot jsonb;
 auto_run uuid:=gen_random_uuid();auto_finding uuid:=gen_random_uuid();policy public.qa_execution_policy_revisions;
begin
 select actor_id into actor from public.qa_execution_policy_revisions order by version desc limit 1;
 insert into public.products(brand,model,version,model_year,is_active,is_public) values('GWM','CONTROLLED ONE CLICK','EX',2027,true,false) returning id into pid;
 insert into public.products(brand,model,version,model_year,is_active,is_public) values('GWM','CONTROLLED ONE CLICK','EX',2028,true,false) returning id into other;
 idn:='{"brand":"GWM","model":"CONTROLLED ONE CLICK","version":"EX","powertrain":null,"propulsion":null,"bodyStyle":null}';
 results:=public.qa_reconciliation_catalog_search(idn,'CONTROLLED ONE CLICK');
 select value into hit from jsonb_array_elements(results->'matches') where value->>'id'=public.qa_reconciliation_record_id(pid)::text;
 if hit is null or hit->>'selectionToken' is null then raise exception 'UNLINKED_RECORD_NOT_SELECTABLE';end if;
 insert into public.watcher_candidates(id,identity_key,brand,model_hint,aliases,status)
 values(wid,'watcher-candidate/1:sha256:'||md5(wid::text)||md5(wid::text),'GWM','CONTROLLED ONE CLICK','[]','OBSERVED');
 ctx:=public.qa_mmv_resolution_context(wid,null,actor);
 cmd:=jsonb_build_object('action','LINK','identity',idn,'mmvId',hit->>'id','selectionToken',hit->>'selectionToken',
  'contextToken',ctx->>'contextToken','findingFingerprint',ctx->>'findingFingerprint','idempotencyKey',gen_random_uuid());
 receipt:=public.qa_mmv_resolution_commit(wid,null,actor,cmd);mmv:=(receipt->>'mmvId')::uuid;
 if mmv is null or (select mmv_id from public.products where id=pid) is distinct from mmv
  or (select mmv_id from public.products where id=other) is distinct from mmv then raise exception 'ONE_CLICK_LINK_NOT_ATOMIC';end if;
 if exists(select from public.catalog_mmv_model_years where mmv_id=mmv) then raise exception 'MY_INFERRED';end if;
 if public.qa_mmv_resolution_commit(wid,null,actor,cmd)->>'replayed'<>'true' then raise exception 'REPLAY_FAILED';end if;
 insert into pg_temp.one_click_receipts values('LINK_UNLINKED_AND_SAFE_OTHER_MY',receipt);
 -- CREATE transparently reuses exact MMV; concurrent callers use this same locked command.
 again:=public.qa_canonical_identity_apply(idn,'CREATE',null,actor,'{"origin":"CONTROLLED_ROLLBACK"}',gen_random_uuid());
 if again->>'mmvId'<>mmv::text then raise exception 'CREATE_DUPLICATED_EXACT';end if;
 again:=public.qa_canonical_identity_apply(idn,'LINK',mmv,actor,'{"origin":"CONTROLLED_ROLLBACK"}',gen_random_uuid());
 if again->>'mmvId'<>mmv::text then raise exception 'EXISTING_MMV_NOT_REUSED';end if;
 insert into public.mmv_aliases(market,brand_key,model_key,commercial_powertrain_key,alias,alias_key,canonical_mmv_id,decision_event_id,source_reference)
 select 'BR','gwm','controlled one click','','CONTROLLED_ALIAS','controlled alias',mmv,event_id,'CONTROLLED ROLLBACK ONLY'
 from public.qa_mmv_resolution_decisions where idempotency_key=(cmd->>'idempotencyKey')::uuid;
 results:=public.qa_reconciliation_catalog_search(idn,'CONTROLLED_ALIAS');
 if not exists(select from jsonb_array_elements(results->'matches')x where x->>'id'=mmv::text) then raise exception 'CONFIRMED_ALIAS_MISSING_FROM_SEARCH';end if;
 -- A catalog row cannot relabel a different version/model. A stale row token is rejected.
 caught:=false;
 begin perform public.qa_canonical_identity_apply(idn||'{"version":"OTHER"}','LINK',public.qa_reconciliation_record_id(pid),actor,
  jsonb_build_object('origin','CONTROLLED_ROLLBACK','selectionToken',md5((select to_jsonb(p)::text from public.products p where id=pid))),gen_random_uuid());
 exception when others then if sqlerrm='MMV_TARGET_INCOMPATIBLE' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'DIFFERENT_TRIM_ACCEPTED';end if;
 caught:=false;
 begin perform public.qa_canonical_identity_apply(idn,'LINK',public.qa_reconciliation_record_id(pid),actor,
  '{"origin":"CONTROLLED_ROLLBACK","selectionToken":"old"}',gen_random_uuid());
 exception when others then if sqlerrm='MMV_REVIEW_STALE' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'STALE_TARGET_ACCEPTED';end if;
 wid:=gen_random_uuid();
 insert into public.watcher_candidates(id,identity_key,brand,model_hint,aliases,status)
 values(wid,'watcher-candidate/1:sha256:'||md5(wid::text)||md5(wid::text),'GWM','CONTROLLED REJECT','[]','OBSERVED');
 select to_jsonb(p) into before_reject from public.products p where id=pid;
 ctx:=public.qa_mmv_resolution_context(wid,null,actor);
 perform public.qa_mmv_resolution_commit(wid,null,actor,jsonb_build_object('action','REJECT','identity',ctx->'currentIdentity',
  'contextToken',ctx->>'contextToken','findingFingerprint',ctx->>'findingFingerprint','idempotencyKey',gen_random_uuid()));
 if before_reject is distinct from(select to_jsonb(p) from public.products p where id=pid) then raise exception 'REJECT_MODIFIED_PRODUCT';end if;
 -- Real 1173 data exercised only under rollback, without documentary/operational certification.
 ctx:=public.qa_mmv_resolution_context('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor);
 results:=public.qa_mmv_resolution_search('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor,ctx->'currentIdentity','Ora');
 select value into hit from jsonb_array_elements(results->'matches') where value->>'id'=public.qa_reconciliation_record_id(1173)::text;
 if hit is null then raise exception 'ORA_SEARCH_MISSING_1173';end if;
 -- A rejection remains possible even after clearing all editable identity fields.
 select to_jsonb(p) into before_reject from public.products p where id=1173;
 begin
  perform public.qa_mmv_resolution_commit('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor,
   jsonb_build_object('action','REJECT','identity','{"brand":"","model":"","version":""}'::jsonb,
    'contextToken',ctx->>'contextToken','findingFingerprint',ctx->>'findingFingerprint','idempotencyKey',gen_random_uuid()));
  if before_reject is distinct from(select to_jsonb(p) from public.products p where id=1173) then raise exception 'REJECT_CHANGED_1173';end if;
  raise exception using errcode='P0998',message='ROLLBACK_REJECT_FIXTURE';
 exception when sqlstate 'P0998' then null;
 end;
 caught:=false;
 begin perform public.qa_canonical_identity_apply(ctx->'currentIdentity'||'{"model":"Ora 03"}','LINK',(hit->>'id')::uuid,actor,
  jsonb_build_object('origin','CONTROLLED_ROLLBACK','selectionToken',hit->>'selectionToken'),gen_random_uuid());
 exception when others then if sqlerrm='MMV_TARGET_INCOMPATIBLE' then caught:=true;else raise;end if;end;
 if not caught then raise exception 'ORA03_CONFUSED_WITH_ORA5';end if;
 receipt:=public.qa_mmv_resolution_commit('43003708-0fac-45e5-8402-6c43d9d916aa',null,actor,
  jsonb_build_object('action','LINK','identity',ctx->'currentIdentity','mmvId',hit->>'id','selectionToken',hit->>'selectionToken',
   'contextToken',ctx->>'contextToken','findingFingerprint',ctx->>'findingFingerprint','idempotencyKey',gen_random_uuid()));
 if (select count(*) from public.product_specs where product_id=1173)<>151 or (select model_year from public.products where id=1173)<>2027
  or not exists(select from public.products where id=1173 and mmv_id=(receipt->>'mmvId')::uuid) then raise exception 'ORA_PRESERVATION_FAILED';end if;
 if not exists(select from public.qa_legacy_mmv_dirty_brands where brand='GWM') then raise exception 'PLANNER_NOT_WOKEN';end if;
 insert into pg_temp.one_click_receipts values('ORA_CONTROLLED_ROLLBACK_NOT_OPERATIONAL',receipt);
 -- Sufficient literal official proof traverses the real automatic handler, reusing the MMV.
 select * into policy from public.qa_execution_policy_revisions order by version desc limit 1;
 update public.qa_canonical_run_progress set next_at='infinity';
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,created_by)
 values(auto_run,'MMV_DISCOVERY','COMPLETED','BR','GWM','CONTROLLED_ROLLBACK','CONTROLLED_ROLLBACK','28.IDENTITY',now(),now(),'{}','{}',actor);
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,payload,proposal,confidence)
 values(auto_finding,auto_run,'NEW_VERSION',md5(auto_finding::text),'controlled-automatic:'||auto_finding,
  'CONTROLLED AUTOMATIC REGRESSION','Not operational certification',true,'{"brand":"GWM","model":"CONTROLLED ONE CLICK","officialVersionLabel":"EX"}','{}',
  '{"identities":[{"identityKey":"controlled-ex","brand":"GWM","model":"CONTROLLED ONE CLICK","officialVersionLabel":"EX"}]}',1);
 insert into public.agent_evidence(id,finding_id,source_type,source_url,evidence_fingerprint,excerpt)
 values(gen_random_uuid(),auto_finding,'MODEL_PAGE','https://www.gwmmotors.com.br/controlled-one-click',md5(auto_finding::text),'CONTROLLED ONE CLICK EX');
 perform public.qa_canonical_identity_tick(policy);
 if not exists(select from public.qa_canonical_identity_events where source->>'findingId'=auto_finding::text and mmv_id=mmv and origin='AUTHORIZED_AGENT_PROOF')
  then raise exception 'AUTOMATIC_PROVEN_MATCH_NOT_REUSED';end if;
 insert into pg_temp.one_click_receipts values('AUTOMATIC_PROVEN_REUSE',jsonb_build_object('mmvId',mmv,'providerCalls',0,'committed',false));
 select snapshot into before_snapshot from pg_temp.one_click_before;now_snapshot:=public.qa_review_archive_snapshot();
 if exists(select from jsonb_each(before_snapshot) b where b.key in('product_specs','product_public_prices','catalog_mmv_model_years','catalog_mmv_fipe_mappings','agent_spend_reservations','agent_ai_usage_events','qa_execution_policy_revisions') and b.value is distinct from now_snapshot->b.key)
  then raise exception 'PROTECTED_STATE_CHANGED';end if;
 if has_function_privilege('anon','public.qa_reconciliation_catalog_search(jsonb,text)','execute') then raise exception 'ACL_LEAK';end if;
end $test$;
select jsonb_build_object('result','PASS','kind','AUTOMATED_ROLLBACK_REGRESSION','committed',false,'operationalAcceptance','PENDENTE',
 'receipts',(select jsonb_agg(jsonb_build_object('kind',kind,'receipt',receipt)) from pg_temp.one_click_receipts)) regression;
rollback;
