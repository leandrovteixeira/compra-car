-- Sprint 27: Operator review bindings, QA only.
-- Applied to QA Supabase shfsjyjxmgwnlexmdkcs, NOT to production.
-- Versioned reference of the running SQL. Review before promoting.

create table if not exists public.agent_operator_spec_value_bindings (
 finding_id uuid primary key references public.agent_findings(id) on delete restrict,
 product_id bigint not null references public.products(id),
 model_year integer not null check(model_year between 2000 and 2100),
 spec_id bigint not null references public.specs(id),
 numeric_value numeric,
 is_present boolean,
 input_unit text,
 measurement_method text not null check(length(measurement_method) between 2 and 60),
 source_sha256 text not null check(source_sha256 ~ '^[a-f0-9]{64}$'),
 source_url text not null,
 source_page integer not null check(source_page between 1 and 500),
 operator_confirmed_applicability boolean not null check(operator_confirmed_applicability),
 actor_id uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 constraint operator_binding_value_shape check ((numeric_value is null) <> (is_present is null))
);
alter table public.agent_operator_spec_value_bindings enable row level security;
revoke all on public.agent_operator_spec_value_bindings from public,anon,authenticated;
grant select on public.agent_operator_spec_value_bindings to service_role;

create table if not exists public.agent_operator_mmv_links (
 finding_id uuid primary key references public.agent_findings(id) on delete restrict,
 mmv_id uuid not null references public.catalog_mmvs(id),
 finding_fingerprint text not null,
 actor_id uuid not null references public.profiles(id),
 created_at timestamptz not null default now()
);
alter table public.agent_operator_mmv_links enable row level security;
revoke all on public.agent_operator_mmv_links from public,anon,authenticated;
grant select on public.agent_operator_mmv_links to service_role;

CREATE OR REPLACE FUNCTION public.s27_operator_bind_document_value(p_finding uuid, p_fingerprint text, p_target_spec bigint, p_numeric_value numeric, p_is_present boolean, p_measurement_method text, p_confirm_applicability boolean, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f public.agent_findings; r public.agent_runs; s public.specs; prod public.products;
 existing public.product_specs; binding public.agent_operator_spec_value_bindings;
 v_product bigint;v_my integer;v_unit text;v_sha text;v_source text;v_page integer;
 v_raw text;v_label text;v_case public.agent_review_cases;v_event uuid;v_method text;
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
 or f.proposal->>'reviewOnly' <> 'true' or f.payload->>'sourceAuthority'<>'OPERATOR_UPLOADED_UNVERIFIED'
 or (f.payload->>'sourcePage') is null
 then raise exception 'OPERATOR_FINDING_NOT_ELIGIBLE';end if;
 select * into r from public.agent_runs where id=f.run_id;
 if not found or r.status<>'COMPLETED' or r.run_mode<>'OPERATOR_DOCUMENT_INBOX_REVIEW' or r.market<>'BR' or r.agent_type<>'SPEC_INTELLIGENCE'
 then raise exception 'OPERATOR_RUN_NOT_VERIFIED';end if;
 v_product:=(f.subject->>'productId')::bigint;
 v_my:=(f.subject->>'modelYear')::integer;
 select * into prod from public.products where id=v_product;
 if not found or prod.brand is distinct from r.brand or prod.model is distinct from f.subject->>'model'
 or prod.version is distinct from f.subject->>'officialVersionLabel'
 or prod.model_year is distinct from v_my or prod.mmv_id is null
 then raise exception 'OPERATOR_PRODUCT_SCOPE_MISMATCH';end if;
 select * into s from public.specs where id=p_target_spec and is_active=true;
 if not found or s.type not in ('numeric','binary') then raise exception 'OPERATOR_SPEC_INVALID';end if;
 if (s.type='numeric' and (p_numeric_value is null or p_is_present is not null))
 or (s.type='binary' and (p_numeric_value is not null or p_is_present is null))
 then raise exception 'OPERATOR_TYPE_MISMATCH';end if;
 if p_numeric_value is not null and (abs(p_numeric_value)>10000000) then raise exception 'OPERATOR_VALUE_OUT_OF_RANGE';end if;
 v_unit:=nullif(btrim(f.proposal->>'inputUnit'),'');
 if s.type='numeric' and (v_unit is null or lower(v_unit) is distinct from lower(coalesce(s.unit,'')))
 then raise exception 'OPERATOR_UNIT_MISMATCH';end if;
 if s.type='binary' and v_unit is not null then raise exception 'OPERATOR_BINARY_UNIT_INVALID';end if;
 v_sha:=f.payload->>'sourceDocumentSha256';
 v_source:=f.payload->>'sourceUrl';v_page:=(f.payload->>'sourcePage')::integer;
 v_label:=f.proposal->>'sourceLabel';v_raw:=f.proposal->>'rawValue';
 if coalesce(length(v_label),0)<2 or coalesce(length(v_raw),0)<1 or v_sha !~ '^[a-f0-9]{64}$'
 or v_source not like 'https://shfsjyjxmgwnlexmdkcs.supabase.co/storage/v1/object/authenticated/import-engine-documents/agent-spec-inbox/%'
 or v_page not between 1 and 500
 or not exists(select 1 from public.agent_evidence e where e.finding_id=f.id
 and e.metadata->>'sourceSha256'=v_sha and coalesce(length(e.excerpt),0)>0)
 then raise exception 'OPERATOR_SOURCE_EVIDENCE_MISSING';end if;
 if exists(select 1 from public.agent_evidence e where e.finding_id=f.id and
  (coalesce(e.excerpt,'')~* '\mVALIDAR\M' or coalesce(e.excerpt,'')~* '\mTBD\M'))
 then raise exception 'OPERATOR_SOURCE_MARKED_UNVERIFIED';end if;
 -- This B10 source had rear tire size marked VALIDAR outside the captured short excerpt.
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
 'isPresent',p_is_present,'measurementMethod',v_method,'documentHash',v_sha,'sourcePage',v_page,'noAliasCreated',true),
 'Valor validado para o produto, sem criar alias reutilizável')
 returning id into v_event;
 update public.agent_review_cases set status='APPROVED',revision=revision+1,updated_at=now() where id=v_case.id;
 insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
 values(f.id,'ACCEPT','Vinculado valor ao spec '||s.code||' para produto '||v_product||', sem alias',p_actor);
 return jsonb_build_object('status','APPROVED','productId',v_product,'specCode',s.code,'decisionId',v_event,'noAliasCreated',true);
end;$function$
;

CREATE OR REPLACE FUNCTION public.s27_operator_link_existing_mmv(p_finding uuid, p_fingerprint text, p_target_mmv uuid, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f public.agent_findings;r public.agent_runs;m public.catalog_mmvs;
 prev public.agent_operator_mmv_links;v_case public.agent_review_cases;v_id uuid;
 v_brand text;v_model text;v_version text;
begin
 if p_actor is null or not exists(select 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master')) then
  raise exception 'MMV_OPERATOR_NOT_AUTHORIZED';end if;
 if p_finding is null or p_target_mmv is null or length(coalesce(p_fingerprint,''))<16 then
  raise exception 'MMV_OPERATOR_INVALID_ARGUMENTS';end if;
 select * into f from public.agent_findings where id=p_finding for update;
 if not found or f.fingerprint is distinct from p_fingerprint or
  f.finding_type not in ('AMBIGUOUS_MMV','POSSIBLE_NEW_MMV','PRODUCT_YEAR_CONFLICT')
 then raise exception 'MMV_OPERATOR_FINDING_INELIGIBLE';end if;
 select * into r from public.agent_runs where id=f.run_id;
 if not found or r.status<>'COMPLETED' or r.market<>'BR' or
  r.agent_type not in ('MMV_DISCOVERY','PRODUCT_YEAR') then
  raise exception 'MMV_OPERATOR_SOURCE_RUN_INVALID';end if;
 select * into m from public.catalog_mmvs where id=p_target_mmv and market='BR' and status='ACTIVE';
 if not found then raise exception 'MMV_OPERATOR_TARGET_NOT_ACTIVE';end if;
 v_brand:=coalesce(nullif(btrim(f.subject->>'brand'),''),r.brand);
 v_model:=nullif(btrim(f.subject->>'model'),'');
 v_version:=nullif(btrim(f.subject->>'officialVersionLabel'),'');
 if lower(m.brand) is distinct from lower(v_brand) or lower(m.model) is distinct from lower(v_model)
 then raise exception 'MMV_OPERATOR_BRAND_MODEL_CONFLICT';end if;
 if v_version is not null and
 lower(regexp_replace(v_version,'[^[:alnum:]]','','g')) is distinct from
 lower(regexp_replace(coalesce(m.official_version_label,''),'[^[:alnum:]]','','g'))
 then raise exception 'MMV_OPERATOR_VERSION_CONFLICT';end if;
 select * into prev from public.agent_operator_mmv_links where finding_id=f.id;
 if found then
  if prev.mmv_id=p_target_mmv and prev.finding_fingerprint=p_fingerprint
  then return jsonb_build_object('status','ALREADY_LINKED','mmvId',m.id);end if;
  raise exception 'MMV_OPERATOR_ALREADY_DECIDED';end if;
 insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
 source_snapshot_fingerprint,source_observed_at,status)
 values('s27:operator-mmv:'||f.id::text,'MMV_AMBIGUOUS','AGENT_PLATFORM',f.id::text,f.fingerprint,f.created_at,'WAITING')
 on conflict(scope_key) do nothing;
 select * into v_case from public.agent_review_cases where scope_key='s27:operator-mmv:'||f.id::text for update;
 if v_case.status<>'WAITING' or v_case.source_snapshot_fingerprint is distinct from f.fingerprint
 then raise exception 'MMV_OPERATOR_STALE_REVIEW';end if;
 insert into public.agent_operator_mmv_links(finding_id,mmv_id,finding_fingerprint,actor_id)
 values(f.id,m.id,f.fingerprint,p_actor);
 insert into public.agent_decision_events(case_id,prior_case_revision,snapshot_fingerprint,action,
 resulting_status,actor_id,idempotency_key,canonical_kind,canonical_target_ref,effect_receipt,note)
 values(v_case.id,v_case.revision,f.fingerprint,'MERGE','APPROVED',p_actor,
 's27:operator-mmv:'||f.id::text,'MMV',m.id::text,
 jsonb_build_object('linkedExisting',true,'mmvId',m.id,'findingId',f.id,'noNewMmv',true),
 'Vinculado finding ambíguo a MMV existente sem recriar identidade')
 returning id into v_id;
 update public.agent_review_cases set status='APPROVED',revision=revision+1,updated_at=now() where id=v_case.id;
 insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
 values(f.id,'ACCEPT','MMV existente vinculado: '||m.id::text,p_actor);
 return jsonb_build_object('status','APPROVED','mmvId',m.id,'decisionId',v_id,'noNewMmv',true);
end;$function$
;

revoke all on function public.s27_operator_bind_document_value(uuid,text,bigint,numeric,boolean,text,boolean,uuid) from public,anon,authenticated;
grant execute on function public.s27_operator_bind_document_value(uuid,text,bigint,numeric,boolean,text,boolean,uuid) to service_role;
revoke all on function public.s27_operator_link_existing_mmv(uuid,text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.s27_operator_link_existing_mmv(uuid,text,uuid,uuid) to service_role;
