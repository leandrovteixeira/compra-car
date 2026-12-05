-- Review-only draft. Apply first in a disposable PostgreSQL instance.
create function public.s27_commit_spec_review(
  p_case uuid, p_revision bigint, p_fingerprint text, p_actor uuid, p_idempotency text,
  p_action text, p_link text default null, p_alias text default null, p_note text default null
) returns jsonb
language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  c public.agent_review_cases;
  f public.agent_findings;
  r public.agent_runs;
  prior public.agent_decision_events;
  s public.specs;
  a_spec public.specs;
  a public.spec_field_aliases;
  ps public.product_specs;
  binding jsonb;
  learning jsonb;
  selected jsonb;
  operation jsonb;
  receipt jsonb;
  event_id uuid;
  v_product_id bigint;
  v_family_id uuid;
  v_alias_id uuid;
  alias_label text;
  v_alias_key text;
  alias_scope text;
  stored_value numeric;
  stored_unit text;
  changed boolean := false;
  learned boolean := false;
begin
  perform public.s27_require_review_actor(p_actor);
  if p_case is null or p_revision is null or p_revision < 1
    or coalesce(length(p_fingerprint),0) not between 1 and 256
    or coalesce(length(btrim(p_idempotency)),0) not between 6 and 160
    or length(coalesce(p_note,'')) > 4000
    or p_action is null or p_action not in ('LINK','LEARN','BOTH','REJECT')
    or (p_link is not null) <> (p_action in ('LINK','BOTH'))
    or (p_alias is not null) <> (p_action in ('LEARN','BOTH'))
  then raise exception 'S27_INVALID_COMMAND'; end if;

  operation := jsonb_build_object('action',p_action,'link',p_link,'alias',p_alias);
  perform pg_advisory_xact_lock(hashtextextended(p_idempotency,2701));
  select * into prior from public.agent_decision_events where idempotency_key=p_idempotency;
  if found then
    if prior.case_id<>p_case or prior.prior_case_revision<>p_revision
      or prior.snapshot_fingerprint<>p_fingerprint or prior.actor_id<>p_actor
      or prior.note is distinct from p_note
      or prior.effect_receipt->'selection' is distinct from operation
    then raise exception 'S27_IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('id',prior.id,'status',prior.resulting_status,'effect',prior.effect_receipt,'replayed',true);
  end if;

  select * into c from public.agent_review_cases where id=p_case for update;
  if not found or c.source_kind<>'AGENT_PLATFORM' or c.case_kind not in ('SPEC_AMBIGUOUS','SPEC_NEW')
    or c.status not in ('WAITING','POSTPONED') or c.revision<>p_revision
    or c.source_snapshot_fingerprint is distinct from p_fingerprint
  then raise exception 'S27_STALE_CASE'; end if;
  select * into f from public.agent_findings where id=c.source_ref::uuid for share;
  if not found or f.fingerprint is distinct from p_fingerprint or f.requires_review is not true
    or f.finding_type<>'SEMANTIC_SPEC_REVIEW'
    or f.proposal->>'schemaVersion' is distinct from 'canonical-spec-review-v1'
    or jsonb_typeof(f.proposal->'links') is distinct from 'array'
    or jsonb_typeof(f.proposal->'aliases') is distinct from 'array'
  then raise exception 'S27_UNVERIFIED_FINDING'; end if;
  select * into r from public.agent_runs where id=f.run_id for share;
  if not found or r.agent_type<>'SPEC_INTELLIGENCE' or r.status<>'COMPLETED' or r.market<>'BR'
  then raise exception 'S27_UNVERIFIED_RUN'; end if;
  if to_jsonb(r)->>'run_mode'='CANONICAL_SPEC_REVIEW_STAGING' then
    if f.payload->>'sourceRunHash' is null or f.payload->>'sourceFindingHash' is null
    or f.payload->>'sourceRunHash' is distinct from s27_review_private.run_hash((f.payload->>'sourceRunId')::uuid)
    or f.payload->>'sourceFindingHash' is distinct from s27_review_private.snapshot_hash((f.payload->>'sourceFindingId')::uuid)
    then raise exception 'S27_SPEC_SOURCE_CHANGED'; end if;
  end if;
  if exists (
    select 1 from public.agent_findings n join public.agent_runs nr on nr.id=n.run_id
    where n.created_at>f.created_at and n.subject_key is not distinct from f.subject_key
      and n.finding_type=f.finding_type and nr.agent_type=r.agent_type and nr.status='COMPLETED'
  ) then raise exception 'S27_SUPERSEDED_FINDING'; end if;

  if p_link is not null then
    select value into strict binding from jsonb_array_elements(f.proposal->'links')
      where value->>'selectionId'=p_link;
  end if;
  if p_alias is not null then
    select value into strict learning from jsonb_array_elements(f.proposal->'aliases')
      where value->>'selectionId'=p_alias;
  end if;
  for selected in select entry from unnest(array[binding,learning]) entry where entry is not null loop
    if selected->'verified' is distinct from 'true'::jsonb
      or selected->'conflict' is distinct from 'false'::jsonb
      or jsonb_typeof(selected->'evidence') is distinct from 'object'
      or selected->'evidence'->>'sourceUrl' is null
      or selected->'evidence'->>'sourceUrl' !~ '^https://www[.]jeep[.]com[.]br/compass/monte[.]html([?#]|$)'
      or length(btrim(coalesce(selected->'evidence'->>'text',''))) = 0
      or selected->>'evidenceHash' is distinct from encode(sha256(convert_to((selected->'evidence')::text,'UTF8')),'hex')
    then raise exception 'S27_EVIDENCE_NOT_VERIFIED'; end if;
  end loop;

  if binding is not null then
    if binding->>'productId' is null or binding->>'mmvId' is null or binding->>'modelYear' is null
      or binding->>'specId' is null
    then raise exception 'S27_LINK_INCOMPLETE'; end if;
    select p.id into v_product_id from public.products p
      join public.catalog_mmvs m on p.mmv_id=m.id
      join public.brand_identities b on b.market=m.market and b.canonical_key=lower(btrim(m.brand)) and b.status='ACTIVE'
      where p.id=(binding->>'productId')::bigint and p.is_active
        and m.market=r.market and m.id=(binding->>'mmvId')::uuid and m.status='ACTIVE'
        and lower(btrim(p.brand))=lower(btrim(m.brand)) and lower(btrim(p.model))=lower(btrim(m.model))
        and p.model_year=(binding->>'modelYear')::integer
        and binding->'evidence'->>'mmvId'=m.id::text
        and binding->'evidence'->>'modelYear'=p.model_year::text
        and binding->'evidence'->>'market'=m.market
        and lower(btrim(binding->'evidence'->>'brand'))=lower(btrim(m.brand))
        and lower(btrim(binding->'evidence'->>'model'))=lower(btrim(m.model))
        and binding->>'manufacturerVersionCode' ~ '^[A-Z0-9]{7}$'
        and binding->'evidence'->>'manufacturerVersionCode'=binding->>'manufacturerVersionCode'
        and (
          lower(btrim(binding->'evidence'->>'version'))=lower(btrim(m.official_version_label))
          or exists (
            select 1 from public.mmv_aliases ma where ma.canonical_mmv_id=m.id and ma.status='CONFIRMED'
              and ma.market=m.market
              and ma.brand_key=btrim(regexp_replace(lower(public.unaccent(m.brand)),'[^a-z0-9]+',' ','g'))
              and ma.model_key=btrim(regexp_replace(lower(public.unaccent(m.model)),'[^a-z0-9]+',' ','g'))
              and ma.commercial_powertrain_key=coalesce(lower(btrim(m.powertrain_label)),'')
              and ma.alias_key=btrim(regexp_replace(lower(public.unaccent(binding->'evidence'->>'version')),'[^a-z0-9]+',' ','g'))
          )
        )
        and exists (select 1 from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year=p.model_year and y.status='ACTIVE' for share)
        and exists (select 1 from public.catalog_mmv_fipe_mappings fm where fm.mmv_id=m.id and fm.status='CONFIRMED'
          and fm.source_kind='FIPE' and fm.model_year_hint=p.model_year and fm.fipe_code=binding->>'fipeCode' for share)
      for update of p for share of m,b;
    if v_product_id is null then raise exception 'S27_MMV_MY_FIPE_NOT_CONFIRMED'; end if;
    select * into s from public.specs where id=(binding->>'specId')::bigint and is_active for share;
    if not found or s.type is distinct from binding->>'kind' then raise exception 'S27_SPEC_TYPE_CHANGED'; end if;
    if s.type='binary' then
      if binding->'value' is distinct from 'true'::jsonb or binding->>'unit' is not null
      then raise exception 'S27_BINARY_INVALID'; end if;
    elsif s.type='numeric' then
      if jsonb_typeof(binding->'value') is distinct from 'number'
        or nullif(btrim(s.unit),'') is null or binding->>'unit' is distinct from btrim(s.unit)
      then raise exception 'S27_NUMERIC_UNIT_INVALID'; end if;
      stored_value := (binding->>'value')::numeric;
      if stored_value <> round(stored_value,4) or abs(stored_value)>=10000000000
      then raise exception 'S27_NUMERIC_RANGE'; end if;
      stored_unit := btrim(s.unit);
    elsif s.type='scale' then
      select o.family_id into v_family_id from public.spec_scale_family_options o where o.spec_id=s.id for share;
      if v_family_id is null or v_family_id::text is distinct from binding->>'scaleFamilyId'
        or binding->>'unit' is not null
        or binding->>'value' is distinct from coalesce(s.detail_pt,s.detail)
      then raise exception 'S27_SCALE_NOT_VERIFIED'; end if;
      -- The legacy editor does not take a product row lock before an upsert.
      lock table public.product_specs in share row exclusive mode;
      if exists(select 1 from public.product_specs x join public.spec_scale_family_options o on o.spec_id=x.equipment_id
        where x.product_id=v_product_id and x.is_present and o.family_id=v_family_id and x.equipment_id<>s.id)
      then raise exception 'S27_EXISTING_SCALE_CONFLICT'; end if;
    else raise exception 'S27_UNSUPPORTED_SPEC_TYPE'; end if;
  end if;

  if learning is not null then
    select * into a_spec from public.specs where id=(learning->>'specId')::bigint and is_active for share;
    if not found or a_spec.type not in ('binary','numeric') or a_spec.type is distinct from learning->>'kind'
      or learning->>'categoryKey' is distinct from a_spec.spec_set
      or learning->>'locale' is distinct from 'pt-BR'
      or learning->>'sourceContextKey' is distinct from 'GLOBAL'
      or learning ? 'productId' or learning ? 'mmvId' or learning ? 'modelYear'
      or (binding is not null and a_spec.id<>s.id)
    then raise exception 'S27_INVALID_GLOBAL_ALIAS'; end if;
    alias_label := btrim(learning->>'label');
    alias_scope := a_spec.spec_set;
    v_alias_key := public.s27_lock_global_alias(alias_label,a_spec.id);
    if v_alias_key is null or length(v_alias_key) not between 1 and 250 or length(alias_label)>250
    then raise exception 'S27_INVALID_ALIAS_LABEL'; end if;
  end if;

  if binding is not null then
    insert into public.product_specs(product_id,equipment_id,value,is_present,input_unit)
      values(v_product_id,s.id,stored_value,true,stored_unit)
      on conflict on constraint product_specs_product_id_equipment_id_key do nothing;
    changed := found;
    select * into ps from public.product_specs x
      where x.product_id=v_product_id and x.equipment_id=s.id for update;
    if not found or ps.value is distinct from stored_value or ps.is_present is distinct from true
      or ps.input_unit is distinct from stored_unit
    then raise exception 'S27_EXISTING_VALUE_CONFLICT'; end if;
  end if;

  if learning is not null then
    select * into a from public.spec_field_aliases x where x.locale='pt-BR'
      and x.source_context_key='GLOBAL' and x.value_type=a_spec.type
      and public.s27_global_alias_key(x.alias)=v_alias_key and x.status='CONFIRMED'
      order by x.id limit 1 for share;
    if found then
      if a.target_spec_id is distinct from a_spec.id then raise exception 'S27_ALIAS_CONFLICT'; end if;
      v_alias_id := a.id;
    else
      v_alias_id := gen_random_uuid();
      learned := true;
    end if;
  end if;
  receipt := jsonb_build_object('selection',operation,'productId',v_product_id,'specId',s.id,'linked',changed,
    'linkEvidenceHash',binding->>'evidenceHash','aliasEvidenceHash',learning->>'evidenceHash',
    'aliasId',v_alias_id,'learned',learned);
  insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,action,resulting_status,
    actor_id,idempotency_key,effect_receipt,note)
    values(c.id,c.revision,p_fingerprint,case when p_action='REJECT' then 'REJECT' else 'APPROVE' end,
      case when p_action='REJECT' then 'REJECTED' else 'APPROVED' end,p_actor,p_idempotency,receipt,p_note)
    returning id into event_id;
  if learned then
    insert into public.spec_field_aliases(id,locale,category_key,source_context_key,value_type,alias,alias_key,
      target_spec_id,decision_event_id,source_reference)
      values(v_alias_id,'pt-BR',alias_scope,'GLOBAL',a_spec.type,alias_label,v_alias_key,a_spec.id,event_id,f.id::text);
  end if;
  update public.agent_review_cases set status=case when p_action='REJECT' then 'REJECTED' else 'APPROVED' end,
    revision=revision+1,updated_at=clock_timestamp() where id=c.id;
  return jsonb_build_object('id',event_id,'status',case when p_action='REJECT' then 'REJECTED' else 'APPROVED' end,
    'effect',receipt,'replayed',false);
end;
$$;
revoke all on function public.s27_commit_spec_review(uuid,bigint,text,uuid,text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.s27_commit_spec_review(uuid,bigint,text,uuid,text,text,text,text,text) to service_role;
