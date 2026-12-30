begin;
set local statement_timeout='20s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$
declare a jsonb;b jsonb;c jsonb;models bigint;mmvs bigint;products bigint;prices bigint;policy text;actor uuid;command uuid:=gen_random_uuid();identity jsonb;
begin
 select count(*) into models from public.catalog_models;
 select count(*) into mmvs from public.catalog_mmvs;
 select count(*) into products from public.products;
 select count(*) into prices from public.product_public_prices;
 select md5(to_jsonb(p)::text),actor_id into policy,actor from public.qa_execution_policy_revisions p order by version desc limit 1;
 a:=public.qa_watcher_recover_candidates();b:=public.qa_watcher_recover_candidates();
 if (b->>'candidatesCreated')::integer<>0 or (b->>'evidenceAttached')::integer<>0 then raise exception 'WATCHER_RECOVERY_NOT_IDEMPOTENT';end if;
 if (select count(*) from public.catalog_models)<>models or (select count(*) from public.catalog_mmvs)<>mmvs then raise exception 'WATCHER_CREATED_CANONICAL_IDENTITY';end if;
 c:=public.qa_watcher_schedule_tick();
 if not public.qa_s28_read_agent_control('WATCHER') and (c->>'status'<>'BLOCKED_AGENT_DISABLED' or (c->>'inserted')::int<>0) then raise exception 'WATCHER_DISABLED_CONTROL_BYPASSED';end if;
 identity:=jsonb_build_object('brand','GWM','model','QA INCREMENTAL ROLLBACK FIXTURE','version','','powertrain',null,'propulsion',null,'bodyStyle',null);
 a:=public.qa_register_incremental_identity(identity,actor,command);
 b:=public.qa_register_incremental_identity(identity,actor,command);
 if a->>'identityLevel'<>'MM' or a->>'mmvId' is not null or b->>'replayed'<>'true' then raise exception 'INCREMENTAL_MM_CONTRACT_FAILED';end if;
 identity:=identity||'{"version":"TEST HEV"}';
 a:=public.qa_register_incremental_identity(identity,actor,gen_random_uuid());
 b:=public.qa_register_incremental_identity(identity,actor,gen_random_uuid());
 if a->>'identityLevel'<>'MMV' or a->>'mmvId' is null or a->>'mmvId' is distinct from b->>'mmvId' then raise exception 'INCREMENTAL_MMV_DEDUPE_FAILED';end if;
 if not exists(select from public.qa_legacy_mmv_dirty_brands where brand='GWM') then raise exception 'INCREMENTAL_REPLAN_NOT_REQUESTED';end if;
 if (select count(*) from public.products)<>products or (select count(*) from public.product_public_prices)<>prices then raise exception 'UNREQUESTED_PRODUCT_OR_PRICE';end if;
 command:=gen_random_uuid();
 identity:=identity||'{"modelYear":2027,"isActive":false,"isPublic":false}';
 a:=public.qa_canonical_product_save(null,actor,identity,'',command,true,null);
 b:=public.qa_canonical_product_save(null,actor,identity,'',command,true,null);
 if a->>'status'<>'created' or b->>'replayed'<>'true' then raise exception 'INCREMENTAL_PRODUCT_REPLAY_FAILED';end if;
 if not exists(select from public.products where id=(a->>'productId')::bigint and mmv_id=(a->>'mmvId')::uuid and model_year=2027 and not is_active and not is_public) then raise exception 'INCREMENTAL_PRODUCT_PRIVACY_FAILED';end if;
 c:=public.qa_canonical_product_save(null,actor,identity,'',gen_random_uuid(),true,null);
 if c->>'status'<>'duplicate' or (select count(*) from public.products)<>products+1 then raise exception 'INCREMENTAL_PRODUCT_DEDUPE_FAILED';end if;
 if (select count(*) from public.product_public_prices)<>prices then raise exception 'PRICE_CHANGED';end if;
 if policy<>(select md5(to_jsonb(p)::text) from public.qa_execution_policy_revisions p order by version desc limit 1) then raise exception 'POLICY_CHANGED';end if;
 if has_function_privilege('service_role','public.qa_canonical_identity_apply(jsonb,text,uuid,uuid,jsonb,uuid)','execute')
 or has_function_privilege('authenticated','public.qa_register_incremental_identity(jsonb,uuid,uuid)','execute')
 or not has_function_privilege('service_role','public.qa_register_incremental_identity(jsonb,uuid,uuid)','execute')
 then raise exception 'INCREMENTAL_ACL_REGRESSION';end if;
end $test$;
rollback;
