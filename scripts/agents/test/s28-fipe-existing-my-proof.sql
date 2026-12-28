-- QA real-case regression. No human decision or product change is committed.
begin;
set local lock_timeout='5s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$ begin
 assert exists(select from public.qa_execution_policy_revisions where version=696),'QA_CASE_REQUIRED';
 assert exists(select from public.agent_fipe_mapping_candidates where id='c6bd537c-912f-41cb-a6ae-eb5a9da3b4e6' and decision='PENDING'),'CASE_ALREADY_DECIDED';
 assert (select count(*) from public.products where mmv_id='5295d751-b3a7-49f8-9f7b-e0a019bddf34' and model_year=2027)=1,'EXPECTED_ONE_PRODUCT';
end $$;
select public.s26_decide_fipe_candidate('c6bd537c-912f-41cb-a6ae-eb5a9da3b4e6','ACCEPT','ec3c98e1-7f24-4710-9dbb-58872cee44dd');
select public.qa_s28k_dependencies(p) from public.qa_execution_policy_revisions p order by version desc limit 1;
do $$ begin
 assert exists(select from public.catalog_mmv_model_years where mmv_id='5295d751-b3a7-49f8-9f7b-e0a019bddf34' and model_year=2027),'CANONICAL_MY_NOT_RECONCILED';
 assert (select count(*) from public.products where mmv_id='5295d751-b3a7-49f8-9f7b-e0a019bddf34' and model_year=2027)=1,'PRODUCT_DUPLICATED';
 assert exists(select from public.agent_runs where summary->>'method'='FIPE_EXISTING_PRODUCT_MY_RECONCILIATION'
   and summary->>'productId'='1173' and summary->>'reusedExistingProduct'='true'),'REUSE_RECEIPT_MISSING';
end $$;
select public.qa_s28b_reassess_completed_job('64cf1be7-20ba-4207-af89-4709f46979a7');
select input#>'{s28Planner,downstream}' as independent_downstream from public.agent_jobs where id='64cf1be7-20ba-4207-af89-4709f46979a7';
rollback;
