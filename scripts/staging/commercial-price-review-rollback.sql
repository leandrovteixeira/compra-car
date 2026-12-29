-- QA only. Preserve proofs, artifacts, findings, reviews, prices and financial history.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$ declare d text;begin
 if not exists(select from public.qa_execution_policy_revisions where version=696 and mode='SUPERVISED')
 then raise exception 'QA_696_REQUIRED';end if;
 select pg_get_functiondef('public.qa_price_previous_review_evidence(uuid[])'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_price_previous_review_evidence(','FUNCTION public.qa_s28h_price_review_evidence(');
end $$;
commit;
-- Redeploy previous QA Worker f2230139fafe3f6ec693aa7072052aa579ae0f6b if needed.
-- Keep the new proof tables/functions for audit. Restore the prior Worker build command
-- before deploying that SHA because it does not contain commercial-price-proof tests.
