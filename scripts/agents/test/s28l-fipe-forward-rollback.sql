-- QA only. Isolate the real selection and insert statements from all persisted tables and sequences.
begin;
set local search_path=public;
do $copy$
declare rel text; fn text; src text;
 names constant text[]:=array['products','catalog_mmvs','catalog_mmv_model_years','catalog_mmv_fipe_mappings',
  'agent_fipe_valuation_history','agent_fipe_model_year_candidates','agent_jobs','agent_runs','agent_findings',
  'agent_evidence','agent_dependency_nodes','agent_dependency_events','qa_budget_policy'];
begin
 foreach rel in array names loop
  execute format('create temp table %I as select * from public.%I with no data',rel,rel);
 end loop;
 foreach fn in array array['qa_s28l_catalog_max(uuid)','qa_s28l_fipe_year_allowed(uuid,integer)',
  'qa_s28l_fipe_monitor(uuid)','s26_stage_fipe_model_years()','qa_s28k_fipe_years()',
  'qa_s28k_dependencies(public.qa_execution_policy_revisions)'] loop
   src:=pg_get_functiondef(('public.'||fn)::regprocedure);
   src:=replace(src,'FUNCTION public.','FUNCTION pg_temp.');
   foreach rel in array names||array['qa_s28l_catalog_max','qa_s28l_fipe_year_allowed','qa_s28l_fipe_monitor','qa_s28k_fipe_years'] loop
    src:=replace(src,'public.'||rel,'pg_temp.'||rel);
   end loop;
   src:=replace(src,'not public.qa_s28e_open(p,j)','false');
   src:=replace(src,'perform public.complete_agent_job(j.id,rid);','update pg_temp.agent_jobs set status=''COMPLETED'',run_id=rid where id=j.id;');
   src:=replace(src,'hashtextextended(''qa_s28e_claim''','hashtextextended(''regression_28l''');
   if src ~* '(insert into|update|delete from) public[.]' or src like '%public.complete_agent_job%' then
    raise exception 'Unexpected real writer';end if;
   execute src;
 end loop;
end $copy$;
alter table pg_temp.agent_fipe_model_year_candidates add unique(mmv_id,model_year), alter id set default gen_random_uuid(), alter decision set default 'PENDING';
alter table pg_temp.agent_jobs alter id set default gen_random_uuid();
alter table pg_temp.agent_dependency_nodes add unique(node_key);
alter table pg_temp.catalog_mmv_model_years alter id set default gen_random_uuid();
alter table pg_temp.products alter id set default 2001;
do $cases$
declare mid uuid; policy public.qa_execution_policy_revisions; original public.products;
begin
 select * into strict policy from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict original from public.products where id=1240;
 mid:=original.mmv_id;
 insert into pg_temp.catalog_mmvs select * from public.catalog_mmvs where id=mid;
 insert into pg_temp.catalog_mmv_fipe_mappings select * from public.catalog_mmv_fipe_mappings where mmv_id=mid and status='CONFIRMED';
 insert into pg_temp.agent_fipe_valuation_history select * from public.agent_fipe_valuation_history
  where fipe_code='017106-9' and model_year in (2026,2027);
 insert into pg_temp.products select original.*;
 insert into pg_temp.catalog_mmv_model_years select * from public.catalog_mmv_model_years where mmv_id=mid and model_year=2027;
 insert into pg_temp.agent_fipe_model_year_candidates select * from public.agent_fipe_model_year_candidates
  where mmv_id=mid and model_year=2026;
 if pg_temp.qa_s28l_catalog_max(mid) is distinct from 2027 or pg_temp.qa_s28l_fipe_year_allowed(mid,2026)
  or pg_temp.s26_stage_fipe_model_years()<>0 then raise exception 'retroactive or duplicate candidate';end if;
 perform pg_temp.qa_s28k_dependencies(policy);
 if exists(select from pg_temp.agent_jobs) or (select count(*) from pg_temp.products)<>1 then raise exception 'existing MY';end if;
 insert into pg_temp.agent_fipe_valuation_history(id,fipe_code,model_year,reference_year,reference_month,source_url,
   valuation_brl,manufacturer_label,fipe_model_label,source_provider,fetched_at)
   select -1,fipe_code,2028,2027,1,replace(source_url,'2027-','2028-'),valuation_brl,manufacturer_label,fipe_model_label,
    source_provider,now() from pg_temp.agent_fipe_valuation_history where model_year=2027 limit 1;
 if pg_temp.s26_stage_fipe_model_years()<>1 then raise exception '2028 not staged';end if;
 for i in 1..2 loop perform pg_temp.qa_s28k_dependencies(policy);end loop;
 if (select count(*) from pg_temp.products)<>2 or (select count(*) from pg_temp.catalog_mmv_model_years)<>2
  or (select count(*) from pg_temp.agent_jobs where status='COMPLETED')<>1
  or not exists(select from pg_temp.products where mmv_id=mid and model_year=2028 and is_active and not is_public)
  or not exists(select from pg_temp.products p where to_jsonb(p)=to_jsonb(original))
  or not exists(select from pg_temp.agent_fipe_valuation_history where model_year=2026)
 then raise exception '2028 materialization, preservation or repeat failed';end if;
 truncate pg_temp.catalog_mmv_model_years,pg_temp.agent_fipe_model_year_candidates,pg_temp.products,pg_temp.agent_jobs,
  pg_temp.agent_dependency_nodes,pg_temp.agent_dependency_events;
 update pg_temp.agent_fipe_valuation_history set model_year=2025 where id=-1;
 -- Seed an exact display label for first discovery without a previous provider path.
 update pg_temp.catalog_mmv_fipe_mappings set fipe_model_label=original.model||' '||original.version;
 update pg_temp.agent_fipe_valuation_history set fipe_model_label=original.model||' '||original.version;
 if pg_temp.s26_stage_fipe_model_years()<>1 or pg_temp.s26_stage_fipe_model_years()<>0 then raise exception 'initial staging';end if;
 for i in 1..2 loop perform pg_temp.qa_s28k_dependencies(policy);end loop;
 if (select array_agg(model_year::integer) from pg_temp.products) is distinct from array[2027]
 or (select array_agg(model_year::integer) from pg_temp.catalog_mmv_model_years) is distinct from array[2027]
 then raise exception 'initial multi-year import';end if;
 truncate pg_temp.catalog_mmv_model_years,pg_temp.agent_fipe_model_year_candidates;
 update pg_temp.products set is_active=false,model_year=2029;
 if pg_temp.qa_s28l_catalog_max(mid) is distinct from 2029 then raise exception 'inactive linked product';end if;
 update pg_temp.products set mmv_id=null,version=lower('  '||version||'  ');
 if pg_temp.qa_s28l_catalog_max(mid) is distinct from 2029 or pg_temp.s26_stage_fipe_model_years()<>0
 then raise exception 'unlinked product';end if;
 update pg_temp.products set version=version||' limited';
 if pg_temp.qa_s28l_catalog_max(mid) is not null then raise exception 'different version';end if;
end $cases$;
select '28L PASS' as regression;
rollback;
