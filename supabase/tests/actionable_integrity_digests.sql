-- QA only. Generated checksums must follow mutations automatically; rollback retains original bytes.
begin;
set local statement_timeout='40s';
create temp table digest_fixture as select f.id,s.id snapshot_id,s.content_sha256 artifact,
 s.qa_review_document_sha256 document_hash,public.qa_price_my_hash(f.id) input_hash
 from public.agent_findings f join public.qa_commercial_evidence e on e.finding_id=f.id
 join public.agent_source_snapshots s on s.id=e.snapshot_id
 where f.id='5430b750-8333-45ca-bec9-daf24072a45f' order by e.observed_at desc limit 1;
savepoint original;
update public.agent_source_snapshots set semantic_document=jsonb_set(semantic_document,'{commercial,fullText}',
 to_jsonb((semantic_document#>>'{commercial,fullText}')||' ALTERED')) where id=(select snapshot_id from digest_fixture);
do $document$ begin
 assert (select qa_review_document_sha256 from public.agent_source_snapshots where id=(select snapshot_id from digest_fixture))
  is distinct from (select document_hash from digest_fixture),'DOCUMENT_CHECKSUM_RECOMPUTED';
 assert public.qa_price_my_hash((select id from digest_fixture)) is distinct from (select input_hash from digest_fixture),'SOURCE_TAMPER_INVALIDATES_INPUT';
end $document$;
rollback to original;
update public.qa_commercial_artifacts set gzip_base64=encode(convert_to('changed bytes','UTF8'),'base64') where sha256=(select artifact from digest_fixture);
do $artifact$ begin
 assert not public.qa_price_my_artifact_valid((select snapshot_id from digest_fixture)),'CHANGED_ARTIFACT_REJECTED';
 assert public.qa_price_my_hash((select id from digest_fixture)) is distinct from (select input_hash from digest_fixture),'ARTIFACT_TAMPER_INVALIDATES_INPUT';
end $artifact$;
rollback to original;
do $immutable$ declare blocked boolean:=false;begin
 begin update public.agent_source_snapshots set qa_review_document_sha256='forged' where id=(select snapshot_id from digest_fixture);
 exception when generated_always then blocked:=true;end;
 assert blocked,'CHECKSUM_CANNOT_BE_OVERRIDDEN';
end $immutable$;
select 'PASS generated source/artifact digests preserve tamper detection; all effects rolled back' result;
rollback;
