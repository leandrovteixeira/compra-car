-- QA 23 Dec 2026 after enrichment. All planner calls are rolled back.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $tests$
declare pr public.products; p public.qa_execution_policy_revisions; panel jsonb; before_jobs int;
 n int; before_unknown int; result jsonb; amount numeric;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select count(*) into before_unknown from public.agent_spend_reservations where status='UNKNOWN';
 if public.qa_s28k_heading('Modelo X Plus Ano-modelo 2027','Modelo X','Plus')->>'modelYear' is distinct from '2027'
 or public.qa_s28k_heading('Modelo X Plus linha 2027','Modelo X','Plus')->>'modelYear' is not null
 or public.qa_s28k_heading('Modelo X Plus linha 2027','Modelo X','Plus')->>'year' is distinct from '2027'
 or public.qa_s28k_heading('Modelo X Plus válido até 31/12/2026','Modelo X','Plus') is not null
 or public.qa_s28k_heading('Modelo X Plus Ano-modelo 2026/2027','Modelo X','Plus') is not null
 or public.qa_s28k_heading('Modelo X Plus Ano-modelo 2027','Modelo X','Base') is not null
 then raise exception 'Invalid MY attribution';end if;
 -- Pure option selection on a synthetic string. No persisted evidence or provider call.
 if (select count(*) from public.qa_s28j_options('PRODUCT_YEAR','BAIC',
   jsonb_build_object('text','Arcfox T5 MAX linha 2027','vehicles','[]'::jsonb),
   'https://fixture.invalid/test'))<>1 or exists(select from public.qa_s28j_candidates('PRODUCT_YEAR','BAIC'))
 then raise exception 'Ambiguous option or real eligibility mismatch'; end if;
 select count(*) into before_jobs from public.agent_jobs where brand='BAIC';
 for pr in select * from public.products where id in (1296,1297) loop
  panel:=public.qa_s28h_panel(pr);
  if pr.model_year<>2027 or pr.production_year is not null or panel is null or panel#>>'{v,modelYear}' is not null
   or panel#>>'{v,version}' is distinct from pr.version then raise exception 'Identity mismatch';end if;
  select count(distinct equipment_id) into n from public.product_specs where product_id=pr.id;
  if n<>33 or n<>(select count(*) from public.product_specs where product_id=pr.id)
   or not exists(select from public.product_specs ps join public.specs sp on sp.id=ps.equipment_id
      where ps.product_id=pr.id and sp.code='AD_0004' and ps.is_present=(pr.version='MAX'))
   then raise exception 'Column mismatch';end if;
  amount:=case pr.version when 'MAX' then 139900 else 129900 end;
  if 1<>(select count(*) from public.agent_price_observations where product_id=pr.id and amount_brl=amount)
   or 1<>(select count(*) from public.agent_findings f where f.subject->>'productId'=pr.id::text and f.finding_type='NEW_PRICE'
     and f.requires_review and f.proposal->>'workflowStatus'='needs_review' and f.proposal->>'amount'=amount::text
     and f.proposal->>'startsOn' is null and f.proposal->>'endsOn'='2026-12-31')
   or exists(select from public.product_public_prices where product_id=pr.id) then raise exception 'Price mismatch';end if;
  perform public.qa_s28h_gap(p,pr,'SPEC_INTELLIGENCE',panel,null);
  result:=public.qa_s28h_gap(p,pr,'PRICE_INTELLIGENCE',panel,null);
  if result->>'state' is distinct from 'AWAITING_REVIEW' then raise exception 'Price replay mismatch';end if;
 end loop;
 p.profiles:=jsonb_set(p.profiles,'{brandPlanner,limitsByStage,PRICE_INTELLIGENCE,maximumExposureUsd}','0');
 select * into strict pr from public.products where id=1296;
 result:=public.qa_s28h_gap(p,pr,'PRICE_INTELLIGENCE',null,null);
 if coalesce(result->>'state','') not in ('BLOCKED_BUDGET','AWAITING_REVIEW','BLOCKED_POLICY')
 then raise exception 'Unexpected Price dispatch without admission';end if;
 if 1<>(select count(*) from public.agent_jobs where job_type='PRODUCT_YEAR' and input->>'mmvId'='0cbefe81-7ff9-4b54-9117-8189ebed364f')
 or not exists(select from public.agent_jobs j join public.agent_runs r on r.id=j.run_id
   where j.id='6b3af035-c755-49b5-b220-0e1d24d1a835' and j.status='COMPLETED' and r.summary->>'candidatesObserved'='0')
 then raise exception 'Repeated MY or missing FIPE refresh';end if;
 if (select count(*) from public.agent_jobs where brand='BAIC')<>before_jobs
 or (select count(*) from public.agent_spend_reservations where status='UNKNOWN')<>before_unknown
 or exists(select from public.products where brand='BAIC' and model='Arcfox T5')
 then raise exception 'Duplicate work or unsupported year';end if;
end $tests$;
-- Isolate the two ordering cases in this session. Use real approved T1 mappings
-- and completed probes. No source, policy, decision or public function is changed.
do $fixture$
declare src text; m public.catalog_mmvs; plan jsonb;
begin
 src:=pg_get_functiondef('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure);
 src:=replace(src,'FUNCTION public.qa_s28b_stage_proposal','FUNCTION pg_temp.stage_no_year');
 src:=replace(src,'canonical:=public.qa_s28b_fipe_proposal(mmv);',
   'canonical:=public.qa_s28b_fipe_proposal(mmv)||jsonb_build_object(''eligibility'',''FIPE_MAPPING_PENDING'');');
 src:=replace(src,'from public.catalog_mmv_model_years y where y.mmv_id=mmv',
    'from public.catalog_mmv_model_years y where false and y.mmv_id=mmv');
 if src not like '%FUNCTION pg_temp.stage_no_year%' then raise exception 'Fixture drift';end if;
 execute src;
 select * into strict m from public.catalog_mmvs where id='82aeeba8-01de-4cde-b774-c8211b9291f8';
 plan:=pg_temp.stage_no_year('PRODUCT_YEAR',m.brand,public.qa_s28b_fipe_proposal(m.id)->'target',null);
 if plan->>'eligibility' is distinct from 'true' then raise exception 'FIPE without MY must permit official fallback';end if;

 -- Re-stage the real FIPE source against the now-existing MY in a read-only
 -- candidate projection. Even a fresh candidate must not duplicate the product.
 src:=pg_get_functiondef('public.qa_s28k_fipe_years()'::regprocedure);
 src:=replace(src,'FUNCTION public.qa_s28k_fipe_years','FUNCTION pg_temp.late_fipe');
 src:=replace(src,'c.decision=''PENDING'' and c.reviewed_by is null and c.reviewed_at is null','c.reviewed_by is null');
 if src not like '%FUNCTION pg_temp.late_fipe%' then raise exception 'Fixture drift';end if;
 execute src;
 if exists(select from pg_temp.late_fipe() where mid=m.id and yr=2027) then raise exception 'Duplicate canonical MY';end if;
end $fixture$;
select '28K MULTI PASS' regression;
rollback;
