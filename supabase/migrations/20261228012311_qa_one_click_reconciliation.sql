-- QA ONLY. Product decision: one operator action, backend reconciliation.
set local lock_timeout='10s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
set local lock_timeout='3s';

create function public.qa_reconciliation_record_id(p_id bigint) returns uuid
language sql immutable strict set search_path='' as $$ select md5('qa-catalog-record:'||p_id::text)::uuid $$;
create unique index qa_reconciliation_record_lookup on public.products((md5('qa-catalog-record:'||id::text)::uuid));

-- Stable selection handles conceal storage distinctions; the row token prevents stale selection.
create function public.qa_reconciliation_catalog_search(p_identity jsonb,p_query text default '') returns jsonb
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
      where position(term in public.qa_legacy_mmv_label(concat_ws(' ',v.brand,v.model,v.official_version_label)))=0) end)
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
      where position(term in public.qa_legacy_mmv_label(concat_ws(' ',m.brand,m.model)))=0) end)
 ), bounded as(select * from candidates order by compatible desc,source_rank,brand,model,version,model_year,id limit 30)
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'kind',kind,'level',lvl,'brand',brand,'model',model,'version',version,
  'modelYear',model_year,'selectionToken',token,'powertrain',null,'propulsion',null,'bodyStyle',null,'compatible',compatible,
  'match',case when compatible then 'EXACT' else 'POSSIBLE_DUPLICATE' end,'differences','{}'::jsonb)
  order by compatible desc,source_rank,brand,model,version,model_year,id),'[]') into items from bounded;
 return jsonb_build_object('status',canonical->>'status','level',lvl,'matches',items);
end $$;

create or replace function public.qa_canonical_identity_apply(p_identity jsonb,p_action text,p_target uuid,p_actor uuid,p_source jsonb,p_command uuid)
returns jsonb language plpgsql set search_path='' as $$
declare m public.catalog_models;v public.catalog_mmvs;search jsonb;prior public.qa_canonical_identity_events;receipt jsonb;lvl text;selected public.products;requested_action text:=p_action;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into prior from public.qa_canonical_identity_events where command_id=p_command;
 if found then
  if prior.actor_id<>p_actor or prior.source is distinct from p_source or prior.receipt->'requestedIdentity' is distinct from p_identity
  then raise exception 'MMV_IDEMPOTENCY_CONFLICT';end if;
  return prior.receipt||'{"replayed":true}';
 end if;
 if p_action not in('LINK','CREATE','ENSURE') then raise exception 'MMV_IDENTITY_INVALID';end if;
 lvl:=case when nullif(btrim(p_identity->>'version'),'') is null then 'MM' else 'MMV' end;
 search:=public.qa_canonical_identity_search(p_identity,'');
 if p_action<>'LINK' and (select count(*) from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS'))>1
 then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 if p_action='LINK' and not exists(select from jsonb_array_elements(search->'matches')x where x->>'id'=p_target::text and x->>'compatible'='true') then
  select * into selected from public.products where public.qa_reconciliation_record_id(id)=p_target for update;
  if selected.id is null then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
  if p_source->>'selectionToken' is distinct from md5(to_jsonb(selected)::text) then raise exception 'MMV_REVIEW_STALE';end if;
  if public.qa_s28f_key(selected.brand)<>public.qa_s28f_key(p_identity->>'brand')
   or ((public.qa_legacy_mmv_label(selected.model)<>public.qa_legacy_mmv_label(p_identity->>'model')
    or public.qa_legacy_mmv_label(selected.version)<>public.qa_legacy_mmv_label(p_identity->>'version'))
    and not exists(select from jsonb_array_elements(search->'matches')x where x->>'id'=selected.mmv_id::text and x->>'compatible'='true'))
   then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
  if selected.mmv_id is not null then
   if not exists(select from jsonb_array_elements(search->'matches')x where x->>'id'=selected.mmv_id::text and x->>'compatible'='true')
    then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
   p_target:=selected.mmv_id;
  else p_action:='ENSURE';end if;
  if p_action='ENSURE' and (select count(*) from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS'))>1
   then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 end if;
 if p_action='LINK' and not exists(select from jsonb_array_elements(search->'matches')x where x->>'id'=p_target::text and x->>'compatible'='true')
 then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 m:=public.qa_canonical_model_ensure(p_identity->>'brand',p_identity->>'model',p_source,p_actor);
 perform pg_advisory_xact_lock(hashtextextended(jsonb_build_array('MMV',m.id,public.qa_legacy_mmv_label(p_identity->>'version'))::text,280));
 if lvl='MMV' then
  search:=public.qa_canonical_identity_search(p_identity,'');
   if search->>'status' in('EXACT','ALIAS') and not exists(select from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS'))
  then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
  if p_action='LINK' then select * into strict v from public.catalog_mmvs where id=p_target for update;
  elsif search->>'status' in('EXACT','ALIAS') then
   select * into strict v from public.catalog_mmvs where id=(select (x->>'id')::uuid from jsonb_array_elements(search->'matches')x where x->>'compatible'='true' and x->>'match' in('EXACT','ALIAS') limit 1) for update;
  else
   insert into public.catalog_mmvs(market,identity_key,brand,model,official_version_label,model_id,body_style,powertrain_label,propulsion,
    source_finding_id,last_confirmed_finding_id,created_by)
   values('BR',jsonb_build_array('mmv-current:v3',public.qa_s28f_key(m.brand),public.qa_legacy_mmv_label(m.model),public.qa_legacy_mmv_label(p_identity->>'version'))::text,
    m.brand,m.model,btrim(p_identity->>'version'),m.id,nullif(p_identity->>'bodyStyle',''),nullif(p_identity->>'powertrain',''),nullif(p_identity->>'propulsion',''),
    (p_source->>'findingId')::uuid,(p_source->>'findingId')::uuid,p_actor) returning * into v;
  end if;
 end if;
 receipt:=jsonb_build_object('identityLevel',lvl,'modelId',m.id,'mmvId',v.id,'identityId',case when lvl='MM' then m.id else v.id end,
  'action',requested_action,'requestedIdentity',p_identity,'identity',p_identity,'at',clock_timestamp(),'commandId',p_command);
 insert into public.qa_canonical_identity_events(command_id,actor_id,origin,identity_level,action,model_id,mmv_id,source,receipt)
 values(p_command,p_actor,coalesce(p_source->>'origin','UNKNOWN'),lvl,requested_action,m.id,v.id,p_source,receipt);
 update public.qa_s28e_windows set planner_checkpoint=null,enrichment=enrichment-'hour' where brand=public.qa_s28f_key(m.brand);
 insert into public.qa_legacy_mmv_dirty_brands(brand) values(public.qa_s28f_key(m.brand)) on conflict(brand) do update set changed_at=clock_timestamp();
 return receipt;
end $$;


-- Only exact, unique, unlinked equivalents can be reconciled automatically.
-- Duplicate same-MY legacy records stay pending; no product merge/delete and no MY inference.
create function public.qa_reconciliation_link_equivalents(p_mmv uuid,p_current bigint,p_command uuid) returns jsonb
language plpgsql set search_path='' as $$
declare v public.catalog_mmvs;pr public.products;ids jsonb:='[]';
begin
 select * into strict v from public.catalog_mmvs where id=p_mmv;
 for pr in select * from public.products p where p.mmv_id is null and p.id is distinct from p_current
  and public.qa_s28f_key(p.brand)=public.qa_s28f_key(v.brand)
  and public.qa_legacy_mmv_label(p.model)=public.qa_legacy_mmv_label(v.model)
  and public.qa_legacy_mmv_label(p.version)=public.qa_legacy_mmv_label(v.official_version_label)
  order by p.id limit 10 for update skip locked loop
  if exists(select from public.products p where p.mmv_id=v.id and p.model_year=pr.model_year)
   or (select count(*) from public.products p where public.qa_s28f_key(p.brand)=public.qa_s28f_key(v.brand)
    and public.qa_legacy_mmv_label(p.model)=public.qa_legacy_mmv_label(v.model)
    and public.qa_legacy_mmv_label(p.version)=public.qa_legacy_mmv_label(v.official_version_label) and p.model_year=pr.model_year)>1 then continue;end if;
  update public.products set mmv_id=v.id where id=pr.id;
  ids:=ids||to_jsonb(pr.id::text);
 end loop;
 update public.qa_canonical_identity_events set receipt=receipt||jsonb_build_object('equivalentProductIds',ids) where command_id=p_command;
 return ids;
end $$;

create or replace function public.qa_mmv_resolution_search(p_finding uuid,p_identity_key text,p_actor uuid,p_identity jsonb,p_query text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform public.qa_mmv_resolution_context(p_finding,p_identity_key,p_actor);
 return public.qa_reconciliation_catalog_search(p_identity,p_query);
end $$;

do $commit$
declare src text;old text;replacement text;
begin
 src:=replace(pg_get_functiondef('public.qa_mmv_resolution_commit(uuid,text,uuid,jsonb)'::regprocedure),chr(13),'');
 old:=$old$  'references',ctx->'evidence','basis','OPERATOR_IDENTITY_DECISION','documentaryVerification','NOT_AUTOMATIC');$old$;
 if strpos(src,old)=0 then raise exception 'ONE_CLICK_SOURCE_DRIFT';end if;
 src:=replace(src,old,$new$  'references',ctx->'evidence','basis','OPERATOR_IDENTITY_DECISION','documentaryVerification','NOT_AUTOMATIC',
  'selectionId',p_command->>'mmvId','selectionToken',p_command->>'selectionToken');$new$);
 old:=$old$  applied:=public.qa_canonical_identity_apply(idn,act,$old$;
 if strpos(src,old)=0 then raise exception 'ONE_CLICK_APPLY_DRIFT';end if;
 src:=replace(src,old,$new$  if pr.id is not null and
    (public.qa_s28f_key(idn->>'brand')<>public.qa_s28f_key(pr.brand) or public.qa_legacy_mmv_label(idn->>'model')<>public.qa_legacy_mmv_label(pr.model))
   then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
  applied:=public.qa_canonical_identity_apply(idn,act,$new$);
 old:=$old$ insert into public.qa_mmv_resolution_decisions($old$;
 if strpos(src,old)=0 then raise exception 'ONE_CLICK_EQUIVALENTS_DRIFT';end if;
 src:=replace(src,old,$new$ if act<>'REJECT' and mid is not null then
  receipt:=receipt||jsonb_build_object('equivalentProductIds',public.qa_reconciliation_link_equivalents(mid,pr.id,(p_command->>'idempotencyKey')::uuid));
 end if;
$new$||old);
 execute src;
end $commit$;
revoke all on function public.qa_reconciliation_record_id(bigint),public.qa_reconciliation_link_equivalents(uuid,bigint,uuid),
 public.qa_reconciliation_catalog_search(jsonb,text) from public,anon,authenticated,service_role;
-- Search is also reused by trusted backend callers; no public client database access.
grant execute on function public.qa_reconciliation_catalog_search(jsonb,text) to service_role;
notify pgrst,'reload schema';
