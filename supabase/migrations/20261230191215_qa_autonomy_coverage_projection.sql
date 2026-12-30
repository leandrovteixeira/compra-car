-- Read-only operational projection: facts are not documentary validation or completion claims.
create function public.qa_autonomy_coverage() returns jsonb language sql stable security definer set search_path='' as $fn$
 with policy as materialized(select * from public.qa_execution_policy_revisions order by version desc limit 1),
 scope as materialized(select pr.* from public.products pr cross join policy p where pr.is_active
  and p.profiles#>>array['brandControls',public.qa_s28f_key(pr.brand),'enabled']='true'),
 targets as materialized(select * from scope order by brand,model,version,model_year,id limit 200),
 facts as(select pr.id,pr.brand,pr.model,pr.version,pr.model_year,
  exists(select from public.catalog_models m where m.market='BR' and m.status='ACTIVE'
   and public.qa_s28f_key(m.brand)=public.qa_s28f_key(pr.brand) and public.qa_s28f_key(m.model)=public.qa_s28f_key(pr.model)) as mm,
  exists(select from public.catalog_mmvs m where m.id=pr.mmv_id and m.status='ACTIVE') as mmv,
  exists(select from public.catalog_mmv_fipe_mappings f where f.mmv_id=pr.mmv_id and f.status='CONFIRMED') as fipe,
  exists(select from public.catalog_mmv_model_years y where y.mmv_id=pr.mmv_id and y.model_year=pr.model_year and y.status='ACTIVE') as my,
  exists(select from public.product_public_prices pp where pp.product_id=pr.id and pp.status='published') as published_price,
  exists(select from public.vw_current_product_public_prices pp where pp.product_id=pr.id and pp.is_current) as current_price,
  (select count(*) from public.product_specs s where s.product_id=pr.id) as spec_values,
  (select jsonb_build_object('status',c.status,'reason',c.status_reason,'confirmed',c.confirmed_count,'pending',c.pending_count,'inherited',c.inherited_count)
   from public.agent_spec_coverage c where c.product_id=pr.id and c.model_year=pr.model_year) as spec_coverage,
  (select r.next_at from public.qa_legacy_mmv_reconciliations r where r.product_id=pr.id) as identity_retry_at,
  (select r.outcome from public.qa_legacy_mmv_reconciliations r where r.product_id=pr.id) as identity_outcome,
  (select min(w.next_at) from public.qa_s28e_windows w where w.brand=public.qa_s28f_key(pr.brand)
    and w.agent in('MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE')) as scheduled_reassessment_at
 from targets pr)
 select jsonb_build_object('revision','AUTONOMY_COVERAGE_V1','policyVersion',p.version,'observedAt',now(),
 'total',(select count(*) from scope),'truncated',(select count(*) from scope)>200,
 'products',coalesce((select jsonb_agg(to_jsonb(f) order by brand,model,version,model_year,id) from facts f),'[]'::jsonb)) from policy p;
$fn$;
revoke all on function public.qa_autonomy_coverage() from public,anon,authenticated;
grant execute on function public.qa_autonomy_coverage() to service_role;
