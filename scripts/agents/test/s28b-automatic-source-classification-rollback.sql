-- Explicitly authorized automatic agent classification, no human impersonation.
begin;
set local statement_timeout='25s';
savepoint unchanged;
do $test$
declare v uuid; result jsonb; n int; queued int;
begin
 select count(*) into n from public.agent_runs where run_mode='AUTOMATIC_SOURCE_APPLICABILITY';
 for v in select id from public.agent_spec_source_validities where brand='Jeep' and section_scope='OEM_HTML_SPECIFIC' loop
   result:=public.qa_s28b_classify_spec_source(v);
   if result->>'classification'<>'APPLICABLE' or result->>'requiresSourceReview'<>'false'
   then raise exception 'TEST_KNOWN_CONTENT_NOT_APPLICABLE: %',result;end if;
   result:=public.qa_s28b_classify_spec_source(v);
   if result->>'status'<>'REUSED_CLASSIFICATION' then raise exception 'TEST_DUPLICATE_CLASSIFICATION';end if;
 end loop;
 if (select count(*) from public.agent_runs where run_mode='AUTOMATIC_SOURCE_APPLICABILITY')<>n+2
 then raise exception 'TEST_AUDIT_DUPLICATE';end if;
 select count(*) into queued from public.agent_jobs where input->>'specSourceFirst'='true' and status in ('QUEUED','RUNNING');
 if queued<>1 then raise exception 'TEST_SEQUENTIAL_DISPATCH: %',queued;end if;
 if exists(select from public.agent_spec_source_validity_decisions where source_validity_id in
   (select id from public.agent_spec_source_validities where brand='Jeep'))
 then raise exception 'TEST_AUTOMATIC_IS_NOT_HUMAN_DECISION';end if;
 if exists(select from public.agent_spend_reservations sr join public.agent_jobs j on j.id=sr.job_id where j.input->>'specSourceFirst'='true')
 then raise exception 'TEST_FREE_SPEC_RESERVATION';end if;
end $test$;
rollback to unchanged;
-- Filename alone cannot classify unseen content. Mutate the linked capture coherently.
update public.agent_spec_documents set content_sha256=repeat('a',64)
 where id=(select source_document_id from public.agent_spec_source_validities where brand='Jeep' and version_label like 'BLACKHAWK%');
update public.agent_review_cases set source_snapshot_fingerprint=repeat('a',64)
 where id=(select source_review_case_id from public.agent_spec_source_validities where brand='Jeep' and version_label like 'BLACKHAWK%');
update public.agent_spec_source_validities set source_scope_sha256=repeat('a',64)
 where brand='Jeep' and version_label like 'BLACKHAWK%';
update public.agent_runs set input=jsonb_set(input,'{pdfSha256}',to_jsonb(repeat('a',64))),
 summary=jsonb_set(summary,'{snapshot,pdfSha256}',to_jsonb(repeat('a',64)))
 where id=(select source_run_id from public.agent_spec_source_validities where brand='Jeep' and version_label like 'BLACKHAWK%');
do $test$
declare result jsonb;
begin
 result:=public.qa_s28b_classify_spec_source((select id from public.agent_spec_source_validities where brand='Jeep' and version_label like 'BLACKHAWK%'));
 if result->>'classification'<>'AMBIGUOUS' or result->>'requiresSourceReview'<>'true'
 then raise exception 'TEST_FILENAME_AUTO_LINKED_UNKNOWN_CONTENT';end if;
 if exists(select from public.agent_jobs where input->>'specSourceFirst'='true' and status in ('QUEUED','RUNNING'))
 then raise exception 'TEST_AMBIGUOUS_DISPATCHED';end if;
end $test$;
rollback to unchanged;
-- Canonical generation/powertrain conflicts are scoped rejection, never inheritance.
update public.agent_spec_source_validities set generation_key='OTHER_GENERATION'
 where brand='Jeep' and version_label like 'BLACKHAWK%';
do $test$
declare result jsonb;
begin
 result:=public.qa_s28b_classify_spec_source((select id from public.agent_spec_source_validities where brand='Jeep' and version_label like 'BLACKHAWK%'));
 if result->>'classification'<>'INCOMPATIBLE' or result->>'requiresSourceReview'<>'false'
 then raise exception 'TEST_GENERATION_CONFLICT_NOT_REJECTED';end if;
 if not exists(select from public.agent_spec_source_validities where brand='Jeep' and version_label like 'BLACKHAWK%' and status='REVOKED')
 then raise exception 'TEST_INCOMPATIBLE_SOURCE_NOT_REVOKED';end if;
end $test$;
rollback to unchanged;
do $test$
begin
 if has_function_privilege('anon','public.qa_s28b_classify_spec_source(uuid)','execute')
   or has_function_privilege('authenticated','public.qa_s28b_classify_spec_source(uuid)','execute')
   or not has_function_privilege('service_role','public.qa_s28b_classify_spec_source(uuid)','execute')
 then raise exception 'TEST_CLASSIFIER_PERMISSIONS';end if;
end $test$;
select 'KNOWN_CONTENT_LINKED_UNKNOWN_REVIEWED_CONFLICT_REJECTED_IDEMPOTENCY_AUDIT_SERIAL_QUEUE_NO_HUMAN_NO_SPEND' as result;
rollback;
