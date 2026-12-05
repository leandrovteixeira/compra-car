-- Run only against an empty, disposable copy of the relevant QA schema.
begin;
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
  fixture_proposal jsonb;
  result jsonb;
  fprint text;
  family uuid := gen_random_uuid();
  i int;
begin
  insert into auth.users(id) values(actor),(seller);
  insert into profiles(id,role,status) values(actor,'admin','active'),(seller,'seller','active');
  insert into brand_identities(market,canonical_name,canonical_key,status) values('BR','Jeep','jeep','ACTIVE');
  insert into agent_runs(id,agent_type,status,market,started_at,completed_at) values(run,'SPEC_INTELLIGENCE','COMPLETED','BR',now(),now());
  insert into specs(id,type,unit,spec_set,detail_pt,detail,is_active,group_name,equipment_group,code) values(11,'binary',null,'Controle','Controle A','Controle A',true,'Interior','Teste','TEST_11'),(12,'binary',null,'Controle','Controle B','Controle B',true,'Interior','Teste','TEST_12'),(13,'numeric','inch','Tela','Tela','Tela',true,'Interior','Teste','TEST_13'),(14,'scale',null,'Teto','Electric','Electric',true,'Interior','Teste','TEST_14');

  for i in 1..8 loop
    mmv := gen_random_uuid();
    finding := gen_random_uuid();
    case_id := gen_random_uuid();
    cases := array_append(cases,case_id);
    fprint := 'fingerprint-' || i;
    insert into agent_findings(id,run_id,finding_type,fingerprint,title,requires_review) values(finding,run,'SEMANTIC_SPEC_REVIEW',fprint,'Synthetic',true);
    insert into catalog_mmvs(id,market,brand,model,status,official_version_label,identity_key,source_finding_id,last_confirmed_finding_id) values(mmv,'BR','Jeep','Compass','ACTIVE','COMPASS FIXTURE '||i||' 2027','fixture:'||i,finding,finding);
    insert into products(id,mmv_id,brand,model,version,model_year,is_active) values(i,mmv,'Jeep','Compass','Fixture '||i,2027,true);
    insert into catalog_mmv_model_years(mmv_id,model_year,status,source_finding_id,last_confirmed_finding_id) values(mmv,2027,'ACTIVE',finding,finding);
    if i<>7 then insert into catalog_mmv_fipe_mappings(mmv_id,model_year_hint,status,source_kind,fipe_code,fipe_model_label,source_url,confidence) values(mmv,2027,'CONFIRMED','FIPE','000000-0','Fixture','https://veiculos.fipe.org.br/',1); end if;
    evidence := jsonb_build_object('text','Evid?ncia sint?tica','sourceUrl','https://www.jeep.com.br/compass/monte.html',
      'mmvId',mmv,'modelYear',2027,'market','BR','brand','Jeep','model','Compass','version','COMPASS FIXTURE '||i||' 2027','manufacturerVersionCode','675CA21');
    fixture_proposal := jsonb_build_object('schemaVersion','canonical-spec-review-v1',
      'links',jsonb_build_array(jsonb_build_object('selectionId','link','productId',i,'mmvId',mmv,
        'modelYear',2027,'manufacturerVersionCode','675CA21','fipeCode','000000-0','specId',case when i=6 then 13 when i=8 then 14 else 11 end,
        'kind',case when i=6 then 'numeric' when i=8 then 'scale' else 'binary' end,
        'value',case when i=6 then '10.25'::jsonb when i=8 then '"Electric"'::jsonb else 'true'::jsonb end,
        'unit',case when i=6 then 'mm' else null end,
        'verified',true,'conflict',false,'evidence',evidence,'evidenceHash',encode(sha256(convert_to(evidence::text,'UTF8')),'hex'))),
      'aliases',jsonb_build_array(jsonb_build_object('selectionId','alias',
        'specId',case when i=4 then 12 else 11 end,'kind','binary','categoryKey','Controle','locale','pt-BR',
        'sourceContextKey','GLOBAL','label',case when i in (1,4) then 'Alias comum' else 'Alias do caso '||i end,
        'verified',true,'conflict',false,'evidence',evidence,'evidenceHash',encode(sha256(convert_to(evidence::text,'UTF8')),'hex'))));
    if i=4 then
      fixture_proposal := jsonb_set(fixture_proposal,'{links,0,specId}','12');
    end if;
    update agent_findings set proposal=fixture_proposal,subject_key=case_id::text where id=finding;
    insert into agent_review_cases(id,scope_key,source_kind,case_kind,status,revision,source_ref,source_snapshot_fingerprint,source_observed_at) values(case_id,'fixture:'||i,'AGENT_PLATFORM','SPEC_AMBIGUOUS','WAITING',1,finding::text,fprint,now());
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
    perform public.s27_commit_spec_review(cases[5],1,'fingerprint-5',seller,'reject-005','REJECT');
    raise exception 'seller accepted';
  exception when raise_exception then if sqlerrm<>'S27_ADMIN_REQUIRED' then raise; end if; end;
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
  insert into spec_scale_families(id,group_name,equipment_group,spec_set) values(family,'Interior','Teste','Teto');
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
