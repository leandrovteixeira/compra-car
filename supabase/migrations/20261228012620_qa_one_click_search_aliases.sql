create or replace function public.qa_reconciliation_catalog_search(p_identity jsonb,p_query text default '') returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare canonical jsonb;items jsonb;lvl text:=case when nullif(btrim(p_identity->>'version'),'') is null then 'MM' else 'MMV' end;
begin
 if length(coalesce(p_query,''))>160 then raise exception 'MMV_SEARCH_INVALID';end if;
 canonical:=public.qa_canonical_identity_search(p_identity,'');
 with candidates as (
  select v.id,0 source_rank,v.brand,v.model,v.official_version_label version,null::integer model_year,
   'CANONICAL_MMV'::text kind,null::text token,
   exists(select from jsonb_array_elements(canonical->'matches')x where x->>'id'=v.id::text and x->>'compatible'='true') compatible
  from public.catalog_mmvs v where lvl='MMV' and v.status='ACTIVE' and v.official_version_label is not null
   and (case when nullif(btrim(p_query),'') is null then public.qa_s28f_key(v.brand)=public.qa_s28f_key(p_identity->>'brand')
    and public.qa_legacy_mmv_label(v.model)=public.qa_legacy_mmv_label(p_identity->>'model')
    else not exists(select from regexp_split_to_table(public.qa_legacy_mmv_label(p_query),'\s+') term
      where position(term in public.qa_legacy_mmv_label(concat_ws(' ',v.brand,v.model,v.official_version_label)))=0)
     or exists(select from public.mmv_aliases a where a.canonical_mmv_id=v.id and a.status='CONFIRMED'
      and not exists(select from regexp_split_to_table(public.qa_legacy_mmv_label(p_query),'\s+') term
       where position(term in public.qa_legacy_mmv_label(concat_ws(' ',v.brand,v.model,a.alias)))=0)) end)
  union all
  select public.qa_reconciliation_record_id(p.id),1,p.brand,p.model,p.version,p.model_year,'CATALOG_RECORD',md5(to_jsonb(p)::text),
   public.qa_s28f_key(p.brand)=public.qa_s28f_key(p_identity->>'brand')
    and public.qa_legacy_mmv_label(p.model)=public.qa_legacy_mmv_label(p_identity->>'model')
    and public.qa_legacy_mmv_label(p.version)=public.qa_legacy_mmv_label(p_identity->>'version')
  from public.products p where lvl='MMV'
   and (case when nullif(btrim(p_query),'') is null then public.qa_s28f_key(p.brand)=public.qa_s28f_key(p_identity->>'brand')
    and public.qa_legacy_mmv_label(p.model)=public.qa_legacy_mmv_label(p_identity->>'model')
    else not exists(select from regexp_split_to_table(public.qa_legacy_mmv_label(p_query),'\s+') term
      where position(term in public.qa_legacy_mmv_label(concat_ws(' ',p.brand,p.model,p.version,p.model_year)))=0) end)
  union all
  select m.id,0,m.brand,m.model,'',null,'CANONICAL_MM',null,
   exists(select from jsonb_array_elements(canonical->'matches')x where x->>'id'=m.id::text and x->>'compatible'='true')
  from public.catalog_models m where lvl='MM' and m.status='ACTIVE'
   and (case when nullif(btrim(p_query),'') is null then public.qa_s28f_key(m.brand)=public.qa_s28f_key(p_identity->>'brand')
    else not exists(select from regexp_split_to_table(public.qa_legacy_mmv_label(p_query),'\s+') term
      where position(term in public.qa_legacy_mmv_label(concat_ws(' ',m.brand,m.model)))=0)
     or exists(select from public.qa_canonical_model_aliases a where a.model_id=m.id and a.status='CONFIRMED'
      and not exists(select from regexp_split_to_table(public.qa_legacy_mmv_label(p_query),'\s+') term
       where position(term in public.qa_legacy_mmv_label(concat_ws(' ',m.brand,a.alias)))=0)) end)
 ), bounded as(select * from candidates order by compatible desc,source_rank,brand,model,version,model_year,id limit 30)
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'kind',kind,'level',lvl,'brand',brand,'model',model,'version',version,
  'modelYear',model_year,'selectionToken',token,'powertrain',null,'propulsion',null,'bodyStyle',null,'compatible',compatible,
  'match',case when compatible then 'EXACT' else 'POSSIBLE_DUPLICATE' end,'differences','{}'::jsonb)
  order by compatible desc,source_rank,brand,model,version,model_year,id),'[]') into items from bounded;
 return jsonb_build_object('status',canonical->>'status','level',lvl,'matches',items);
end $$;

notify pgrst,'reload schema';
