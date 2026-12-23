-- QA only. Replays committed receipts too. No external worker can see uncommitted jobs.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $$
declare p public.qa_execution_policy_revisions; before_count int; x record; report jsonb;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 select count(*) into before_count from public.products where brand='BAIC' and model='Arcfox T1';
 p.profiles:=jsonb_set(p.profiles,'{brandControls,BAIC,agents,PRODUCT_YEAR}','false');
 perform public.qa_s28k_dependencies(p);
 if before_count<>(select count(*) from public.products where brand='BAIC' and model='Arcfox T1')
 then raise exception 'MY switch ignored';end if;
 for i in 1..3 loop perform public.claim_next_agent_job();end loop;
 select enrichment->'products' into report from public.qa_s28e_windows where brand='BAIC' order by agent limit 1;
 for x in select * from (values ('310001-4','PRO'),('310002-2','MAX')) t(code,variant) loop
  if 1<>(select count(*) from public.products pr
    join public.catalog_mmv_model_years y on y.mmv_id=pr.mmv_id and y.model_year=pr.model_year
    join public.agent_findings f on f.id=y.source_finding_id
    join public.agent_jobs j on j.run_id=f.run_id
    join public.agent_dependency_events ev on ev.event_key=j.input->>'dependencyEvent'
    join public.agent_fipe_model_year_candidates c on c.id::text=j.input->>'candidateId' and c.mmv_id=pr.mmv_id
    where pr.brand='BAIC' and pr.model='Arcfox T1' and pr.version=x.variant and pr.model_year=2027
    and y.status='ACTIVE' and pr.production_year is null and pr.is_active and not pr.is_public
    and c.fipe_code=x.code and c.decision='ACCEPT' and c.reviewed_by is null
    and ev.event_type='DEPENDENCY_READY' and ev.payload->>'fipeCode'=x.code
    and j.status='COMPLETED' and j.input->>'provider'='fipe-reference'
    and j.input#>>'{automaticCanonicalReceipt,aiCalls}'='0'
    and not exists(select from public.agent_reviews where finding_id=f.id)
    and not exists(select from public.agent_spend_reservations where job_id=j.id)
    and report->(pr.id::text) ?& array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'])
  then raise exception 'Missing or duplicate MY receipt %',x.code;end if;
 end loop;
 if not exists(select from public.agent_findings f join public.agent_evidence e on e.finding_id=f.id
  where f.id='25cb18a1-ee89-45e2-b0b9-1288ba26781f' and f.finding_type='PRODUCT_YEAR_UNCERTAIN'
  and e.source_url='https://www.baicauto.com.br/veiculos/arcfox-t5')
 or exists(select from public.agent_jobs where created_at>=now() and input->>'mmvId'='0cbefe81-7ff9-4b54-9117-8189ebed364f' and job_type='PRODUCT_YEAR')
 then raise exception 'T5 fallback missing or replayed';end if;
end $$;
select '28K PASS' as regression;
rollback;
