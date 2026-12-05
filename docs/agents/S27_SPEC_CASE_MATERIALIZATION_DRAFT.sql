-- Review-only draft. Source imports are immutable service-side observations.
create function public.s27_materialize_spec_cases(p_source_run uuid, p_actor uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare
  src public.agent_runs;
  grouping public.agent_findings;
  existing public.agent_review_cases;
  source_row public.agent_evidence;
  target public.specs;
  evidence jsonb;
  proposal jsonb;
  evidence_bundle jsonb;
  selected_links jsonb;
  selected_aliases jsonb;
  scope text;
  fingerprint text;
  new_run uuid;
  new_finding uuid;
  recovered_product bigint;
  recovered_mmv uuid;
  product_count int;
  expected_group_count int;
  created_count int := 0;
  revised_count int := 0;
  unchanged_count int := 0;
begin
  perform public.s27_require_review_actor(p_actor);
  select * into src from public.agent_runs where id=p_source_run for share;
  if not found or src.agent_type<>'SPEC_INTELLIGENCE' or src.status<>'COMPLETED' or src.market<>'BR'
    or src.brand is distinct from 'Jeep' or src.provider is distinct from 'configurator-browser-worker'
    or src.run_mode is distinct from 'VERIFIED_CONFIGURATOR_IMPORT'
    or src.schema_version is distinct from 'CONFIGURATOR-REVIEW-SOURCE-1'
  then raise exception 'S27_UNTRUSTED_SOURCE_RUN'; end if;
  if src.completed_at is null or src.completed_at>clock_timestamp()
    or src.started_at<clock_timestamp()-interval '7 days'
  then raise exception 'S27_STALE_SPEC_SOURCE'; end if;
  select count(*) into expected_group_count from public.agent_findings
    where run_id=src.id and finding_type='CONFIGURATOR_SEMANTIC_GROUP';
  if expected_group_count not between 1 and 500 or exists (
    select 1 from public.agent_findings where run_id=src.id and finding_type='CONFIGURATOR_SEMANTIC_GROUP'
    group by subject_key having subject_key is null or btrim(subject_key)='' or count(*)>1
  ) then raise exception 'S27_INVALID_SOURCE_GROUPS'; end if;

  for grouping in select * from public.agent_findings
    where run_id=src.id and finding_type='CONFIGURATOR_SEMANTIC_GROUP' order by subject_key
  loop
    scope := 's27-spec:'||encode(sha256(convert_to(jsonb_build_array(src.market,src.brand,grouping.subject_key)::text,'UTF8')),'hex');
    perform pg_advisory_xact_lock(hashtextextended(scope,2703));
    select * into existing from public.agent_review_cases where scope_key=scope for update;
    if found and (existing.status not in ('WAITING','POSTPONED') or
      existing.source_observed_at > src.completed_at) then
      unchanged_count := unchanged_count+1;
      continue;
    end if;
    evidence_bundle := '[]';
    selected_links := '[]';
    selected_aliases := '[]';
    for source_row in select * from public.agent_evidence where finding_id=grouping.id order by id
    loop
      if source_row.source_type not in ('CONFIGURATOR_EQUIPMENT','CANONICAL_SPEC_ATTESTATION')
        or source_row.source_url !~ '^https://www[.]jeep[.]com[.]br/compass/monte[.]html([?#]|$)'
        or source_row.captured_at is null or source_row.captured_at>src.completed_at
        or source_row.captured_at<clock_timestamp()-interval '7 days'
        or length(btrim(coalesce(source_row.excerpt,'')))=0
        or source_row.metadata->>'market' is distinct from 'BR'
        or source_row.metadata->>'brand' is distinct from 'Jeep'
        or source_row.metadata->>'model' is distinct from 'Compass'
        or source_row.metadata->>'modelYear' is distinct from '2027'
        or coalesce(source_row.metadata->>'manufacturerVersionCode','') !~ '^[A-Z0-9]{7}$'
        or not coalesce(source_row.metadata->>'version' ~ '^COMPASS .+ 2027$',false)
      then raise exception 'S27_INVALID_IMPORTED_EVIDENCE'; end if;
      evidence := jsonb_build_object('sourceEvidenceId',source_row.id,'sourceUrl',source_row.source_url,
        'text',source_row.excerpt,'capturedAt',source_row.captured_at,
        'market','BR','brand','Jeep','model','Compass','modelYear',2027,
        'manufacturerVersionCode',source_row.metadata->>'manufacturerVersionCode',
        'version',source_row.metadata->>'version');
      evidence_bundle := evidence_bundle || jsonb_build_array(evidence);
      -- Semantic inferences are kept for the operator. Only a separately persisted
      -- canonical attestation can produce a selectable effect.
      if source_row.source_type <> 'CANONICAL_SPEC_ATTESTATION' then continue; end if;
      if source_row.metadata->'conflict' is distinct from 'false'::jsonb
        or source_row.metadata->>'availability' is distinct from 'STANDARD'
        or coalesce(source_row.metadata->>'corroborationUrl','') !~ '^https://(www[.]jeep[.]com[.]br|www[.]media[.]stellantis[.]com)/'
      then continue; end if;
      select * into target from public.specs
        where code=source_row.metadata->>'specCode' and is_active for share;
      if not found or target.type is distinct from source_row.metadata->>'kind' then continue; end if;

      if target.type='binary' and source_row.metadata->>'value'='STANDARD'
        and source_row.metadata->>'reviewedAlias' is not null
        and source_row.metadata->>'reviewedAlias'=source_row.excerpt
        and nullif(btrim(target.spec_set),'') is not null then
        selected_aliases := selected_aliases || jsonb_build_array(jsonb_build_object(
          'selectionId','alias-'||source_row.id,'specId',target.id,'kind',target.type,'label',source_row.excerpt,
          'locale','pt-BR','categoryKey',target.spec_set,'sourceContextKey','GLOBAL','verified',true,'conflict',false,
          'evidence',evidence,'evidenceHash',encode(sha256(convert_to(evidence::text,'UTF8')),'hex')));
      end if;

      if (
        (target.type='binary' and source_row.metadata->>'value'='STANDARD' and source_row.metadata->>'unit' is null)
        or (target.type='numeric' and jsonb_typeof(source_row.metadata->'value')='number'
          and nullif(btrim(target.unit),'') is not null and source_row.metadata->>'unit'=btrim(target.unit))
        or (target.type='scale' and source_row.metadata->>'unit' is null
          and coalesce(target.detail_pt,target.detail)=source_row.metadata->>'value'
          and exists(select 1 from public.spec_scale_family_options o where o.spec_id=target.id
            and o.family_id::text=source_row.metadata->>'scaleFamilyId'))
      ) is not true then continue; end if;
      if exists (
        select 1 from public.agent_evidence e join public.agent_findings fg on fg.id=e.finding_id
        where fg.run_id=src.id and e.id<>source_row.id and e.source_type='CANONICAL_SPEC_ATTESTATION'
          and e.metadata->>'manufacturerVersionCode'=source_row.metadata->>'manufacturerVersionCode'
          and e.metadata->>'modelYear'=source_row.metadata->>'modelYear'
          and e.metadata->>'specCode'=target.code
          and e.metadata->'value' is distinct from source_row.metadata->'value'
      ) then continue; end if;
      select count(distinct p.id),min(p.id),(array_agg(m.id order by p.id))[1]
        into product_count,recovered_product,recovered_mmv
      from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
      join public.brand_identities b on b.market=m.market and b.canonical_key=lower(btrim(m.brand)) and b.status='ACTIVE'
      where m.status='ACTIVE' and m.market='BR' and m.brand='Jeep' and m.model='Compass'
        and (lower(btrim(m.official_version_label))=lower(btrim(source_row.metadata->>'version'))
          or exists(select 1 from public.mmv_aliases ma where ma.canonical_mmv_id=m.id and ma.status='CONFIRMED'
            and ma.market=m.market
            and ma.brand_key=btrim(regexp_replace(lower(public.unaccent(m.brand)),'[^a-z0-9]+',' ','g'))
            and ma.model_key=btrim(regexp_replace(lower(public.unaccent(m.model)),'[^a-z0-9]+',' ','g'))
            and ma.commercial_powertrain_key=coalesce(lower(btrim(m.powertrain_label)),'')
            and ma.alias_key=btrim(regexp_replace(lower(public.unaccent(source_row.metadata->>'version')),'[^a-z0-9]+',' ','g'))))
        and p.is_active and p.model_year=2027 and p.brand=m.brand and p.model=m.model
        and exists(select 1 from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year=p.model_year and y.status='ACTIVE')
        and exists(select 1 from public.catalog_mmv_fipe_mappings fm where fm.mmv_id=m.id and fm.model_year_hint=p.model_year
          and fm.source_kind='FIPE' and fm.status='CONFIRMED' and fm.fipe_code=source_row.metadata->>'fipeCode');
      if product_count<>1 then continue; end if;
      evidence := evidence || jsonb_build_object('mmvId',recovered_mmv);
      selected_links := selected_links || jsonb_build_array(jsonb_build_object(
        'selectionId','link-'||source_row.id,'productId',recovered_product,'mmvId',recovered_mmv,
        'modelYear',2027,'manufacturerVersionCode',source_row.metadata->>'manufacturerVersionCode',
        'fipeCode',source_row.metadata->>'fipeCode','specId',target.id,'kind',target.type,
        'value',case when target.type='binary' then 'true'::jsonb else source_row.metadata->'value' end,
        'unit',source_row.metadata->>'unit','scaleFamilyId',source_row.metadata->>'scaleFamilyId',
        'verified',true,'conflict',false,'evidence',evidence,
        'evidenceHash',encode(sha256(convert_to(evidence::text,'UTF8')),'hex')));
    end loop;
    if jsonb_array_length(evidence_bundle) not between 1 and 100
    then raise exception 'S27_GROUP_EVIDENCE_REQUIRED'; end if;

    proposal := jsonb_build_object('schemaVersion','canonical-spec-review-v1','links',selected_links,'aliases',selected_aliases);
    fingerprint := encode(sha256(convert_to(jsonb_build_object(
      'scope',scope,'title',grouping.title,'proposal',proposal,'evidence',evidence_bundle,
      'sourceRunHash',s27_review_private.run_hash(src.id),
      'sourceFindingHash',s27_review_private.snapshot_hash(grouping.id),
      'draft',grouping.proposal)::text,'UTF8')),'hex');
    if existing.id is not null and existing.source_snapshot_fingerprint=fingerprint then
      unchanged_count := unchanged_count+1;
      continue;
    end if;
    if new_run is null then
      new_run := gen_random_uuid();
      insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
        started_at,completed_at,input,created_by)
      values(new_run,'SPEC_INTELLIGENCE','COMPLETED','BR','Jeep','deterministic','CANONICAL_SPEC_REVIEW_STAGING',
        'CANONICAL-SPEC-REVIEW-1',now(),now(),jsonb_build_object('sourceRunId',src.id),p_actor);
    end if;
    new_finding := gen_random_uuid();
    insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,
      requires_review,subject,proposal,payload)
    values(new_finding,new_run,'SEMANTIC_SPEC_REVIEW',fingerprint,scope,grouping.title,grouping.summary,
      true,grouping.subject,proposal,jsonb_build_object('sourceRunId',src.id,'sourceFindingId',grouping.id,
        'sourceRunHash',s27_review_private.run_hash(src.id),
        'sourceFindingHash',s27_review_private.snapshot_hash(grouping.id),'draft',grouping.proposal));
    insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,title,excerpt,
      evidence_fingerprint,metadata,captured_at)
    select gen_random_uuid(),new_finding,e.source_type,e.source_url,e.source_domain,e.title,e.excerpt,
      encode(sha256(convert_to(jsonb_build_array(e.id,e.source_url,e.excerpt,e.metadata,e.captured_at)::text,'UTF8')),'hex'),
      e.metadata,e.captured_at from public.agent_evidence e where e.finding_id=grouping.id;
    if existing.id is null then
      insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at)
      values(scope,'SPEC_AMBIGUOUS','AGENT_PLATFORM',new_finding::text,fingerprint,src.completed_at);
      created_count := created_count+1;
    else
      update public.agent_review_cases set source_ref=new_finding::text,source_snapshot_fingerprint=fingerprint,
        source_observed_at=src.completed_at,revision=revision+1,updated_at=clock_timestamp() where id=existing.id;
      revised_count := revised_count+1;
    end if;
  end loop;
  return jsonb_build_object('runId',new_run,'created',created_count,'revised',revised_count,'unchanged',unchanged_count);
end;
$$;
revoke all on function public.s27_materialize_spec_cases(uuid,uuid) from public,anon,authenticated;
grant execute on function public.s27_materialize_spec_cases(uuid,uuid) to service_role;
