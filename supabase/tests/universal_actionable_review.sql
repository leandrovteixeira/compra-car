-- QA regression. Every mutation and decision in this file is rolled back.
begin;
set local statement_timeout='40s';
set local lock_timeout='3s';
-- Use the existing Planner lock ordering while rolled-back fixtures fire replan triggers.
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
select set_config('request.jwt.claim.sub',(select actor_id::text from public.qa_execution_policy_revisions where version=696),true);
create temp table gate_fixture as select f.id,f.fingerprint,f.subject,s.assessment,
 (select count(*) from public.agent_reviews) reviews,(select count(*) from public.product_public_prices) prices
 from public.agent_findings f join public.qa_price_my_state s on s.finding_id=f.id
 where f.id='5430b750-8333-45ca-bec9-daf24072a45f';
-- Bound the audit to the active IDs before evaluating detailed domain contracts.
create temp table gate_active_findings as select id from public.qa_operational_review_findings where requires_review and operational_state='ACTIVE';
create temp table gate_active_fipe as select id from public.qa_operational_fipe_candidates where operational_state='ACTIVE';

do $real$ begin
 assert public.qa_review_actionability('FINDING','5430b750-8333-45ca-bec9-daf24072a45f')->>'status'='READY','H6_VERIFIED_REVIEW';
 assert public.qa_review_actionability('FINDING','425eaa64-e342-4b0b-9232-f631b268bf9c')->>'status'='INVESTIGATING','WEY_INVALID_EVIDENCE_INVESTIGATED';
 assert exists(select from public.product_public_prices where product_id=1173 and amount=169990
  and source_snapshot->>'modelYear'='2027' and source_snapshot->>'operatorReviewedFindingId'='86cf5d3e-1619-4ed2-8118-95e1b833133f'),'ORA_PRICE_MY_PUBLICATION_RECEIPT_RETAINED';
 assert public.qa_review_actionability('FINDING','86cf5d3e-1619-4ed2-8118-95e1b833133f')->>'status'='DECIDED','ORA_DECISION_NOT_REOPENED';
 assert not exists(select from gate_active_findings f
  where public.qa_review_actionability('FINDING',f.id)->>'status' not in('READY','HUMAN')),'ALL_ACTIVE_FINDINGS_ACTIONABLE';
 assert not exists(select from gate_active_fipe f
  where public.qa_review_actionability('FIPE',f.id)->>'status' not in('READY','HUMAN')),'ALL_ACTIVE_FIPE_ACTIONABLE';
 assert exists(select from public.qa_review_investigations where entity_id='425eaa64-e342-4b0b-9232-f631b268bf9c'),'WEY_REMAINS_TRACEABLE';
end $real$;
savepoint original;

-- An operator-solvable MY question is active only with intact base price proof.
update public.agent_findings set subject=jsonb_set(subject,'{modelYear}','null') where id=(select id from gate_fixture);
select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment||jsonb_build_object(
 'status','NEEDS_CONFIRMATION','reason','NO_LITERAL_MODEL_YEAR','proof',null,'claims','[]'::jsonb)) from gate_fixture;
do $human$ begin
 assert public.qa_review_actionability('FINDING',(select id from gate_fixture))->>'status'='HUMAN','MY_CONFIRMATION_IS_EFFECTIVE_ACTION';
end $human$;
select public.qa_confirm_price_my(f.id,f.fingerprint,s.revision,s.input_hash,1165,
 s.assessment#>>'{base,sourceUrl}',left(s.assessment#>>'{base,commercialTerms}',400))
 from gate_fixture f join public.qa_price_my_state s on s.finding_id=f.id;
do $confirmed$ begin
 assert public.qa_review_actionability('FINDING',(select id from gate_fixture))->>'status'='READY','SAME_FINDING_REENTERS_NORMAL_FLOW';
 assert (select count(*) from public.product_public_prices)=(select prices from gate_fixture),'NO_PUBLICATION_ON_CONFIRMATION';
end $confirmed$;
rollback to original;

select public.qa_price_my_record(id,public.qa_price_my_hash(id),assessment||jsonb_build_object(
 'status','CONTRADICTORY_SOURCE','reason','CONTRADICTORY_OFFICIAL_PRICE_FOR_MY','proof',null)) from gate_fixture;
do $conflict$ begin
 assert public.qa_review_actionability('FINDING',(select id from gate_fixture))->>'status'='INVESTIGATING','CONTRADICTION_NOT_PREMATURE_REVIEW';
end $conflict$;
rollback to original;

update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{commercial,fullText}',
 to_jsonb((semantic_document#>>'{commercial,fullText}')||' ALTERED'))
 where id::text=(select assessment#>>'{proof,snapshotId}' from gate_fixture);
do $tamper$ begin
 assert public.qa_review_actionability('FINDING',(select id from gate_fixture))->>'status'='INVESTIGATING','CHANGED_SOURCE_FAILS_CLOSED';
end $tamper$;
rollback to original;

-- Rejection remains a terminal human decision after a later source alteration.
select public.s28_decide_price_finding(id,fingerprint,null,'REJECT') from gate_fixture;
update public.agent_source_snapshots set semantic_document='{}' where id::text=(select assessment#>>'{proof,snapshotId}' from gate_fixture);
do $rejected$ begin
 assert public.qa_review_actionability('FINDING',(select id from gate_fixture))->>'status'='DECIDED','REJECTION_NEVER_REOPENED_BY_MUTATED_SOURCE';
 assert exists(select from public.agent_reviews where finding_id=(select id from gate_fixture) and decision='REJECT'),'DECISION_RETAINED';
end $rejected$;
rollback to original;

-- Incomplete catalogs and all five agent families must fail closed in every enabled brand.
do $brands$ declare b text;a text;rid uuid;fid uuid;t text;p public.qa_execution_policy_revisions;begin
 select * into strict p from public.qa_execution_policy_revisions where version=696;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' loop
  foreach a in array array['MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
   rid:=gen_random_uuid();fid:=gen_random_uuid();
   t:=case a when 'MMV_DISCOVERY' then 'AMBIGUOUS_MMV' when 'FIPE_DISCOVERY' then 'FIPE_MAPPING_CANDIDATE'
    when 'PRODUCT_YEAR' then 'PRODUCT_YEAR_UNCERTAIN' when 'SPEC_INTELLIGENCE' then 'UNMATCHED_SPEC' else 'NEW_PRICE' end;
   insert into public.agent_runs(id,agent_type,status,market,brand,provider,started_at,completed_at,input,summary,created_by)
    values(rid,a,'COMPLETED','BR',b,'commercial-source',now(),now(),'{}','{}',p.actor_id);
   insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,requires_review,subject,proposal,payload)
    values(fid,rid,t,md5(fid::text)||md5(rid::text),fid::text,'Rollback-only incomplete catalog',true,jsonb_build_object('brand',b),null,'{}');
   assert public.qa_review_actionability('FINDING',fid)->>'status'='INVESTIGATING','INCOMPLETE_'||b||'_'||a;
   assert public.qa_review_actionability('FINDING',fid)->'actions'='[]'::jsonb,'NO_FAKE_ACTION_'||b||'_'||a;
  end loop;
 end loop;
end $brands$;
rollback to original;
do $unchanged$ begin
 assert (select count(*) from public.agent_reviews)=(select reviews from gate_fixture),'NO_PERSISTED_TEST_DECISION';
 assert (select count(*) from public.product_public_prices)=(select prices from gate_fixture),'NO_TEST_PRICE_PERSISTED';
 assert (select subject from public.agent_findings where id=(select id from gate_fixture))=(select subject from gate_fixture),'ORIGINAL_SUBJECT_RETAINED';
end $unchanged$;
select 'PASS universal gate: real H6/Wey/Ora, MY confirmation, contradictory/tampered source, rejection, all five brands x five agents; all effects rolled back' result;
rollback;
