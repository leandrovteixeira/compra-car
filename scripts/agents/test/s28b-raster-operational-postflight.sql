begin read only;
do $test$
declare p public.qa_execution_policy_revisions;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or p.profiles#>>'{fipePilot,status}'<>'CLOSED'
   or p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5 or p.global_slots<>1 or p.brand_slots<>1
   or exists(select from public.qa_budget_policy where enabled)
 then raise exception 'TEST_RASTER_FINAL_GATES';end if;
 if (select count(*) from public.agent_jobs where (input#>>'{frozenSpec,wire}')::jsonb->>'extractionRevision'='JEEP_RASTER_V1' and status='COMPLETED')<>2
   or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
 then raise exception 'TEST_RASTER_FINAL_JOBS';end if;
 if (select count(*) from public.agent_runs where run_mode='OFFICIAL_RASTER_SPEC_DOCUMENT')<>2
   or (select count(*) from public.product_specs where product_id=1240)<>42
   or (select count(*) from public.product_specs where product_id=1241)<>43
 then raise exception 'TEST_RASTER_VALUES_OR_REEXTRACTION';end if;
 if (select count(*) from public.agent_spec_selected_values where product_id in (1240,1241) and is_confirmed)<>85
 then raise exception 'TEST_RASTER_SELECTED_PROVENANCE';end if;
 if (select count(*) from public.agent_runs where run_mode='AUTOMATIC_SOURCE_APPLICABILITY')<>2
   or exists(select from public.agent_spec_source_validity_decisions d join public.agent_spec_source_validities v on v.id=d.source_validity_id where v.brand='Jeep')
 then raise exception 'TEST_RASTER_SOURCE_RECLASSIFIED_OR_HUMAN_IMPERSONATED';end if;
 if exists(select from public.agent_spend_reservations sr join public.agent_jobs j on j.id=sr.job_id where (j.input#>>'{frozenSpec,wire}')::jsonb->>'extractionRevision'='JEEP_RASTER_V1')
 then raise exception 'TEST_RASTER_FINANCIAL_RESERVATION';end if;
 if (select count(*) from public.agent_spend_reservations where status='UNKNOWN' and actual_cost_usd is null
   and job_id in ('51b05c0b-4fa3-47d5-9940-563def84dc56','d9e1a43a-5454-4f8f-8038-708e4ad192e8','11006ef3-f421-49e8-ae24-192c52616110'))<>3
 then raise exception 'TEST_RASTER_UNKNOWN_PRESERVATION';end if;
end $test$;
select 'TWO_EXISTING_JOBS_RECOVERED_85_CONFIRMED_VALUES_NO_REEXTRACTION_NO_SPEND_CLOSED_PAUSED' as result;
rollback;
