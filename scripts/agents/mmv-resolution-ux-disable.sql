-- QA ONLY. Operational rollback: disable new decisions, retain audit and resolved state.
-- Apply as a new migration after restoring the previous Web deployment/source and SHA guard.
begin;
set local lock_timeout='10s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
revoke execute on function public.qa_mmv_resolution_commit(uuid,text,uuid,jsonb) from service_role;
notify pgrst,'reload schema';
commit;
-- Do not delete decisions, events, canonical MMVs or associations.
-- Keep qa_review_state/provenance hooks and the unique index: historical decisions stay resolved.
-- Re-enable only through a reviewed forward migration granting execute to service_role.
