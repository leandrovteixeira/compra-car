\set ON_ERROR_STOP on
begin;
create role anon;
create role authenticated;
create role service_role;
create extension unaccent;
create schema auth;
create function auth.uid() returns uuid language sql as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.profiles(id uuid primary key, role text, status text);
create table public.agent_review_cases(id uuid primary key, source_kind text, case_kind text, status text,
 revision bigint, source_ref text, source_snapshot_fingerprint text, updated_at timestamptz);
create table public.agent_runs(id uuid primary key, agent_type text, status text, market text);
create table public.agent_findings(id uuid primary key, run_id uuid, finding_type text, fingerprint text,
 requires_review boolean, proposal jsonb, subject_key text, created_at timestamptz default now());
create table public.agent_decision_events(id uuid primary key default gen_random_uuid(), case_id uuid,
 prior_case_revision bigint, snapshot_fingerprint text, action text, resulting_status text,
 actor_id uuid,idempotency_key text unique,effect_receipt jsonb,note text,unique(case_id,prior_case_revision));
create table public.specs(id bigint primary key,type text,unit text,spec_set text,detail_pt text,detail text,is_active boolean);
create table public.catalog_mmvs(id uuid primary key,market text,brand text,model text,status text,official_version_label text,powertrain_label text);
create table public.mmv_aliases(canonical_mmv_id uuid,status text,market text,brand_key text,model_key text,commercial_powertrain_key text,alias_key text);
create table public.brand_identities(market text,canonical_key text,status text);
create table public.products(id bigint primary key,mmv_id uuid,brand text,model text,model_year int,is_active boolean);
create table public.catalog_mmv_model_years(mmv_id uuid,model_year int,status text);
create table public.catalog_mmv_fipe_mappings(mmv_id uuid,model_year_hint int,status text,source_kind text,fipe_code text);
create table public.spec_scale_family_options(family_id uuid,spec_id bigint);
create table public.product_specs(product_id bigint,equipment_id bigint,value numeric(14,4),is_present boolean,input_unit text,
 constraint product_specs_product_id_equipment_id_key unique(product_id,equipment_id));
create table public.spec_field_aliases(id uuid primary key,locale text,category_key text,source_context_key text,value_type text,
 alias text,alias_key text,target_spec_id bigint,decision_event_id uuid references public.agent_decision_events,
 source_reference text,status text default 'CONFIRMED',
 unique(locale,category_key,source_context_key,value_type,alias_key));
\ir S27_SHARED_SPEC_REVIEW_GUARD_DRAFT.sql
\ir S27_CANONICAL_SPEC_REVIEW_DRAFT.sql

DO $test$
declare
  actor uuid := gen_random_uuid();
  seller uuid := gen_random_uuid();
  run uuid := gen_random_uuid();
  mmv uuid;
  cases uuid[] := '{}';
  finding uuid;
  case_id uuid;
  evidence jsonb;
  payload jsonb;
  result jsonb;
  fprint text;
  family uuid := gen_random_uuid();
  i int;
begin
  insert into profiles values(actor,'admin','active'),(seller,'seller','active');
  perform set_config('request.jwt.claim.sub',actor::text,true);
  insert into brand_identities values('BR','jeep','ACTIVE');
  insert into agent_runs values(run,'SPEC_INTELLIGENCE','COMPLETED','BR');
  insert into specs values(11,'binary',null,'Controle',null,null,true),(12,'binary',null,'Controle',null,null,true),
    (13,'numeric','inch','Tela',null,null,true),(14,'scale',null,'Teto','El?trico','Electric',true);

  for i in 1..8 loop
    mmv := gen_random_uuid();
    finding := gen_random_uuid();
    case_id := gen_random_uuid();
    cases := array_append(cases,case_id);
    fprint := 'fingerprint-' || i;
    insert into catalog_mmvs values(mmv,'BR','Jeep','Compass','ACTIVE','Version '||i,'Flex');
    insert into products values(i,mmv,'Jeep','Compass',2027,true);
    insert into catalog_mmv_model_years values(mmv,2027,'ACTIVE');
    if i<>7 then insert into catalog_mmv_fipe_mappings values(mmv,2027,'CONFIRMED','FIPE','000000-0'); end if;
    evidence := jsonb_build_object('text','Evid?ncia sint?tica','sourceUrl','https://www.jeep.com.br/compass/monte.html',
      'mmvId',mmv,'modelYear',2027,'market','BR','brand','Jeep','model','Compass','version','Version '||i,'manufacturerVersionCode','675CA21');
    payload := jsonb_build_object('schemaVersion','canonical-spec-review-v1',
      'links',jsonb_build_array(jsonb_build_object('selectionId','link','productId',i,'mmvId',mmv,
        'modelYear',2027,'manufacturerVersionCode','675CA21','fipeCode','000000-0','specId',case when i=6 then 13 when i=8 then 14 else 11 end,
        'kind',case when i=6 then 'numeric' when i=8 then 'scale' else 'binary' end,
        'value',case when i=6 then '10.25'::jsonb when i=8 then '"El?trico"'::jsonb else 'true'::jsonb end,
        'unit',case when i=6 then 'mm' else null end,
        'verified',true,'conflict',false,'evidence',evidence,'evidenceHash',encode(sha256(convert_to(evidence::text,'UTF8')),'hex'))),
      'aliases',jsonb_build_array(jsonb_build_object('selectionId','alias',
        'specId',case when i=4 then 12 else 11 end,'kind','binary','categoryKey','Controle','locale','pt-BR',
        'sourceContextKey','GLOBAL','label',case when i in (1,4) then 'Alias comum' else 'Alias do caso '||i end,
        'verified',true,'conflict',false,'evidence',evidence,'evidenceHash',encode(sha256(convert_to(evidence::text,'UTF8')),'hex'))));
    if i=4 then
      payload := jsonb_set(payload,'{links,0,specId}','12');
    end if;
    insert into agent_findings values(finding,run,'SEMANTIC_SPEC_REVIEW',fprint,true,payload,case_id::text,now());
    insert into agent_review_cases values(case_id,'AGENT_PLATFORM','SPEC_AMBIGUOUS','WAITING',1,finding::text,fprint,now());
  end loop;
  perform public.s27_commit_spec_review(cases[1],1,'fingerprint-1',actor,'learn-001','LEARN',null,'alias');
  if (select count(*) from product_specs)<>0 or (select count(*) from spec_field_aliases)<>1
  then raise exception 'LEARN propagated'; end if;
  perform public.s27_commit_spec_review(cases[2],1,'fingerprint-2',actor,'link-002','LINK','link');
  result := public.s27_commit_spec_review(cases[2],1,'fingerprint-2',actor,'link-002','LINK','link');
  if result->>'replayed'<>'true' or (select count(*) from product_specs where product_id=2)<>1
  then raise exception 'LINK replay failed'; end if;
  perform public.s27_commit_spec_review(cases[3],1,'fingerprint-3',actor,'both-003','BOTH','link','alias');
  if (select count(*) from product_specs where product_id=3)<>1 or (select count(*) from spec_field_aliases)<>2
  then raise exception 'BOTH failed'; end if;
  begin
    perform public.s27_commit_spec_review(cases[4],1,'fingerprint-4',actor,'both-004','BOTH','link','alias');
    raise exception 'alias conflict unexpectedly accepted';
  exception when raise_exception then if sqlerrm<>'S27_ALIAS_CONFLICT' then raise; end if; end;
  if exists(select 1 from product_specs where product_id=4) or exists(select 1 from agent_decision_events d where d.case_id=cases[4])
  then raise exception 'rollback failed'; end if;
  begin
    perform set_config('request.jwt.claim.sub',seller::text,true);
    perform public.s27_commit_spec_review(cases[5],1,'fingerprint-5',seller,'reject-005','REJECT');
    raise exception 'seller accepted';
  exception when raise_exception then if sqlerrm<>'S27_ADMIN_REQUIRED' then raise; end if; end;
  perform set_config('request.jwt.claim.sub',actor::text,true);
  perform public.s27_commit_spec_review(cases[5],1,'fingerprint-5',actor,'reject-005','REJECT');
  if exists(select 1 from product_specs where product_id=5) then raise exception 'reject mutated catalog'; end if;
  begin
    perform public.s27_commit_spec_review(cases[6],1,'fingerprint-6',actor,'link-006','LINK','link');
    raise exception 'invalid unit accepted';
  exception when raise_exception then if sqlerrm<>'S27_NUMERIC_UNIT_INVALID' then raise; end if; end;
  begin
    perform public.s27_commit_spec_review(cases[7],1,'fingerprint-7',actor,'link-007','LINK','link');
    raise exception 'missing fipe accepted';
  exception when raise_exception then if sqlerrm<>'S27_MMV_MY_FIPE_NOT_CONFIRMED' then raise; end if; end;
  begin
    perform public.s27_commit_spec_review(cases[8],1,'fingerprint-8',actor,'link-008','LINK','link');
    raise exception 'unresolved scale accepted';
  exception when raise_exception then if sqlerrm<>'S27_SCALE_NOT_VERIFIED' then raise; end if; end;
  update agent_findings f set proposal=jsonb_set(f.proposal,'{links,0,unit}','"inch"')
    where f.id=(select c.source_ref::uuid from agent_review_cases c where c.id=cases[6]);
  perform public.s27_commit_spec_review(cases[6],1,'fingerprint-6',actor,'numeric-ok','LINK','link');
  if not exists(select 1 from product_specs where product_id=6 and equipment_id=13 and value=10.25 and input_unit='inch')
    then raise exception 'numeric spec not preserved'; end if;
  insert into spec_scale_family_options values(family,14);
  update agent_findings f set proposal=jsonb_set(f.proposal,'{links,0,scaleFamilyId}',to_jsonb(family))
    where f.id=(select c.source_ref::uuid from agent_review_cases c where c.id=cases[8]);
  perform public.s27_commit_spec_review(cases[8],1,'fingerprint-8',actor,'scale-ok','LINK','link');
  if not exists(select 1 from product_specs where product_id=8 and equipment_id=14 and is_present and value is null)
    then raise exception 'scale option not preserved'; end if;
  begin
    perform public.s27_commit_spec_review(cases[2],1,'fingerprint-2',actor,'link-new','LINK','link');
    raise exception 'stale decision accepted';
  exception when raise_exception then if sqlerrm<>'S27_STALE_CASE' then raise; end if; end;
  begin
    perform public.s27_commit_spec_review(cases[4],1,'wrong-fingerprint',actor,'stale-fingerprint','REJECT');
    raise exception 'wrong fingerprint accepted';
  exception when raise_exception then if sqlerrm<>'S27_STALE_CASE' then raise; end if; end;
  update agent_findings f set proposal=jsonb_set(f.proposal,'{links,0,evidenceHash}','"tampered"')
    where f.id=(select c.source_ref::uuid from agent_review_cases c where c.id=cases[7]);
  begin
    perform public.s27_commit_spec_review(cases[7],1,'fingerprint-7',actor,'tampered','LINK','link');
    raise exception 'wrong evidence hash accepted';
  exception when raise_exception then if sqlerrm<>'S27_EVIDENCE_NOT_VERIFIED' then raise; end if; end;
  if has_function_privilege('authenticated','public.s27_commit_spec_review(uuid,bigint,text,uuid,text,text,text,text,text)','EXECUTE')
  then raise exception 'authenticated execute grant leaked'; end if;
end;
$test$;
rollback;
