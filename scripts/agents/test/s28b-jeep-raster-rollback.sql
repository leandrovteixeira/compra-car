-- QA-only authorized zero-provider test, all policy/jobs/values reverted.
begin;
set local statement_timeout='35s';
do $test$
declare p public.qa_execution_policy_revisions;e jsonb;entries jsonb:='[]';w jsonb;receipt jsonb;
 j public.agent_jobs;v public.agent_spec_source_validities;capture public.agent_runs;
 manifest jsonb;claim jsonb;refs jsonb:='[]';original uuid;new_id uuid;
 result jsonb;n int;before_values int;bad jsonb;
begin
 select count(*) into before_values from public.product_specs;
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 for e in select value from jsonb_array_elements(p.profiles#>'{fipePilot,entries}') loop
   manifest:=public.qa_s28b_jeep_raster_manifest((e#>>'{target,productId}')::integer);
   w:=(e->>'wire')::jsonb||jsonb_build_object('extractionRevision','JEEP_RASTER_V1','rasterClaimsHash',manifest->>'hash');
   receipt:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE','Jeep',e->'target',null);
   entries:=entries||jsonb_build_array(e||jsonb_build_object('wire',w::text,'hash',encode(sha256(convert_to(w::text,'UTF8')),'hex'),'evidenceVersion',receipt->>'evidenceVersion'));
 end loop;
 if jsonb_array_length(entries)<>2 then raise exception 'TEST_TWO_SCOPES';end if;
 bad:=jsonb_set(entries->0,'{wire}',to_jsonb(jsonb_set(((entries->0)->>'wire')::jsonb,'{rasterClaimsHash}',to_jsonb(repeat('0',64)))::text));
 bad:=jsonb_set(bad,'{hash}',to_jsonb(encode(sha256(convert_to(bad->>'wire','UTF8')),'hex')));
 if public.qa_s28b_spec_source_entry_valid(bad,true) then raise exception 'TEST_WRONG_CLAIMS_HASH';end if;
 perform public.qa_s28_authorize_fipe_batch(p.version,p.actor_id,gen_random_uuid(),entries,'Rollback verified raster extraction and canonical reconciliation test');
 select * into j from public.claim_next_agent_job();
 if j.id is null or j.status<>'RUNNING' or j.job_type<>'SPEC_INTELLIGENCE' then raise exception 'TEST_RASTER_NOT_CLAIMED';end if;
 select * into v from public.agent_spec_source_validities where id=(j.input->>'specSourceValidityId')::uuid;
 select * into capture from public.agent_runs where id=v.source_run_id;
 manifest:=public.qa_s28b_jeep_raster_manifest((j.input#>>'{s28Planner,target,productId}')::integer);
 for claim in select value from jsonb_array_elements(manifest->'claims') loop
   original:=null;
   select f.id into original from public.agent_findings f join public.agent_runs r on r.id=f.run_id
    where r.run_mode='OFFICIAL_VERSION_SPEC_SOURCE_FIRST' and r.status='COMPLETED'
      and f.subject->>'productId'=j.input#>>'{s28Planner,target,productId}'
      and f.proposal->>'sourceLabel'=case claim->>'targetCode'
       when 'PW_0011' then 'Potência máxima' when 'PW_0020' then 'Número de marchas'
       when 'EX_0037' then 'Teto solar panorâmico' when 'PW_0001' then 'Tipo de propulsão' else claim->>'label' end;
   if original is not null then refs:=refs||jsonb_build_array(jsonb_build_object('ordinal',claim->'ordinal','findingId',original));end if;
 end loop;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,config_snapshot)
 values(j.id,'SPEC_INTELLIGENCE','COMPLETED','BR','Jeep','deterministic','OFFICIAL_RASTER_SPEC_DOCUMENT','JEEP_RASTER_V1',now(),now(),
  jsonb_build_object('productId',manifest->'productId','modelYear',2027,'pdfSha256',capture.input->>'pdfSha256','pdfUrl',capture.input->>'pdfUrl'),
  jsonb_build_object('rasterClaims',manifest->'claims','claimsHash',manifest->>'hash','originalFindingRefs',refs),'{"qaOnly":true,"maximumUsd":0,"maximumProviderCalls":0}');
 for claim in select value from jsonb_array_elements(manifest->'claims') loop
   if exists(select from jsonb_array_elements(refs) x where x->>'ordinal'=claim->>'ordinal') then continue;end if;
   new_id:=gen_random_uuid();
   insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,proposal,payload)
   values(new_id,j.id,'UNMATCHED_SPEC',encode(sha256(convert_to(new_id::text,'UTF8')),'hex'),claim->>'ordinal','Rollback raster claim','Verified PDF replay',true,
     j.input#>'{s28Planner,target}',jsonb_build_object('action','SPEC_AMBIGUOUS','reviewOnly',true),jsonb_build_object('sourceOrdinal',claim->'ordinal'));
 end loop;
 result:=public.qa_s28b_reconcile_spec_document(j.id);
 if (result->>'applied')::integer<>(case when manifest->>'productId'='1240' then 42 else 43 end)
   or (result->>'globalSpecsCreated')::integer<>0
 then raise exception 'TEST_EXACT_DICTIONARY_APPLICATION: %',result;end if;
 select count(*) into n from public.product_specs;
 receipt:=public.qa_s28b_reconcile_spec_document(j.id);
 if receipt<>result or (select count(*) from public.product_specs)<>n
 then raise exception 'TEST_REPEATED_COMMIT_DUPLICATED_VALUES';end if;
 if n-before_values<>(result->>'applied')::integer then raise exception 'TEST_VALUE_COUNT';end if;
 if (select count(*) from public.agent_spec_selected_values where product_id=(manifest->>'productId')::integer and is_confirmed)<>(result->>'applied')::integer
 then raise exception 'TEST_SELECTED_VALUES';end if;
 if exists(select from public.agent_spec_source_validity_decisions where source_validity_id=v.id)
   or exists(select from public.agent_spend_reservations where job_id=j.id)
 then raise exception 'TEST_HUMAN_OR_FINANCIAL_SIDE_EFFECT';end if;
 if has_function_privilege('authenticated','public.qa_s28b_reconcile_spec_document(uuid)','execute')
   or has_function_privilege('anon','public.qa_s28b_reconcile_spec_document(uuid)','execute')
 then raise exception 'TEST_PUBLIC_WRITE_PERMISSION';end if;
end $test$;
select 'RASTER_EXACT_HASH_CANONICAL_VALUES_ORIGINAL_REUSE_IDEMPOTENCY_NO_GLOBAL_CREATION_NO_SPEND' as result;
rollback;
