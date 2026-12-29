-- QA regression: intentionally stale journal in a transaction; all writes roll back.
begin;
set local statement_timeout='15s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
update public.qa_review_readiness set contract=contract||jsonb_build_object(
 'status',case when status='INVESTIGATING' then 'READY' else 'INVESTIGATING' end,
 'reason','STALE_JOURNAL_TEST');
do $test$
declare bad integer; n integer;
begin
 select count(*) into bad from public.qa_review_investigations i
 where i.reason is distinct from public.qa_review_actionability(i.entity_kind,i.entity_id)->>'reason'
 or public.qa_review_actionability(i.entity_kind,i.entity_id)->>'status'<>'INVESTIGATING';
 if bad<>0 then raise exception 'STALE_REVIEW_PROJECTION: %',bad;end if;
 select count(*) into n from public.qa_review_investigations;
 if n=0 then raise exception 'EMPTY_REGRESSION_FIXTURE';end if;
 if exists(select 1 from public.qa_review_investigations where reason='STALE_JOURNAL_TEST') then
 raise exception 'JOURNAL_OVERRIDES_CURRENT_EVIDENCE';end if;
end $test$;
rollback;
