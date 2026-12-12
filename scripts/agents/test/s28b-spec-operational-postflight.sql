-- Read-only QA audit. Never records source or canonical decisions.
begin read only;
do $test$
declare p public.qa_execution_policy_revisions;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5 or p.global_slots<>1 or p.brand_slots<>1
    or p.mode<>'DISABLED' or exists(select from public.qa_budget_policy where enabled)
  then raise exception 'SPEC_POSTFLIGHT_LIMITS_OR_AI_GATE';end if;
  if (select count(*) from public.agent_spec_source_validities v join public.agent_spec_documents d on d.id=v.source_document_id
      join public.agent_review_cases c on c.id=v.source_review_case_id
      where v.id in ('f8b573aa-42a9-4536-9dcf-d2e143a4ddc0','6167a481-ee4d-4af0-9dba-20cfa3f5a1ff')
      and v.source_scope_sha256=d.content_sha256 and c.source_snapshot_fingerprint=d.content_sha256
      and v.section_scope='OEM_HTML_SPECIFIC' and v.valid_from_my=2027 and v.valid_until_my=2027)<>2
  then raise exception 'SPEC_POSTFLIGHT_SOURCE_LINKAGE';end if;
  if exists(select from public.agent_jobs j join public.agent_spec_source_validities v on v.id=(j.input->>'specSourceValidityId')::uuid
    join public.agent_review_cases c on c.id=v.source_review_case_id
    where j.input->>'specSourceFirst'='true' and (v.status<>'VERIFIED' or c.status<>'APPROVED'))
    or exists(select from public.agent_spend_reservations r join public.agent_jobs j on j.id=r.job_id where j.input->>'specSourceFirst'='true')
  then raise exception 'SPEC_POSTFLIGHT_UNAPPROVED_DISPATCH_OR_RESERVE';end if;
  if (select count(*) from public.agent_spend_reservations where status='UNKNOWN' and actual_cost_usd is null
    and job_id in ('51b05c0b-4fa3-47d5-9940-563def84dc56','d9e1a43a-5454-4f8f-8038-708e4ad192e8','11006ef3-f421-49e8-ae24-192c52616110'))<>3
  then raise exception 'SPEC_POSTFLIGHT_KIA_UNKNOWN_CHANGED';end if;
end $test$;
select 'QA_SPEC_SOURCE_LINKS_LIMITS_REVIEW_GATES_RESERVES_PRESERVED' as result;
rollback;
