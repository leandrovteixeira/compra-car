-- Synthetic findings only. Never decide any of the five real findings. Always rollback.
begin;
set local statement_timeout='30s';
do $test$
declare r public.agent_runs; f public.agent_findings; j public.agent_jobs;
  actor uuid:='ec3c98e1-7f24-4710-9dbb-58872cee44dd'; i int; outcome jsonb;
  original_year_updated timestamptz; first_updated timestamptz; first_id uuid;
  before_other jsonb; before_hash text; old_target jsonb; reviews_before int; jobs_before int;
begin
  select count(*) into reviews_before from public.agent_reviews where finding_id in
    ('e3555365-2fa9-4f25-b66c-4e5597ae7976','8394ac09-1c57-4726-a1e6-9fb66a724a66');
  select input into before_other from public.agent_jobs where id='209ad06a-a822-4d3a-af1c-2482d84371e0';
  select updated_at into original_year_updated from public.catalog_mmv_model_years where id='5c6b50e3-9a4b-478f-bc69-51e7d62b50fa';
  old_target:='{"mmvId":"1c1ab753-6d5e-4268-b34b-2370fa760629","model":"Compass","version":"BLACKHAWK HURRICANE FLEX 2027","modelYear":2027,"productId":"1240"}';
  before_hash:=public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','Jeep',old_target,null)->>'evidenceVersion';
  for i in 0..1 loop
    select * into strict r from public.agent_runs where id='3aae4453-46a2-4855-a4dd-d1a360b91de5';
    r.id:=gen_random_uuid(); r.input:='{"fixture":"SYNTHETIC_ROLLBACK_NOT_OPERATOR_REVIEW"}';
    insert into public.agent_runs select (r).*;
    select * into strict f from public.agent_findings where id='e3555365-2fa9-4f25-b66c-4e5597ae7976';
    f.id:=gen_random_uuid();f.run_id:=r.id;f.fingerprint:=encode(sha256(convert_to(f.id::text,'UTF8')),'hex');
    f.subject_key:='SYNTHETIC:'||f.id::text;
    f.subject:=jsonb_set(f.subject,'{modelYear}',to_jsonb(2028+i));
    f.proposal:=jsonb_set(f.proposal,'{modelYear}',to_jsonb(2028+i));
    f.title:='SYNTHETIC TEST ONLY';
    insert into public.agent_findings select (f).*;
    select * into strict j from public.agent_jobs where id='69ce4d93-6097-4edd-b7eb-d734e51df4ff';
    j.id:=gen_random_uuid();j.run_id:=r.id;j.input:=jsonb_build_object('mmvId',f.subject->>'mmvId',
      's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',f.fingerprint));
    insert into public.agent_jobs select (j).*;
    select count(*) into jobs_before from public.agent_jobs;
    if i=0 then
      outcome:=public.s26_decide_model_year(f.id,f.fingerprint,'ACCEPT',actor);
      first_id:=(outcome->>'modelYearId')::uuid;
      select updated_at into first_updated from public.catalog_mmv_model_years where id=first_id;
      if not exists(select from public.agent_jobs where id=j.id and
        input#>>'{s28Planner,downstream,0,target,modelYear}'='2028') then raise exception 'TEST_NO_REPLAN'; end if;
      outcome:=public.s26_decide_model_year(f.id,f.fingerprint,'ACCEPT',actor);
      if outcome->>'idempotent'<>'true'
        or (select updated_at from public.catalog_mmv_model_years where id=first_id) is distinct from first_updated
        or (select count(*) from public.agent_reviews where finding_id=f.id)<>1
        or (select count(*) from public.products where mmv_id=(f.subject->>'mmvId')::uuid and model_year=2028)<>1
      then raise exception 'TEST_DUPLICATE_REVIEW_MUTATED_CANONICAL'; end if;
    else
      perform public.s26_decide_model_year(f.id,f.fingerprint,'REJECT',actor);
      if exists(select from public.catalog_mmv_model_years where source_finding_id=f.id)
        or not exists(select from public.agent_jobs where id=j.id and
          input#>>'{s28Planner,downstream,0,reason}'='UPSTREAM_REVIEW_REJECTED')
      then raise exception 'TEST_REJECT_APPLIED'; end if;
    end if;
    if (select count(*) from public.agent_jobs)<>jobs_before then raise exception 'TEST_DUPLICATE_JOB'; end if;
  end loop;
  if (select updated_at from public.catalog_mmv_model_years where id='5c6b50e3-9a4b-478f-bc69-51e7d62b50fa') is distinct from original_year_updated
    or (public.qa_s28b_stage_proposal('PRICE_INTELLIGENCE','Jeep',old_target,null)->>'evidenceVersion') is distinct from before_hash
    or (select input from public.agent_jobs where id='209ad06a-a822-4d3a-af1c-2482d84371e0') is distinct from before_other
    or (select count(*) from public.agent_reviews where finding_id in
      ('e3555365-2fa9-4f25-b66c-4e5597ae7976','8394ac09-1c57-4726-a1e6-9fb66a724a66'))<>reviews_before
  then raise exception 'TEST_UNRELATED_SCOPE_CHANGED'; end if;
end $test$;
select 'SYNTHETIC_ACCEPT_REJECT_DUPLICATE_YEAR_ISOLATION_PASSED_REAL_REVIEWS_UNTOUCHED' as result;
rollback;
