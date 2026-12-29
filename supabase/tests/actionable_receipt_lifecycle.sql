-- QA only. Simulate lifecycle flags without dispatching work; everything is rolled back.
begin;
set local statement_timeout='40s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
select 1 from public.qa_budget_policy where singleton for update;
create temp table receipt_fixture as select f.id,j.id job_id,public.qa_price_my_hash(f.id) complete_hash
 from public.agent_findings f join public.qa_commercial_evidence e on e.finding_id=f.id
 join public.agent_source_snapshots s on s.id=e.snapshot_id
 join public.agent_jobs j on j.id::text=s.semantic_document#>>'{commercial,jobId}'
 where f.id='5430b750-8333-45ca-bec9-daf24072a45f' and j.status='COMPLETED'
 order by e.observed_at desc limit 1;
do $fixture$ begin assert (select count(*) from receipt_fixture)=1,'REAL_COMPLETED_COLLECTION_REQUIRED';end $fixture$;
update public.agent_jobs set status='RUNNING' where id=(select job_id from receipt_fixture);
do $running$ begin
 assert public.qa_price_my_hash((select id from receipt_fixture)) is distinct from (select complete_hash from receipt_fixture),'JOB_COMPLETION_IS_AN_INPUT';
 assert not exists(select from public.qa_price_my_work(null,8) w where w->>'findingId'=(select id::text from receipt_fixture)),
  'RUNNING_COLLECTION_IS_NOT_AN_INVALID_ASSESSMENT';
end $running$;
update public.agent_jobs set status='COMPLETED' where id=(select job_id from receipt_fixture);
do $completed$ begin
 assert public.qa_price_my_hash((select id from receipt_fixture))=(select complete_hash from receipt_fixture),'COMMITTED_RECEIPT_REOPENS_CORRECT_INPUT';
end $completed$;
select 'PASS completed receipt precedes assessment; pending work is deferred; no dispatch and all effects rolled back' result;
rollback;
