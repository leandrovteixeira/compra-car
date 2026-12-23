-- QA 28L. Compare catalog identity, not only active MY associations.
create function public.qa_s28l_identity_key(label text)
returns text language sql immutable strict set search_path='' as $$
 select nullif(btrim(regexp_replace(upper(label),'[[:space:]]+',' ','g')),'')
$$;

create function public.qa_s28l_catalog_max(mid uuid)
returns integer language sql stable set search_path='' as $$
 select max(known.yr)::int from (
  select y.model_year yr from public.catalog_mmv_model_years y where y.mmv_id=mid
  union all
  select p.model_year from public.products p where p.mmv_id=mid
  union all
  select p.model_year from public.catalog_mmvs m join public.products p on p.mmv_id is null
    and public.qa_s28f_key(p.brand)=public.qa_s28f_key(m.brand)
    and public.qa_s28l_identity_key(p.model)=public.qa_s28l_identity_key(m.model)
    and public.qa_s28l_identity_key(p.version)=public.qa_s28l_identity_key(m.official_version_label)
  where m.id=mid and m.market='BR' and not exists(
   select from public.catalog_mmvs other where other.id<>m.id and other.market=m.market
    and public.qa_s28f_key(other.brand)=public.qa_s28f_key(m.brand)
    and public.qa_s28l_identity_key(other.model)=public.qa_s28l_identity_key(m.model)
    and public.qa_s28l_identity_key(other.official_version_label)=public.qa_s28l_identity_key(m.official_version_label))
 ) known
$$;

-- Only consider authenticated mapping history, including years without a pending candidate.
create function public.qa_s28l_fipe_year_allowed(mid uuid,yr integer)
returns boolean language sql stable set search_path='' as $$
 select coalesce(case when catalog.latest is not null then yr>catalog.latest or (yr=catalog.latest and (
   exists(select from public.catalog_mmv_model_years y where y.mmv_id=mid and y.model_year=yr)
   or exists(select from public.products p where p.mmv_id=mid and p.model_year=yr and p.is_active)
  )) end,yr=(
   select max(h.model_year) from public.catalog_mmv_fipe_mappings a
   join public.catalog_mmvs m on m.id=a.mmv_id
   join public.agent_fipe_valuation_history h on h.fipe_code=a.fipe_code
   where a.mmv_id=mid and a.status='CONFIRMED'
     and h.model_year between 2001 and least(h.reference_year+1,2100)
     and h.reference_month between 1 and 12 and h.valuation_brl>0 and h.source_url like 'https://%'
     and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
     and public.qa_s28l_identity_key(h.fipe_model_label)=public.qa_s28l_identity_key(a.fipe_model_label)
     and not public.qa_s28g_niro_variant_conflict(mid,a.fipe_code)
  ),false)
 from (select public.qa_s28l_catalog_max(mid) latest) catalog
$$;
revoke all on function public.qa_s28l_identity_key(text), public.qa_s28l_catalog_max(uuid),
 public.qa_s28l_fipe_year_allowed(uuid,integer) from public,anon,authenticated;
grant execute on function public.qa_s28l_identity_key(text), public.qa_s28l_catalog_max(uuid),
 public.qa_s28l_fipe_year_allowed(uuid,integer) to service_role;

-- Only reuse a unique provider path already evidenced for this exact confirmed code and a catalogued MY.
create function public.qa_s28l_fipe_monitor(mid uuid)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('brand',m.brand,'code',a.fipe_code,'label',a.fipe_model_label,
  'path',min(substring(h.source_url from '(/cars/brands/[0-9]+/models/[0-9]+/years)/')),
  'latest',public.qa_s28l_catalog_max(m.id))
 from public.catalog_mmvs m join public.catalog_mmv_fipe_mappings a on a.mmv_id=m.id and a.status='CONFIRMED'
 join public.agent_fipe_valuation_history h on h.fipe_code=a.fipe_code
 join public.catalog_mmv_model_years y on y.mmv_id=m.id and y.model_year=h.model_year
 where m.id=mid and m.market='BR' and m.status='ACTIVE'
  and h.source_provider='parallelum-v2' and h.valuation_brl>0
  and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2/cars/brands/[0-9]+/models/[0-9]+/years/'||h.model_year||'-[0-9]+$')
  and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
  and public.qa_s28l_identity_key(h.fipe_model_label)=public.qa_s28l_identity_key(a.fipe_model_label)
  and not public.qa_s28g_niro_variant_conflict(m.id,a.fipe_code)
  and not exists(select from public.catalog_mmv_fipe_mappings other where other.status='CONFIRMED'
   and ((other.mmv_id=m.id and other.fipe_code<>a.fipe_code) or (other.fipe_code=a.fipe_code and other.mmv_id<>m.id)))
  and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id=m.id and c.decision in ('PENDING','DEFER'))
 group by m.id,m.brand,a.fipe_code,a.fipe_model_label
 having count(distinct split_part(h.source_url,'/years/',1))=1
$$;
revoke all on function public.qa_s28l_fipe_monitor(uuid) from public,anon,authenticated;
grant execute on function public.qa_s28l_fipe_monitor(uuid) to service_role;
do $patch$
declare src text:=pg_get_functiondef('public.s26_stage_fipe_model_years()'::regprocedure);
begin
 if strpos(src,$old$AND v.model_year BETWEEN 2001 AND 2100$old$)=0 then raise exception 'DRIFT s26_stage_fipe_model_years()';end if;
 src:=replace(src,$old$AND v.model_year BETWEEN 2001 AND 2100$old$,$new$AND v.model_year BETWEEN 2001 AND least(2100,v.reference_year+1)
   AND v.valuation_brl>0 AND v.reference_month BETWEEN 1 AND 12 AND v.source_url like 'https://%'
   AND public.qa_s28l_fipe_year_allowed(m.mmv_id,v.model_year)
   AND public.qa_s28l_identity_key(v.fipe_model_label)=public.qa_s28l_identity_key(m.fipe_model_label)
   AND EXISTS (SELECT FROM public.catalog_mmvs cm WHERE cm.id=m.mmv_id
     AND public.qa_s28f_key(cm.brand)=public.qa_s28f_key(v.manufacturer_label))$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.agent_fipe_on_confirmed_mapping()'::regprocedure);
begin
 if strpos(src,$old$where o->>'mmv'=new.mmv_id::text
       and not exists$old$)=0 then raise exception 'DRIFT agent_fipe_on_confirmed_mapping()';end if;
 src:=replace(src,$old$where o->>'mmv'=new.mmv_id::text
       and not exists$old$,$new$where o->>'mmv'=new.mmv_id::text
       and public.qa_s28l_fipe_year_allowed(new.mmv_id,new.model_year_hint)
       and not exists$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28k_fipe_years()'::regprocedure);
begin
 if strpos(src,$old$and c.model_year between 2001 and c.reference_year+1$old$)=0 then raise exception 'DRIFT qa_s28k_fipe_years()';end if;
 src:=replace(src,$old$and c.model_year between 2001 and c.reference_year+1$old$,$new$and public.qa_s28l_fipe_year_allowed(m.id,c.model_year)
 and c.model_year between 2001 and least(2100,c.reference_year+1)$new$);
 if strpos(src,$old$ and regexp_replace(upper(trim(a.fipe_model_label)),'[[:space:]]+',' ','g')=
     regexp_replace(upper(trim(m.model)||' '||trim(m.official_version_label)),'[[:space:]]+',' ','g')
$old$)=0 then raise exception 'DRIFT qa_s28k_fipe_years()';end if;
 src:=replace(src,$old$ and regexp_replace(upper(trim(a.fipe_model_label)),'[[:space:]]+',' ','g')=
     regexp_replace(upper(trim(m.model)||' '||trim(m.official_version_label)),'[[:space:]]+',' ','g')
$old$,$new$ and (regexp_replace(upper(trim(a.fipe_model_label)),'[[:space:]]+',' ','g')=
     regexp_replace(upper(trim(m.model)||' '||trim(m.official_version_label)),'[[:space:]]+',' ','g') or
   (h.source_provider='parallelum-v2' and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2'||
      (public.qa_s28l_fipe_monitor(m.id)->>'path')||'/'||c.model_year||'-[0-9]+$')
    and a.fipe_code=public.qa_s28l_fipe_monitor(m.id)->>'code'))
$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28f_target(text,uuid)'::regprocedure);
begin
 if strpos(src,$old$if stage='PRODUCT_YEAR' then$old$)=0 then raise exception 'DRIFT qa_s28f_target(text,uuid)';end if;
 src:=replace(src,$old$if stage='PRODUCT_YEAR' then$old$,$new$if stage='PRODUCT_YEAR' then
   if not public.qa_s28l_fipe_year_allowed(mid,yr) then return null;end if;$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28f_execute(uuid,timestamptz)'::regprocedure);
begin
 if strpos(src,$old$method:='OFFICIAL_FIPE_AND_EXISTING_PRODUCT';$old$)=0 then raise exception 'DRIFT qa_s28f_execute(uuid,timestamptz)';end if;
 src:=replace(src,$old$method:='OFFICIAL_FIPE_AND_EXISTING_PRODUCT';$old$,$new$method:='OFFICIAL_FIPE_AND_EXISTING_PRODUCT';
   if not public.qa_s28l_fipe_year_allowed(mid,(o->>'year')::integer) then raise exception 'FIPE_MY_HISTORY_ONLY';end if;$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_stage_fipe_review_findings(text)'::regprocedure);
begin
 if strpos(src,$old$if not exists(
   select 1 from public.agent_fipe_mapping_candidates c$old$)=0 then raise exception 'DRIFT qa_stage_fipe_review_findings(text)';end if;
 src:=replace(src,$old$if not exists(
   select 1 from public.agent_fipe_mapping_candidates c$old$,$new$if v_scope is null then
   select m.id into v_scope from public.agent_jobs j join public.catalog_mmvs m on m.id::text=j.input->>'mmvId'
    where j.market='BR' and j.brand=p_brand and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
     and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and public.qa_s28l_fipe_monitor(m.id) is not null
    order by j.claimed_at desc limit 1;
 end if;
 -- Refresh only the running scoped job. Historical valuations stay in history.
 insert into public.agent_fipe_model_year_candidates
   (mmv_id,fipe_code,model_year,reference_year,reference_month,source_url,valuation_brl)
 select distinct on (m.id) m.id,h.fipe_code,h.model_year,h.reference_year,h.reference_month,h.source_url,h.valuation_brl
 from public.agent_jobs j join public.catalog_mmvs m on m.id::text=j.input->>'mmvId'
 cross join lateral (select public.qa_s28l_fipe_monitor(m.id) proof) mon
 join public.agent_fipe_valuation_history h on h.fipe_code=mon.proof->>'code'
 where j.status='RUNNING' and j.job_type='FIPE_DISCOVERY' and j.market='BR' and j.brand=p_brand and m.brand=j.brand
  and (v_scope is null or m.id=v_scope) and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
  and h.source_provider='parallelum-v2' and h.valuation_brl>0 and h.reference_month between 1 and 12
  and h.model_year between 2001 and least(h.reference_year+1,2100)
  and h.model_year>(mon.proof->>'latest')::int
  and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
  and public.qa_s28l_identity_key(h.fipe_model_label)=public.qa_s28l_identity_key(mon.proof->>'label')
  and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2'||(mon.proof->>'path')||'/'||h.model_year||'-[0-9]+$')
 order by m.id,h.model_year desc,h.reference_year desc,h.reference_month desc,h.id desc
 on conflict(mmv_id,model_year) do nothing;
 if not exists(
   select 1 from public.agent_fipe_mapping_candidates c$new$);
 if strpos(src,$old$and mp.fipe_code=c.fipe_code and mp.status='CONFIRMED'$old$)=0 then raise exception 'DRIFT qa_stage_fipe_review_findings(text)';end if;
 src:=replace(src,$old$and mp.fipe_code=c.fipe_code and mp.status='CONFIRMED'$old$,$new$and mp.fipe_code=c.fipe_code and mp.status='CONFIRMED'
    and public.qa_s28l_fipe_year_allowed(c.mmv_id,c.model_year)
    and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=c.mmv_id and y.model_year=c.model_year)
    and not exists(select from public.qa_s28k_fipe_years() auto_year where auto_year.candidate=c.id)$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.s27_stage_fipe_my_review(uuid)'::regprocedure);
begin
 if strpos(src,$old$if exists(select 1 from public.catalog_mmv_model_years my$old$)=0 then raise exception 'DRIFT s27_stage_fipe_my_review(uuid)';end if;
 src:=replace(src,$old$if exists(select 1 from public.catalog_mmv_model_years my$old$,$new$if not public.qa_s28l_fipe_year_allowed(c.mmv_id,c.model_year) then raise exception 'FIPE_MY_HISTORY_ONLY';end if;
 if exists(select 1 from public.catalog_mmv_model_years my$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_sync_fipe_reviews()'::regprocedure);
begin
 if strpos(src,$old$select id into existing_id from public.catalog_mmv_model_years$old$)=0 then raise exception 'DRIFT qa_sync_fipe_reviews()';end if;
 src:=replace(src,$old$select id into existing_id from public.catalog_mmv_model_years$old$,$new$perform 1 from public.catalog_mmvs where id=v_candidate.mmv_id for update;
     if not public.qa_s28l_fipe_year_allowed(v_candidate.mmv_id,v_candidate.model_year)
       then raise exception 'FIPE_MY_HISTORY_ONLY';end if;
     select id into existing_id from public.catalog_mmv_model_years$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.apply_catalog_mmv_model_year(uuid,uuid,jsonb,text)'::regprocedure);
begin
 if strpos(src,$old$if not found then raise exception 'PRODUCT_YEAR_MMV_REQUIRED'; end if;$old$)=0 then raise exception 'DRIFT apply_catalog_mmv_model_year(uuid,uuid,jsonb,text)';end if;
 src:=replace(src,$old$if not found then raise exception 'PRODUCT_YEAR_MMV_REQUIRED'; end if;$old$,$new$if not found then raise exception 'PRODUCT_YEAR_MMV_REQUIRED'; end if;
  perform 1 from public.catalog_mmvs where id=mmv.id for update;
  if v_model_year < public.qa_s28l_catalog_max(mmv.id) then
    raise exception 'PRODUCT_YEAR_HISTORY_ONLY';
  end if;
  if f.payload->>'source'='FIPE' or f.payload ? 'fipeCandidateId' or f.proposal ? 'fipeCode'
     or exists(select from public.agent_evidence ae where ae.finding_id=f.id and ae.source_type='FIPE') then
    if not public.qa_s28l_fipe_year_allowed(mmv.id,v_model_year) then raise exception 'FIPE_MY_HISTORY_ONLY';end if;
    if v_model_year=public.qa_s28l_catalog_max(mmv.id) then
      select * into applied from public.catalog_mmv_model_years y where y.mmv_id=mmv.id and y.model_year=v_model_year
        order by y.id limit 1;
      if not found then raise exception 'FIPE_MY_EXISTING_PRODUCT';end if;
      return next applied;
      return;
    end if;
  end if;$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28k_dependencies(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$-- Never merge a differently scoped product or infer a production year.$old$)=0 then raise exception 'DRIFT qa_s28k_dependencies(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$-- Never merge a differently scoped product or infer a production year.$old$,$new$-- Revalidate under the MMV lock, including historical and unlinked identities.
   if x.yr<=public.qa_s28l_catalog_max(m.id) then continue;end if;$new$);
 execute src;
end $patch$;
