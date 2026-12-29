-- QA-only real-case regression. All decisions and associations are rolled back.
begin;
set local lock_timeout='5s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
create temp table mmv_choice_before as
 select p.id,to_jsonb(p) row_before from public.products p where p.id in(1087,1123);
create temp table mmv_choice_receipts(result jsonb);
do $$
declare actor uuid;ctx jsonb;search jsonb;choice jsonb;cmd jsonb;receipt jsonb;again jsonb;mid uuid;caught boolean:=false;
begin
 assert exists(select from public.qa_execution_policy_revisions where version=696),'QA_POLICY_REQUIRED';
 select actor_id into actor from public.qa_execution_policy_revisions order by version desc limit 1;
 assert (select count(*) from public.products where id in(1087,1123) and mmv_id is null)=2,'CASE_ALREADY_CANONICALIZED';
 ctx:=public.qa_mmv_resolution_context('b2a63137-8bac-4274-9582-0be5d16bce7a',null,actor);
 assert ctx#>>'{product,id}'='1123' and ctx#>>'{product,modelYear}'='2027','REVIEW_PRODUCT_CHANGED';
 search:=public.qa_mmv_resolution_search('b2a63137-8bac-4274-9582-0be5d16bce7a',null,actor,ctx->'currentIdentity','Ora 03 EV58');
 assert jsonb_array_length(search->'matches')=2,'EXPECTED_TWO_MY_SOURCE_ROWS';
 select value into strict choice from jsonb_array_elements(search->'matches')
  where value->>'id'=public.qa_reconciliation_record_id(1087)::text;
 assert choice->>'kind'='CATALOG_RECORD' and choice->>'modelYear'='2026','EXPECTED_LEGACY_MY2026_CHOICE';
 cmd:=jsonb_build_object('action','LINK','identity',ctx->'currentIdentity','mmvId',choice->>'id',
  'selectionToken',choice->>'selectionToken','contextToken',ctx->>'contextToken',
  'findingFingerprint',ctx->>'findingFingerprint','idempotencyKey',gen_random_uuid(),
  'confirmed',true,'distinctConfirmed',true,'sameProductConfirmed',true,'evidenceIds','[]'::jsonb,
  'reference',null,'note','AUTOMATED QA ROLLBACK REGRESSION; no operator decision committed');
 receipt:=public.qa_mmv_resolution_commit('b2a63137-8bac-4274-9582-0be5d16bce7a',null,actor,cmd);
 mid:=(receipt->>'mmvId')::uuid;
 assert mid is not null,'CANONICALIZATION_FAILED';
 assert (select count(*) from public.products where id in(1087,1123) and mmv_id=mid)=2,'MY_ASSOCIATION_LOST';
 assert not exists(select from pg_temp.mmv_choice_before b join public.products p on p.id=b.id
  where (b.row_before-'mmv_id'-'updated_at') is distinct from (to_jsonb(p)-'mmv_id'-'updated_at')),'PRODUCT_OR_MY_CHANGED';
 assert (select model_year from public.products where id=1123)=2027,'SOURCE_MY_REPLACED_REVIEW_MY';
 assert not exists(select from public.catalog_mmv_model_years where mmv_id=mid),'MY_INFERRED_FROM_SELECTION';
 assert (select count(*) from public.catalog_mmvs where brand='GWM' and model='Ora 03' and official_version_label='EV58')=1,'MMV_CREATED_PER_MY';
 again:=public.qa_mmv_resolution_commit('b2a63137-8bac-4274-9582-0be5d16bce7a',null,actor,cmd);
 assert again->>'replayed'='true' and again->>'mmvId'=mid::text,'IDEMPOTENCY_FAILED';
 again:=public.qa_canonical_identity_apply(ctx->'currentIdentity','CREATE',null,actor,
  '{"origin":"AUTOMATED_QA_ROLLBACK"}',gen_random_uuid());
 assert again->>'mmvId'=mid::text,'DEDUPE_FAILED';
 begin
  perform public.qa_canonical_identity_apply(ctx->'currentIdentity','LINK',(choice->>'id')::uuid,actor,
   jsonb_build_object('origin','AUTOMATED_QA_ROLLBACK','selectionToken',choice->>'selectionToken'),gen_random_uuid());
 exception when others then
  if sqlerrm='MMV_REVIEW_STALE' then caught:=true;else raise;end if;
 end;
 assert caught,'STALE_PRODUCT_TOKEN_ACCEPTED';
 insert into pg_temp.mmv_choice_receipts values(jsonb_build_object('result','PASS','rolledBack',true,
  'sourceProductId',1087,'sourceModelYear',2026,'reviewProductId',1123,'reviewModelYear',2027,
  'oneCommercialIdentity',true,'preservedProductIds',jsonb_build_array(1087,1123),
  'sameMmvAcrossYears',true,'idempotencyVerified',true,'staleTokenRejected',true));
end $$;
select result as regression from pg_temp.mmv_choice_receipts;
rollback;
