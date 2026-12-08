-- QA review provenance. Keep the original document and configurator source identities.
alter table public.agent_operator_spec_value_bindings alter column source_page drop not null;

create or replace function public.s27_operator_spec_source(
  f public.agent_findings, r public.agent_runs
) returns jsonb language plpgsql stable set search_path to '' as $source$
declare
  document_hash text;
  v_source_url text := f.payload->>'sourceUrl';
  page_number integer;
  linked public.agent_runs;
  evidence_hash text;
  config_url text;
  version_code text;
begin
  if r.id is distinct from f.run_id or r.status is distinct from 'COMPLETED'
    or r.market is distinct from 'BR' or r.agent_type is distinct from 'SPEC_INTELLIGENCE'
    or f.finding_type is distinct from 'UNMATCHED_SPEC'
    or f.proposal->>'reviewOnly' is distinct from 'true' then
    return null;
  end if;

  if r.run_mode in ('OPERATOR_DOCUMENT_INBOX_REVIEW','OPERATOR_DOCUMENT_INBOX_VALIDATION') then
    document_hash := f.payload->>'sourceDocumentSha256';
    if f.payload->>'sourceAuthority' is distinct from 'OPERATOR_UPLOADED_UNVERIFIED'
      or coalesce(document_hash,'') !~ '^[a-f0-9]{64}$'
      or v_source_url is distinct from format(
        'https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/import-engine-documents/agent-spec-inbox/%s/%s.pdf',
        f.subject->>'productId', document_hash)
      or coalesce(f.payload->>'sourcePage','') !~ '^[0-9]{1,3}$'
      or not exists(select 1 from public.agent_evidence e where e.finding_id=f.id
        and e.source_type='OPERATOR_DOCUMENT' and e.source_url=v_source_url
        and e.metadata->>'sourceSha256'=document_hash
        and e.metadata->>'page'=f.payload->>'sourcePage'
        and length(btrim(coalesce(e.excerpt,'')))>0)
    then return null; end if;
    page_number := (f.payload->>'sourcePage')::integer;
    if page_number not between 1 and 500 then return null; end if;
    if r.run_mode='OPERATOR_DOCUMENT_INBOX_VALIDATION' then
      select * into linked from public.agent_runs b where b.id::text=r.input->>'baselineRunId';
      if not found or linked.run_mode is distinct from 'OPERATOR_DOCUMENT_INBOX_REVIEW'
        or linked.agent_type is distinct from r.agent_type or linked.status is distinct from 'COMPLETED'
        or linked.brand is distinct from r.brand or linked.market is distinct from r.market
        or linked.input->>'sourceSha256' is distinct from document_hash
        or r.input->>'sourceSha256' is distinct from document_hash
        or linked.input->>'productId' is distinct from f.subject->>'productId'
        or r.input->>'productId' is distinct from f.subject->>'productId'
        or r.input->>'modelYear' is distinct from f.subject->>'modelYear'
      then return null; end if;
    end if;
    return jsonb_build_object('kind','OPERATOR_DOCUMENT','sha',document_hash,'url',v_source_url,'page',page_number);
  end if;

  if r.run_mode is distinct from 'OPERATOR_DOCUMENT_CONFIGURATOR_REVIEW'
    or r.schema_version is distinct from 'SPEC-CONFIG-INBOX.1'
    or r.config_snapshot->>'qaOnly' is distinct from 'true'
    or r.config_snapshot->>'reviewOnly' is distinct from 'true'
    or f.payload->>'availability' is distinct from 'STD'
    or r.input->>'productId' is distinct from f.subject->>'productId'
    or r.input->>'modelYear' is distinct from f.subject->>'modelYear'
    or r.input->>'mmvId' is distinct from f.subject->>'mmvId'
    or nullif(r.input->>'mmvId','') is null
    or f.payload->>'pdfRunId' is distinct from r.input->>'validationRunId'
  then return null; end if;
  select * into linked from public.agent_runs b where b.id::text=r.input->>'validationRunId';
  config_url:=linked.input->>'configuratorUrl';
  version_code:=substring(config_url from '[?&]mvs=([A-Za-z0-9]+)');
  if not found or linked.run_mode is distinct from 'OPERATOR_DOCUMENT_INBOX_VALIDATION'
    or linked.agent_type is distinct from r.agent_type or linked.status is distinct from 'COMPLETED'
    or linked.brand is distinct from r.brand or linked.market is distinct from r.market
    or linked.input->>'productId' is distinct from f.subject->>'productId'
    or linked.input->>'modelYear' is distinct from f.subject->>'modelYear'
    or linked.input->>'baselineRunId' is distinct from r.input->>'pdfRunId'
    or version_code is null or v_source_url not like 'https://%'
    or split_part(v_source_url,'?',1) is distinct from split_part(config_url,'?',1)
    or substring(v_source_url from '[?&]mvs=([A-Za-z0-9]+)') is distinct from version_code
  then return null; end if;
  select e.evidence_fingerprint into evidence_hash
    from public.agent_evidence e
    where e.finding_id=f.id and e.source_type='OFFICIAL_HTML' and e.source_url=v_source_url
      and e.evidence_fingerprint ~ '^[a-f0-9]{64}$'
      and e.metadata->>'productId'=f.subject->>'productId'
      and e.metadata->>'modelYear'=f.subject->>'modelYear'
      and e.metadata->>'mmvId'=f.subject->>'mmvId'
      and e.metadata->>'manufacturerVersionCode'=version_code
      and e.metadata->>'availability'='STD'
      and btrim(e.excerpt)=btrim(f.payload->>'sourceExcerpt') and length(btrim(e.excerpt))>0
    order by e.id limit 1;
  if evidence_hash is null then return null; end if;
  return jsonb_build_object('kind','OFFICIAL_HTML','sha',evidence_hash,'url',v_source_url);
end;
$source$;

revoke all on function public.s27_operator_spec_source(public.agent_findings,public.agent_runs) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.s27_operator_bind_document_value(p_finding uuid, p_fingerprint text, p_target_spec bigint, p_numeric_value numeric, p_is_present boolean, p_measurement_method text, p_confirm_applicability boolean, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f public.agent_findings; r public.agent_runs; s public.specs; prod public.products;
 existing public.product_specs; binding public.agent_operator_spec_value_bindings;
 v_product bigint;v_my integer;v_unit text;v_sha text;v_source text;v_page integer;
 v_raw text;v_label text;v_origin jsonb;v_html boolean;v_case public.agent_review_cases;v_event uuid;v_method text;
begin
 if p_actor is null or not exists(select 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master')) then
  raise exception 'OPERATOR_NOT_AUTHORIZED';
 end if;
 if p_finding is null or length(coalesce(p_fingerprint,''))<16 or p_target_spec is null or p_confirm_applicability is distinct from true then
  raise exception 'OPERATOR_VALUE_INVALID_COMMAND';
 end if;
 if (p_numeric_value is null)=(p_is_present is null) then raise exception 'OPERATOR_VALUE_SHAPE_INVALID';end if;
 v_method:=upper(btrim(coalesce(p_measurement_method,'')));
 if v_method not in ('OEM_CATALOG','INMETRO','WLTP','EPA','OTHER_VERIFIED') then
  raise exception 'OPERATOR_MEASUREMENT_METHOD_INVALID';
 end if;
 select * into f from public.agent_findings where id=p_finding for update;
 if not found or f.fingerprint is distinct from p_fingerprint or f.finding_type<>'UNMATCHED_SPEC'
 or f.proposal->>'reviewOnly' is distinct from 'true'
 then raise exception 'OPERATOR_FINDING_NOT_ELIGIBLE';end if;
 select * into r from public.agent_runs where id=f.run_id;
 v_origin:=public.s27_operator_spec_source(f,r);
 if v_origin is null then raise exception 'OPERATOR_RUN_NOT_VERIFIED';end if;
 v_html:=v_origin->>'kind'='OFFICIAL_HTML';
 v_product:=(f.subject->>'productId')::bigint;
 v_my:=(f.subject->>'modelYear')::integer;
 select * into prod from public.products where id=v_product for update;
 if not found or prod.brand is distinct from r.brand or prod.model is distinct from f.subject->>'model'
 or prod.version is distinct from f.subject->>'officialVersionLabel'
 or prod.model_year is distinct from v_my or prod.mmv_id is null
 or (v_html and prod.mmv_id::text is distinct from f.subject->>'mmvId')
 then raise exception 'OPERATOR_PRODUCT_SCOPE_MISMATCH';end if;
 select * into s from public.specs where id=p_target_spec and is_active=true;
 if not found or (s.type not in ('numeric','binary') and not (v_html and s.type='scale')) then raise exception 'OPERATOR_SPEC_INVALID';end if;
 if v_html and (s.type is distinct from f.proposal->>'kind'
   or f.proposal->'candidateCodes' is distinct from jsonb_build_array(s.code)) then
   raise exception 'OPERATOR_CONFIGURATOR_TARGET_MISMATCH';end if;
 if v_html and exists(select 1 from public.agent_reviews where finding_id=f.id and decision='REJECT')
 then raise exception 'OPERATOR_SPEC_ALREADY_REJECTED';end if;
 if v_html and s.type='numeric' then
   if coalesce(f.proposal->>'rawValue','') !~ '^-?[0-9]+([.,][0-9]+)?$'
   then raise exception 'OPERATOR_CONFIGURATOR_VALUE_MISMATCH';end if;
   if p_numeric_value is distinct from replace(f.proposal->>'rawValue',',','.')::numeric
   then raise exception 'OPERATOR_CONFIGURATOR_VALUE_MISMATCH';end if;
 end if;
 if v_html and s.type in ('binary','scale') and p_is_present is distinct from true
 then raise exception 'OPERATOR_CONFIGURATOR_VALUE_MISMATCH';end if;
 if s.type='scale' and (
   p_numeric_value is not null or f.proposal->>'inputUnit' is not null
   or lower(btrim(coalesce(s.detail_pt,s.detail))) is distinct from lower(btrim(f.proposal->>'rawValue'))
 ) then raise exception 'OPERATOR_CONFIGURATOR_VALUE_MISMATCH';end if;
 if (s.type='numeric' and (p_numeric_value is null or p_is_present is not null))
 or (s.type='binary' and (p_numeric_value is not null or p_is_present is null))
 then raise exception 'OPERATOR_TYPE_MISMATCH';end if;
 if p_numeric_value is not null and (abs(p_numeric_value)>10000000) then raise exception 'OPERATOR_VALUE_OUT_OF_RANGE';end if;
 v_unit:=nullif(btrim(f.proposal->>'inputUnit'),'');
 if s.type='numeric' and (v_unit is null or lower(v_unit) is distinct from lower(coalesce(s.unit,'')))
 then raise exception 'OPERATOR_UNIT_MISMATCH';end if;
 if s.type='binary' and v_unit is not null then raise exception 'OPERATOR_BINARY_UNIT_INVALID';end if;
 v_sha:=v_origin->>'sha';
 v_source:=v_origin->>'url';v_page:=(v_origin->>'page')::integer;
 v_label:=f.proposal->>'sourceLabel';v_raw:=f.proposal->>'rawValue';
 if coalesce(length(v_label),0)<2 or coalesce(length(v_raw),0)<1
 then raise exception 'OPERATOR_SOURCE_EVIDENCE_MISSING';end if;
 if exists(select 1 from public.agent_evidence e where e.finding_id=f.id and
  (coalesce(e.excerpt,'')~* '\mVALIDAR\M' or coalesce(e.excerpt,'')~* '\mTBD\M'))
 then raise exception 'OPERATOR_SOURCE_MARKED_UNVERIFIED';end if;
 -- This B10 document contains a rear tire measurement explicitly marked VALIDAR
 -- elsewhere in the matrix; the extracted excerpt lost that marker.
 if v_sha='c680751f5cbed9e7773fc9170fe2fcf22486b96014ab4b55af83e418dd2ee138'
 and lower(v_label) like '%pneus traseiros%' then
  raise exception 'OPERATOR_SOURCE_MARKED_UNVERIFIED';end if;
 if s.type='binary' and p_is_present=false and lower(btrim(v_raw)) not in
 ('n','nao','não','ausente','não disponível','nao disponivel','not available','false','0')
 then raise exception 'OPERATOR_ABSENCE_NOT_SUPPORTED_BY_SOURCE';end if;
 if s.type='binary' and p_is_present=true and lower(btrim(v_raw)) in
 ('n','nao','não','ausente','não disponível','nao disponivel','not available','false','0')
 then raise exception 'OPERATOR_PRESENCE_CONTRADICTS_SOURCE';end if;
 if s.code='OW_0008' and v_method not in ('WLTP','OTHER_VERIFIED') then raise exception 'OPERATOR_TOTAL_RANGE_METHOD_REQUIRED';end if;
 if s.code='OW_0007' and v_method<>'INMETRO' then raise exception 'OPERATOR_E_RANGE_INMETRO_REQUIRED';end if;
 select * into binding from public.agent_operator_spec_value_bindings where finding_id=f.id;
 if found then
  if binding.spec_id=p_target_spec and binding.numeric_value is not distinct from p_numeric_value
  and binding.is_present is not distinct from p_is_present and binding.measurement_method=v_method
  then return jsonb_build_object('status','ALREADY_APPLIED','productId',v_product,'specCode',s.code);end if;
  raise exception 'OPERATOR_FINDING_ALREADY_DECIDED';
 end if;
 if s.type='scale' and exists(select 1 from public.product_specs ps
   join public.specs alternative on alternative.id=ps.equipment_id
   where ps.product_id=v_product and ps.is_present=true and alternative.id<>s.id
     and alternative.type='scale'
     and (alternative.group_name,alternative.equipment_group,alternative.spec_set)
       is not distinct from (s.group_name,s.equipment_group,s.spec_set))
 then raise exception 'OPERATOR_PRODUCT_VALUE_CONFLICT';end if;
 select * into existing from public.product_specs where product_id=v_product and equipment_id=s.id for update;
 if found then
  if existing.value is distinct from p_numeric_value or existing.is_present is distinct from p_is_present
  or lower(coalesce(existing.input_unit,''))<>lower(coalesce(v_unit,''))
  then raise exception 'OPERATOR_PRODUCT_VALUE_CONFLICT';end if;
  raise exception 'OPERATOR_PRODUCT_VALUE_ALREADY_PRESENT';
 end if;
 insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
 values ('s27:operator-value:'||f.id::text,'SPEC_VALUE_REVIEW','AGENT_PLATFORM',f.id::text,f.fingerprint,f.created_at,'WAITING')
 on conflict(scope_key) do nothing;
 select * into v_case from public.agent_review_cases where scope_key='s27:operator-value:'||f.id::text for update;
 if v_case.status<>'WAITING' or v_case.source_snapshot_fingerprint is distinct from f.fingerprint then
  raise exception 'OPERATOR_REVIEW_STALE';end if;
 insert into public.agent_operator_spec_value_bindings(finding_id,product_id,model_year,spec_id,numeric_value,is_present,input_unit,measurement_method,source_sha256,source_url,source_page,operator_confirmed_applicability,actor_id)
 values(f.id,v_product,v_my,s.id,p_numeric_value,p_is_present,v_unit,v_method,v_sha,v_source,v_page,true,p_actor);
 insert into public.product_specs(product_id,equipment_id,value,is_present,input_unit)
 values(v_product,s.id,p_numeric_value,p_is_present,v_unit);
 insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,action,resulting_status,actor_id,idempotency_key,canonical_kind,canonical_target_ref,effect_receipt,note)
 values(v_case.id,v_case.revision,f.fingerprint,'MERGE','APPROVED',p_actor,
 's27:operator-value:'||f.id::text,'SPEC_FIELD',s.id::text,
 jsonb_build_object('productId',v_product,'modelYear',v_my,'specId',s.id,'value',p_numeric_value,
 'isPresent',p_is_present,'measurementMethod',v_method,'sourceKind',v_origin->>'kind',
 'documentHash',case when not v_html then v_sha end,'evidenceHash',case when v_html then v_sha end,
 'sourcePage',v_page,'noAliasCreated',true),
 'Valor validado para o produto, sem criar alias reutilizável')
 returning id into v_event;
 update public.agent_review_cases set status='APPROVED',revision=revision+1,updated_at=now() where id=v_case.id;
 insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
 values(f.id,'ACCEPT','Vinculado valor ao spec '||s.code||' para produto '||v_product||', sem alias',p_actor);
 return jsonb_build_object('status','APPROVED','productId',v_product,'specCode',s.code,'decisionId',v_event,'noAliasCreated',true);
end;$function$;

CREATE OR REPLACE FUNCTION public.s27_operator_spec_decision(p_finding uuid, p_fingerprint text, p_target_spec bigint, p_action text, p_numeric_value numeric, p_is_present boolean, p_measurement_method text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 f public.agent_findings;r public.agent_runs;s public.specs;
 v_alias text;v_key text;v_unit text;v_hash text;
 v_case public.agent_review_cases;v_evt uuid;v_alias_target bigint;v_conflict bigint;
 v_result jsonb;v_exists boolean;v_origin jsonb;
begin
 if p_action is null or p_action not in ('LINK','LEARN','BOTH','REJECT') or p_finding is null
 or length(coalesce(p_fingerprint,''))<16 or p_actor is null
 then raise exception 'OPERATOR_SPEC_COMMAND_INVALID';end if;
 if not exists(select 1 from public.profiles where id=p_actor and status='active'
  and lower(role::text) in ('admin','master'))
 then raise exception 'OPERATOR_NOT_AUTHORIZED';end if;
 select * into f from public.agent_findings where id=p_finding for update;
 if not found or f.fingerprint is distinct from p_fingerprint
 or f.finding_type<>'UNMATCHED_SPEC'
 or f.proposal->>'reviewOnly' is distinct from 'true'
 then raise exception 'OPERATOR_SPEC_FINDING_INELIGIBLE';end if;
 select * into r from public.agent_runs where id=f.run_id;
 v_origin:=public.s27_operator_spec_source(f,r);
 if v_origin is null then raise exception 'OPERATOR_SPEC_RUN_INELIGIBLE';end if;
 if v_origin->>'kind'='OFFICIAL_HTML' and p_action in ('LEARN','BOTH')
 then raise exception 'OPERATOR_GLOBAL_ALIAS_EVIDENCE_INVALID';end if;
 if p_action='REJECT' then
   if exists(select 1 from public.agent_reviews where finding_id=f.id and decision='ACCEPT')
    or exists(select 1 from public.agent_operator_spec_value_bindings where finding_id=f.id)
   then raise exception 'OPERATOR_SPEC_ALREADY_APPROVED';end if;
   select exists(select 1 from public.agent_reviews where finding_id=f.id and decision='REJECT')
    into v_exists;
   if v_exists then return jsonb_build_object('status','ALREADY_REJECTED');end if;
   insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
    values(f.id,'REJECT','Rejeitado pelo operador sem modificação canônica',p_actor);
   return jsonb_build_object('status','REJECTED');
 end if;
 if p_target_spec is null then raise exception 'OPERATOR_SPEC_TARGET_REQUIRED';end if;
 select * into s from public.specs where id=p_target_spec and is_active=true for share;
 if not found or (s.type not in ('binary','numeric') and not
   (v_origin->>'kind'='OFFICIAL_HTML' and p_action='LINK' and s.type='scale')) then
  raise exception 'OPERATOR_SPEC_TARGET_INVALID';end if;
 if exists(select 1 from public.agent_reviews where finding_id=f.id and decision='REJECT')
 then raise exception 'OPERATOR_SPEC_ALREADY_REJECTED';end if;
 if p_action in ('LEARN','BOTH') then
   if s.type is distinct from f.proposal->>'kind' then raise exception 'OPERATOR_GLOBAL_ALIAS_TYPE_MISMATCH';end if;
   v_unit:=nullif(btrim(f.proposal->>'inputUnit'),'');
   if s.type='numeric' and (v_unit is null or
     lower(v_unit) is distinct from lower(coalesce(s.unit,''))) then
     raise exception 'OPERATOR_GLOBAL_ALIAS_UNIT_MISMATCH';end if;
   if s.type='binary' and v_unit is not null then
     raise exception 'OPERATOR_GLOBAL_ALIAS_UNIT_MISMATCH';end if;
   v_alias:=nullif(btrim(f.proposal->>'sourceLabel'),'');
   v_hash:=f.payload->>'sourceDocumentSha256';
   if coalesce(length(v_alias),0)<5 or length(v_alias)>200 or
    v_hash !~ '^[a-f0-9]{64}$'
    or not exists(select 1 from public.agent_evidence e where e.finding_id=f.id
      and e.metadata->>'sourceSha256'=v_hash and length(coalesce(e.excerpt,''))>0)
   then raise exception 'OPERATOR_GLOBAL_ALIAS_EVIDENCE_INVALID';end if;
   if exists(select 1 from public.agent_evidence e where e.finding_id=f.id and
     (e.excerpt ~* 'VALIDAR' or e.excerpt ~* 'TBD'))
     or (v_hash='c680751f5cbed9e7773fc9170fe2fcf22486b96014ab4b55af83e418dd2ee138'
       and lower(v_alias) like '%pneus traseiros%')
   then raise exception 'OPERATOR_GLOBAL_ALIAS_UNVERIFIED_SOURCE';end if;
   -- Global learning needs an unambiguous conceptual phrase; never teach
   -- one vehicle's range interpretation or a generic label across all marques.
   v_key:=regexp_replace(lower(btrim(v_alias)),'[[:space:]]+',' ','g');
   if v_key ~* '(autonomia|eletrica combinada|elétrica combinada|wltp|inmetro)'
    or v_key in ('potência','potencia','torque','bateria','largura',
      'altura','comprimento','peso','autonomia','consumo','motor')
   then raise exception 'OPERATOR_GLOBAL_ALIAS_AMBIGUOUS';end if;
   perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('GLOBAL_SPEC_ALIAS:'||v_key||':'||s.type,14));
   select a.target_spec_id into v_conflict from public.spec_field_aliases a
    where a.alias_key=v_key and a.value_type=s.type and a.status='CONFIRMED'
    and a.target_spec_id<>s.id limit 1;
   if found then raise exception 'OPERATOR_GLOBAL_ALIAS_CONFLICT';end if;
 end if;
 -- Both operations occur in the same Postgres transaction. If learning
 -- fails, a preceding value link is rolled back atomically.
 if p_action in ('LINK','BOTH') then
   v_result:=public.s27_operator_bind_document_value(
    p_finding,p_fingerprint,p_target_spec,p_numeric_value,p_is_present,
    p_measurement_method,true,p_actor);
 end if;
 if p_action in ('LEARN','BOTH') then
   select a.target_spec_id into v_alias_target from public.spec_field_aliases a
    where a.alias_key=v_key and a.value_type=s.type and a.source_context_key='GLOBAL'
      and a.status='CONFIRMED' limit 1;
   if found and v_alias_target<>s.id then raise exception 'OPERATOR_GLOBAL_ALIAS_CONFLICT';end if;
   insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
    source_snapshot_fingerprint,source_observed_at,status)
    values('s27:operator-global-alias:'||f.id::text,'SPEC_AMBIGUOUS','AGENT_PLATFORM',
      f.id::text,f.fingerprint,f.created_at,'WAITING')
    on conflict(scope_key) do nothing;
   select * into v_case from public.agent_review_cases
    where scope_key='s27:operator-global-alias:'||f.id::text for update;
   if v_case.source_snapshot_fingerprint<>f.fingerprint then
     raise exception 'OPERATOR_GLOBAL_ALIAS_STALE';end if;
   if v_case.status<>'APPROVED' then
     if v_case.status<>'WAITING' then raise exception 'OPERATOR_GLOBAL_ALIAS_CASE_NOT_WAITING';end if;
     insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,
      action,resulting_status,actor_id,idempotency_key,canonical_kind,canonical_target_ref,
      effect_receipt,note)
     values(v_case.id,v_case.revision,f.fingerprint,'MERGE','APPROVED',p_actor,
       's27:operator-global-alias:'||f.id::text,'SPEC_FIELD',s.id::text,
       jsonb_build_object('scope','GLOBAL','specId',s.id,'label',v_alias,
         'sourceFindingId',f.id,'noVehicleValueWritten',p_action='LEARN'),
       'Alias semântico global confirmado pelo operador')
     returning id into v_evt;
     if v_alias_target is null then
       insert into public.spec_field_aliases(locale,category_key,source_context_key,
        value_type,alias,alias_key,target_spec_id,decision_event_id,source_reference,status)
       values('pt-BR',coalesce(nullif(s.spec_set,''),'GENERAL'),'GLOBAL',
        s.type,v_alias,v_key,s.id,v_evt,f.payload->>'sourceUrl','CONFIRMED');
     end if;
     update public.agent_review_cases set status='APPROVED',revision=revision+1,
       updated_at=now() where id=v_case.id;
     if p_action='LEARN' then
       insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
       values(f.id,'ACCEPT','Alias GLOBAL criado sem vincular valor ao veículo',p_actor);
     end if;
   end if;
 end if;
 return jsonb_build_object('status','APPROVED','action',p_action,
  'specCode',s.code,'linked',p_action in ('LINK','BOTH'),
  'globalAlias',p_action in ('LEARN','BOTH'),
  'vehicleProductId',case when p_action in ('LINK','BOTH') then f.subject->>'productId' else null end);
end;
$function$;
