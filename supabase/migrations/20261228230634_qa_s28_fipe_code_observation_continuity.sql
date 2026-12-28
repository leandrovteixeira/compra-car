-- A confirmed mapping is scoped to its MMV; FIPE codes are not commercially exclusive.
create or replace function public.qa_s28l_fipe_monitor(mid uuid) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('brand',m.brand,'code',a.fipe_code,'label',a.fipe_model_label,
  'path','/cars/'||a.fipe_code||'/years','latest',public.qa_s28l_catalog_max(m.id))
 from public.catalog_mmvs m join public.catalog_mmv_fipe_mappings a on a.mmv_id=m.id and a.status='CONFIRMED'
 join public.agent_fipe_valuation_history h on h.fipe_code=a.fipe_code
 join public.catalog_mmv_model_years y on y.mmv_id=m.id and y.model_year=h.model_year
 where m.id=mid and m.market='BR' and m.status='ACTIVE'
  and h.source_provider='parallelum-v2' and h.valuation_brl>0
  and (h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2/cars/brands/[0-9]+/models/[0-9]+/years/'||h.model_year||'-[0-9]+$')
   or h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2/cars/'||a.fipe_code||'/years/'||h.model_year||'-[0-9]+$'))
  and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
  and public.qa_s28l_identity_key(h.fipe_model_label)=public.qa_s28l_identity_key(a.fipe_model_label)
  and not public.qa_s28g_niro_variant_conflict(m.id,a.fipe_code)
  and not exists(select from public.catalog_mmv_fipe_mappings other where other.status='CONFIRMED'
   and other.mmv_id=m.id and other.fipe_code<>a.fipe_code)
  and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id=m.id and c.decision in('PENDING','DEFER'))
 group by m.id,m.brand,a.fipe_code,a.fipe_model_label
$$;

-- An explicit human mapping decision can resolve a generic commercial label;
-- MY/fuel/brand observations and forward-only rules still have to match.
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.qa_s28k_fipe_years()'::regprocedure);
 anchor:=$old$and a.fipe_code=public.qa_s28l_fipe_monitor(m.id)->>'code'))$old$;
 if strpos(src,anchor)=0 then raise exception 'FIPE_YEAR_EQUIVALENCE_DRIFT';end if;
 src:=replace(src,anchor,$new$and a.fipe_code=public.qa_s28l_fipe_monitor(m.id)->>'code') or exists(
   select from public.agent_fipe_mapping_candidates accepted
   where accepted.mmv_id=m.id and accepted.fipe_code=a.fipe_code and accepted.decision='ACCEPT'
    and accepted.reviewed_by is not null and accepted.reviewed_at is not null
    and accepted.source_url=h.source_url and accepted.provider='parallelum-v2'
    and accepted.evidence->>'modelYear'=c.model_year::text
    and accepted.evidence->>'commercialVersion'=m.official_version_label
    and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2/cars/'||a.fipe_code||'/years/'||c.model_year||'-[0-9]+$')))$new$);
 anchor:=$old$and ((other.mmv_id=m.id and other.fipe_code<>a.fipe_code) or (other.fipe_code=a.fipe_code and other.mmv_id<>m.id))$old$;
 if strpos(src,anchor)=0 then raise exception 'FIPE_SHARED_CODE_GUARD_DRIFT';end if;
 execute replace(src,anchor,'and other.mmv_id=m.id and other.fipe_code<>a.fipe_code');
end $$;


