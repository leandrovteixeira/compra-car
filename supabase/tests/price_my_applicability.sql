-- QA operational regression after the Worker has assessed the existing real finding.
-- All publication, rejection, attestation, tamper and replan effects are ROLLED BACK.
begin;
set local statement_timeout='40s';
set local lock_timeout='3s';
select pg_advisory_xact_lock(9472,1165);
select set_config('request.jwt.claim.sub',(select actor_id::text from public.qa_execution_policy_revisions where version=696),true);
create temp table price_my_fixture as select f.id,f.fingerprint,s.assessment,
 (select count(*) from public.product_public_prices) price_count
 from public.agent_findings f join public.qa_price_my_state s on s.finding_id=f.id
 where f.id='5430b750-8333-45ca-bec9-daf24072a45f';
do $pre$ begin
 assert (select count(*) from price_my_fixture)=1,'REAL_WORKER_ASSESSMENT_REQUIRED';
 assert not exists(select from public.agent_reviews where finding_id='5430b750-8333-45ca-bec9-daf24072a45f' and decision in ('ACCEPT','REJECT')),'UNDECIDED_FIXTURE_REQUIRED';
 assert (select assessment->>'status' from price_my_fixture)='VERIFIED','OFFICIAL_SUPPLEMENTARY_MY_REQUIRED';
end $pre$;
update public.agent_findings set subject=jsonb_set(subject,'{modelYear}','null') where id=(select id from price_my_fixture);
savepoint pending_my;
-- A multi-MY MMV candidate may initially have no selected product. A provisional
-- canonical target scopes investigation only; the official proof selects the product.
update public.agent_findings set subject=(subject-'productId')||jsonb_build_object('candidateProductIds',jsonb_build_array('1165')) where id=(select id from price_my_fixture);
select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment) from price_my_fixture;
do $unbound$ begin
 assert (select subject->>'productId' from public.agent_findings where id=(select id from price_my_fixture))='1165','PROVEN_PRODUCT_BOUND_WITHOUT_NEW_FINDING';
end $unbound$;
rollback to pending_my;
select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment) from price_my_fixture;
do $proof$ begin
 assert public.qa_price_review_contract((select id from price_my_fixture))->>'verified'='true','COMMON_CONTRACT_RECOVERED';
 assert (select subject->>'modelYear' from public.agent_findings where id=(select id from price_my_fixture))='2027','MY2027_PROVEN';
 assert (select fingerprint from public.agent_findings where id=(select id from price_my_fixture))=(select fingerprint from price_my_fixture),'FINDING_FINGERPRINT_PRESERVED';
end $proof$;
select public.s28_decide_price_finding(id,fingerprint,null,'ACCEPT') from price_my_fixture;
do $published$ declare blocked boolean:=false;begin
 assert exists(select from public.product_public_prices where product_id=1165 and status='published' and amount=225000
  and source_snapshot->>'operatorReviewedFindingId'=(select id::text from price_my_fixture) and source_snapshot->>'modelYear'='2027'),'CORRECT_MY_PUBLICATION';
 begin perform public.s28_decide_price_finding(id,fingerprint,null,'ACCEPT') from price_my_fixture;
 exception when raise_exception then blocked:=sqlerrm='S28_PRICE_REVIEW_STALE';end;
 assert blocked,'STALE_DUPLICATE_DECISION_REJECTED';
end $published$;
rollback to pending_my;
-- Missing MY cannot prevent closing an incorrect candidate.
select public.s28_decide_price_finding(id,fingerprint,null,'REJECT') from price_my_fixture;
do $rejected$ begin
 assert exists(select from public.agent_reviews where finding_id=(select id from price_my_fixture) and decision='REJECT'),'PENDING_MY_REJECTION';
 assert (select count(*) from public.product_public_prices)=(select price_count from price_my_fixture),'REJECTION_HAS_NO_PUBLICATION';
end $rejected$;
rollback to pending_my;
-- Exercise the operator branch with a real official base segment and no inferred MY.
select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment||jsonb_build_object('status','NEEDS_CONFIRMATION','reason','OFFICIAL_PRICE_MY_NOT_EXPLICIT','proof',null,'claims','[]'::jsonb)) from price_my_fixture;
select public.qa_confirm_price_my(f.id,f.fingerprint,s.revision,s.input_hash,1165,s.assessment#>>'{base,sourceUrl}',left(s.assessment#>>'{base,commercialTerms}',400))
 from price_my_fixture f join public.qa_price_my_state s on s.finding_id=f.id;
do $attested$ begin
 assert public.qa_price_review_contract((select id from price_my_fixture))->>'verified'='true','SIGNED_APPLICABILITY_VALID';
 assert (select count(*) from public.product_public_prices)=(select price_count from price_my_fixture),'CONFIRMATION_NEVER_PUBLISHES';
end $attested$;
select public.s28_decide_price_finding(id,fingerprint,null,'ACCEPT') from price_my_fixture;
rollback to pending_my;
-- Explicit contradictory evidence cannot be overridden by confirming a checkbox.
select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment||jsonb_build_object('status','CONTRADICTORY_SOURCE','reason','CONTRADICTORY_OFFICIAL_PRICE_FOR_MY','proof',null)) from price_my_fixture;
do $conflict$ declare blocked boolean:=false;f record;s public.qa_price_my_state;begin
 select * into f from price_my_fixture;select * into s from public.qa_price_my_state where finding_id=f.id;
 begin perform public.qa_confirm_price_my(f.id,f.fingerprint,s.revision,s.input_hash,1165,s.assessment#>>'{base,sourceUrl}',left(s.assessment#>>'{base,commercialTerms}',400));
 exception when raise_exception then blocked:=sqlerrm='S28_PRICE_APPLICABILITY_BLOCKED';end;
 assert blocked,'CONTRADICTORY_SOURCE_CANNOT_BE_ATTESTED';
end $conflict$;
rollback to pending_my;
select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment) from price_my_fixture;
update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{commercial,fullText}',to_jsonb((semantic_document#>>'{commercial,fullText}')||' ALTERED'))
 where id::text=(select assessment#>>'{proof,snapshotId}' from price_my_fixture);
do $tampered$ begin
 assert public.qa_price_review_contract((select id from price_my_fixture))->>'verified' is distinct from 'true','SNAPSHOT_TAMPER_INVALIDATES_PROOF';
end $tampered$;
rollback to pending_my;
select 'PASS real H6 supplementary MY, normal publication, rejection without MY, operator confirmation, conflicting/stale decisions and snapshot integrity; all effects rolled back' result;
rollback;
