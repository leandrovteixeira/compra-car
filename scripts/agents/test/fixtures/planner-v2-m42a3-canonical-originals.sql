-- Captured QA function definitions. Structural isolation; no production data.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.qa_canonical_identity_apply(p_identity jsonb, p_action text, p_target uuid, p_actor uuid, p_source jsonb, p_command uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_mmv_resolution_actor(actor uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
begin
 if actor is null or not exists(select from public.profiles where id=actor and status='active' and lower(role::text) in('admin','master'))
 then raise exception 'MMV_OPERATOR_NOT_AUTHORIZED';end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_canonical_model_ensure(p_brand text, p_model text, p_source jsonb, p_actor uuid)
 RETURNS catalog_models
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare m public.catalog_models;
begin
 if length(btrim(coalesce(p_brand,''))) not between 1 and 120 or length(btrim(coalesce(p_model,''))) not between 1 and 200
 then raise exception 'MMV_IDENTITY_INVALID';end if;
 perform pg_advisory_xact_lock(hashtextextended(jsonb_build_array('MM',public.qa_s28f_key(p_brand),public.qa_legacy_mmv_label(p_model))::text,280));
 select * into m from public.catalog_models where market='BR' and public.qa_s28f_key(brand)=public.qa_s28f_key(p_brand)
  and (public.qa_legacy_mmv_label(model)=public.qa_legacy_mmv_label(p_model) or exists(select from public.qa_canonical_model_aliases a
   where a.model_id=catalog_models.id and a.status='CONFIRMED' and public.qa_legacy_mmv_label(a.alias)=public.qa_legacy_mmv_label(p_model)));
 if not found then insert into public.catalog_models(brand,model,source,created_by) values(btrim(p_brand),btrim(p_model),p_source,p_actor) returning * into m;end if;
 if m.status<>'ACTIVE' then raise exception 'MMV_TARGET_INCOMPATIBLE';end if;
 return m;
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_legacy_mmv_label(v text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select lower(regexp_replace(btrim(v),'\s+',' ','g'))
$function$
;

CREATE OR REPLACE FUNCTION public.qa_reconciliation_record_id(p_id bigint)
 RETURNS uuid
 LANGUAGE sql
 IMMUTABLE STRICT
 SET search_path TO ''
AS $function$ select md5('qa-catalog-record:'||p_id::text)::uuid $function$
;

CREATE OR REPLACE FUNCTION public.qa_s28f_key(b text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE STRICT
 SET search_path TO ''
AS $function$
 select case upper(btrim(b)) when 'VW' then 'VOLKSWAGEN' else upper(btrim(b)) end
$function$

set check_function_bodies=on;

