CREATE OR REPLACE FUNCTION public.qa_review_context(f agent_findings)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare mid text:=coalesce(f.subject->>'mmvId',f.proposal->>'mmvId');pid text:=coalesce(f.subject->>'productId',f.proposal->>'productId');
 v_brand text:=public.qa_s28f_key(f.subject->>'brand');v_model text:=lower(f.subject->>'model');
 v_version text:=lower(coalesce(f.subject->>'officialVersionLabel',f.subject->>'version',f.subject->>'trim'));
 yr text:=coalesce(f.subject->>'modelYear',f.proposal->>'modelYear');snapshot jsonb;resolved boolean:=false;keys text[];
begin
 select coalesce(array_agg(value->>'identityKey')filter(where value->>'identityKey' is not null),'{}') into keys
 from jsonb_array_elements(case when jsonb_typeof(f.proposal->'identities')='array' then f.proposal->'identities' else '[]' end);
 snapshot:=jsonb_build_object(
  'mmvs',(select coalesce(jsonb_agg(jsonb_build_array(m.id,m.identity_key,m.status,m.model,m.official_version_label,m.propulsion,m.powertrain_label)order by m.id),'[]')
    from public.catalog_mmvs m where m.id::text=mid or m.identity_key=any(keys) or
     (mid is null and public.qa_s28f_key(m.brand)=v_brand and lower(m.model)=v_model and(v_version is null or lower(m.official_version_label)=v_version))),
  'years',(select coalesce(jsonb_agg(jsonb_build_array(y.mmv_id,y.model_year,y.status)order by y.mmv_id,y.model_year),'[]')
    from public.catalog_mmv_model_years y where y.mmv_id::text=mid and(yr is null or y.model_year::text=yr)),
  'products',(select coalesce(jsonb_agg(jsonb_build_array(p.id,p.mmv_id,p.brand,p.model,p.version,p.model_year,p.is_active,p.is_public)order by p.id),'[]')
    from public.products p where p.id::text=pid or(pid is null and mid is not null and p.mmv_id::text=mid and(yr is null or p.model_year::text=yr))),
  'specs',(select coalesce(jsonb_agg(jsonb_build_array(s.product_id,s.equipment_id,s.value,s.is_present,s.input_unit)order by s.product_id,s.equipment_id,s.id),'[]')
    from public.product_specs s where s.product_id::text=pid),
  'prices',(select coalesce(jsonb_agg(to_jsonb(p)-array['created_at','updated_at','published_at','published_by'] order by p.id),'[]')
    from public.product_public_prices p where p.product_id::text=pid),
  'fipe',(select coalesce(jsonb_agg(jsonb_build_array(m.mmv_id,m.fipe_code,m.status,m.model_year_hint)order by m.id),'[]')
    from public.catalog_mmv_fipe_mappings m where m.mmv_id::text=mid));
 if f.finding_type in('NEW_PRODUCT_YEAR','NEW_MODEL_YEAR') then
  resolved:=exists(select from public.catalog_mmv_model_years y where y.mmv_id::text=mid and y.model_year::text=yr and y.status='ACTIVE');
 elsif f.finding_type in('NEW_MODEL','NEW_VERSION') and cardinality(keys)>0 then
  resolved:=not exists(select from unnest(keys)k where not exists(select from public.catalog_mmvs m where m.identity_key=k and m.status='ACTIVE'));
 elsif f.finding_type in('FIPE_MAPPING_CANDIDATE','FIPE_MAPPING') then
  resolved:=exists(select from public.catalog_mmv_fipe_mappings m where m.mmv_id::text=mid and m.fipe_code=f.proposal->>'fipeCode' and m.status='CONFIRMED');
 end if;
 return jsonb_build_object('fingerprint',md5(snapshot::text),'resolved',resolved);
end $function$
