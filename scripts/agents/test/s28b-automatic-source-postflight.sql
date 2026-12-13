begin read only;
do $test$
declare p public.qa_execution_policy_revisions;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or p.profiles#>>'{fipePilot,status}'<>'CLOSED'
   or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5 or p.global_slots<>1 or p.brand_slots<>1
   or exists(select from public.qa_budget_policy where enabled)
 then raise exception 'TEST_FINAL_GATE_BATCH_OR_LIMITS';end if;
 if (select count(*) from public.agent_spec_source_validities v
   where v.brand='Jeep' and v.section_scope='OEM_HTML_SPECIFIC' and v.status='VERIFIED'
     and v.applicability_evidence#>>'{automaticClassification,classification}'='APPLICABLE')<>2
 then raise exception 'TEST_SOURCE_CLASSIFICATION';end if;
 if exists(select from public.agent_spec_source_validity_decisions d join public.agent_spec_source_validities v on v.id=d.source_validity_id where v.brand='Jeep')
 then raise exception 'TEST_HUMAN_IMPERSONATION';end if;
 if (select count(*) from public.agent_jobs where input->>'specSourceFirst'='true' and status='COMPLETED')<>2
   or exists(select from public.agent_jobs where input->>'specSourceFirst'='true' and status in ('QUEUED','RUNNING'))
 then raise exception 'TEST_SPEC_JOBS';end if;
 if exists(select from public.agent_spend_reservations sr join public.agent_jobs j on j.id=sr.job_id where j.input->>'specSourceFirst'='true')
 then raise exception 'TEST_FREE_SPEC_HAS_RESERVATIONS';end if;
 if (select count(*) from public.agent_findings f join public.agent_runs r on r.id=f.run_id where r.run_mode='OFFICIAL_VERSION_SPEC_SOURCE_FIRST' and f.subject->>'productId' in ('1240','1241'))<>8
 then raise exception 'TEST_EXTRACTION_FINDINGS';end if;
 if (select count(*) from public.agent_spend_reservations where status='UNKNOWN' and actual_cost_usd is null
   and job_id in ('51b05c0b-4fa3-47d5-9940-563def84dc56','d9e1a43a-5454-4f8f-8038-708e4ad192e8','11006ef3-f421-49e8-ae24-192c52616110'))<>3
 then raise exception 'TEST_UNKNOWN_PRESERVATION';end if;
end $test$;
select 'TWO_CLASSIFIED_TWO_COMPLETED_EIGHT_FINDINGS_NO_SPEND_CLOSED_PAUSED_LIMITS_AND_UNKNOWN_PRESERVED' as result;
rollback;
