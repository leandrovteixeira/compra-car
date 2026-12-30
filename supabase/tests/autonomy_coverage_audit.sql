with p as materialized(select * from public.products where is_active and public.qa_s28f_key(brand) in('BAIC','GWM','JEEP','KIA','VOLKSWAGEN'))
select p.id,public.qa_s28f_key(p.brand) brand,p.model,p.version,p.model_year,p.mmv_id,
exists(select from public.catalog_models m where m.status='ACTIVE' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(p.brand) and public.qa_s28f_key(m.model)=public.qa_s28f_key(p.model)) mm,
exists(select from public.catalog_mmv_fipe_mappings f where f.mmv_id=p.mmv_id and f.status='CONFIRMED') fipe,
exists(select from public.catalog_mmv_model_years y where y.mmv_id=p.mmv_id and y.status='ACTIVE' and y.model_year=p.model_year) my,
(select jsonb_build_object('amount',amount,'lastKnown',is_last_known) from public.vw_current_product_public_prices where product_id=p.id limit 1) price,
(select jsonb_build_object('status',status,'reason',status_reason,'confirmed',confirmed_count,'pending',pending_count,'inherited',inherited_count) from public.agent_spec_coverage c where c.product_id=p.id and c.model_year=p.model_year) spec_coverage,
(select count(*) from public.product_specs s where s.product_id=p.id) spec_values,
(select jsonb_agg(jsonb_build_object('stage',stage,'state',state,'reason',reason,'recovery',recovery,'at',checked_at,'job',job_id)) from public.qa_runtime_target_state t where product_id=p.id) runtime,
(select jsonb_build_object('id',j.id,'status',j.status,'error',j.error,'summary',r.summary,'at',j.created_at,'next',s.retry_at) from public.agent_jobs j left join public.agent_runs r on r.id=j.run_id left join public.qa_runtime_job_state s on s.job_id=j.id where j.job_type='FIPE_DISCOVERY' and j.input->>'mmvId'=p.mmv_id::text order by j.created_at desc limit 1) fipe_last
from p order by brand,p.id;
