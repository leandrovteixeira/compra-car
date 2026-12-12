-- Independent reviews: a synthetic pending Price finding never becomes an identity gate.
-- No review decisions, no source approval and no provider invocation.
begin;
do $test$
declare run_id uuid:=gen_random_uuid(); pr public.products; target jsonb; result jsonb;
begin
  select * into pr from public.products where id=1240;
  target:=jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'modelYear',2027,'model',pr.model,'version',pr.version);
  insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,config_snapshot)
  values(run_id,'PRICE_INTELLIGENCE','COMPLETED','BR','Jeep','fixture','ROLLBACK_REVIEW_ISOLATION','TEST',now(),now(),'{}','{}','{}');
  insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,proposal,payload)
  values(gen_random_uuid(),run_id,'NEW_PRICE',encode(sha256(convert_to(run_id::text,'UTF8')),'hex'),pr.id::text,
    'Synthetic rollback Price review','No canonical mutation',true,target,'{}','{"qaFixture":true}');
  result:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',pr.brand,target,null);
  if result->>'reason' not in ('SPEC_SOURCE_NOT_APPLICABLE','SPEC_PAID_AUTHORIZATION_REQUIRED')
  then raise exception 'TEST_PRICE_REVIEW_BLOCKED_SPEC_IDENTITY';end if;
end $test$;
select 'PENDING_PRICE_REVIEW_DOES_NOT_BLOCK_INDEPENDENT_SPEC_SOURCE' as result;
rollback;
