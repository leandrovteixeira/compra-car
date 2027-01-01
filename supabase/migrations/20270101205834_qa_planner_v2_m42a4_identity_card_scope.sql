-- One canonical scope predicate shared by inspection and admission. No paid request is duplicated.
set local lock_timeout='2s';set local statement_timeout='8s';
create function bootsy_planner_v2.identity_card_scope_matches(o bootsy_planner_v2.obligations,c jsonb) returns boolean
language sql stable security definer set search_path='' as $f$
 select coalesce(case
 when o.entity_ref->>'kind'='BRAND' and o.goal='DISCOVER_MODELS' then
  nullif(btrim(c#>>'{option,model}'),'') is not null and not exists(
   select from public.catalog_models m where m.market=o.entity_ref->>'market'
    and public.qa_s28f_key(m.brand)=public.qa_s28f_key(o.entity_ref->>'brand')
    and public.qa_legacy_mmv_label(m.model)=public.qa_legacy_mmv_label(c#>>'{option,model}'))
 when o.entity_ref->>'kind'='MM' and o.goal='DISCOVER_MMVS' then
  nullif(btrim(c#>>'{option,version}'),'') is not null and exists(
   select from public.catalog_models m where m.id::text=o.entity_ref->>'id' and m.status='ACTIVE'
    and m.market=o.entity_ref->>'market' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(o.entity_ref->>'brand')
    and public.qa_legacy_mmv_label(m.model)=public.qa_legacy_mmv_label(c#>>'{option,model}')
    and not exists(select from public.catalog_mmvs v where v.market=m.market
     and public.qa_s28f_key(v.brand)=public.qa_s28f_key(m.brand)
     and (v.model_id=m.id or public.qa_legacy_mmv_label(v.model)=public.qa_legacy_mmv_label(m.model))
     and public.qa_legacy_mmv_label(v.official_version_label)=public.qa_legacy_mmv_label(c#>>'{option,version}')))
 else false end,false)
$f$;
revoke all on function bootsy_planner_v2.identity_card_scope_matches(bootsy_planner_v2.obligations,jsonb) from public,anon,authenticated,service_role;
do $patch$ declare signature text;d text;needle text:=
 'where o.entity_ref->>''kind''=''BRAND'' or upper(x#>>''{option,model}'')=upper(model_label)';
begin
 foreach signature in array array[
  'bootsy_planner_v2.read_candidate_request(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)',
  'bootsy_planner_v2.build_execution_job(bootsy_planner_v2.obligations,public.qa_execution_policy_revisions)'] loop
  d:=pg_get_functiondef(signature::regprocedure);
  if position(needle in d)=0 then raise exception 'M44_IDENTITY_CARD_SCOPE_DRIFT %',signature;end if;
  execute replace(d,needle,'where bootsy_planner_v2.identity_card_scope_matches(o,x)');
 end loop;
end $patch$;
