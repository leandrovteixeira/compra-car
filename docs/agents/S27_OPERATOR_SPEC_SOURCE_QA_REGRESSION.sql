-- QA read-only regression for the published Compass review evidence.
do $test$
declare
  f public.agent_findings;
  r public.agent_runs;
  source jsonb;
begin
  select * into strict f from public.agent_findings
    where id='bc48117c-42f7-4463-9560-72bc621658e6';
  select * into strict r from public.agent_runs where id=f.run_id;
  source:=public.s27_operator_spec_source(f,r);
  if source->>'kind' is distinct from 'OPERATOR_DOCUMENT'
    or source->>'page' is distinct from '1'
    or f.subject->>'productId' is distinct from '1238'
    or f.proposal->>'rawValue' is distinct from '1632'
    or f.proposal->>'inputUnit' is distinct from 'mm'
    or f.proposal->'candidateCodes' is distinct from '["DM_0003"]'::jsonb
  then raise exception 'S27_TEST_HEIGHT_DOCUMENT_NOT_ELIGIBLE'; end if;

  if exists(select 1 from public.agent_findings a
    join public.agent_runs b on b.id=a.run_id
    where b.id='bccedfe3-2e35-44ba-9444-47a063198e39'
      and public.s27_operator_spec_source(a,b)->>'kind' is distinct from 'OPERATOR_DOCUMENT')
  then raise exception 'S27_TEST_ORIGINAL_PDF_REGRESSION'; end if;

  if (select count(*) from public.agent_findings a join public.agent_runs b on b.id=a.run_id
    where b.id='bb46f8ab-bcb3-4f56-a5a9-42d987a79b74'
      and public.s27_operator_spec_source(a,b)->>'kind'='OFFICIAL_HTML'
      and public.s27_operator_spec_source(a,b)->>'page' is null)<>24
  then raise exception 'S27_TEST_CONFIGURATOR_REGRESSION'; end if;

  select * into strict f from public.agent_findings
    where id='f1662527-359f-4e24-aa1f-886f9fd0332e';
  select * into strict r from public.agent_runs where id=f.run_id;
  f.payload:=jsonb_set(f.payload,'{availability}','"UNKNOWN"');
  if public.s27_operator_spec_source(f,r) is not null
  then raise exception 'S27_TEST_CONDITIONAL_EQUIPMENT_ACCEPTED'; end if;
  f.payload:=jsonb_set(f.payload,'{availability}','"STD"');
  f.subject:=jsonb_set(f.subject,'{modelYear}','2026');
  if public.s27_operator_spec_source(f,r) is not null
  then raise exception 'S27_TEST_WRONG_MY_ACCEPTED'; end if;
  f.subject:=jsonb_set(f.subject,'{modelYear}','2027');
  f.payload:=jsonb_set(f.payload,'{sourceExcerpt}','"Altered source"');
  if public.s27_operator_spec_source(f,r) is not null
  then raise exception 'S27_TEST_ALTERED_EVIDENCE_ACCEPTED'; end if;

  if has_function_privilege('authenticated','public.s27_operator_spec_decision(uuid,text,bigint,text,numeric,boolean,text,uuid)','EXECUTE')
    or has_function_privilege('anon','public.s27_operator_spec_decision(uuid,text,bigint,text,numeric,boolean,text,uuid)','EXECUTE')
  then raise exception 'S27_TEST_OPERATOR_RPC_EXPOSED'; end if;
end;
$test$;
