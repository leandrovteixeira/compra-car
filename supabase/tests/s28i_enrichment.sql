-- QA snapshot regression. No jobs, calls or configuration writes.
begin;
do $$
declare p public.qa_execution_policy_revisions; j public.agent_jobs; a text; x jsonb; pid text;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 foreach a in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  foreach pid in array array['1233','1234'] loop
   x:=public.qa_s28i_candidate(a,'KIA',pid);
   if a='PRICE_INTELLIGENCE' and x is not null then raise exception 'REPEATED_PRICE';end if;
   j.job_type:=a;j.brand:='KIA';j.market:='BR';j.input:=x||jsonb_build_object('provider','flight-paid','revision',p.version);
   if public.qa_s28_flight_match(p,j,false) then raise exception 'UNAUTHORIZED';end if;
  end loop;
 end loop;
 -- In-memory copies only. Never persist test configuration.
 p.profiles:=jsonb_set(p.profiles,'{operationalChange}', '{"after":{"aiGate":true}}');
 p.profiles:=jsonb_set(p.profiles,'{brandPlanner,limitsByStage,SPEC_INTELLIGENCE,maxInputTokens}','0');
 if public.qa_s28i_finance(p,'KIA',0.001,false,'SPEC_INTELLIGENCE',500)<>'TOKEN_LIMIT' then raise exception 'TOKEN_TEST'; end if;
 if public.qa_s28_finance_reason(p,'KIA',100,false)<>'JOB_LIMIT' then raise exception 'LIMIT_TEST';end if;
 p.profiles:=jsonb_set(p.profiles,'{brandPlanner,limitsByStage,SPEC_INTELLIGENCE}',p.profiles#>'{brandPlanner,limitsByStage,MMV_DISCOVERY}');
 p.profiles:=jsonb_set(p.profiles,'{agentSchedules,SPEC_INTELLIGENCE,autoRun}','true');
 if public.qa_s28i_finance(p,'KIA',0.002,false,'SPEC_INTELLIGENCE',1000)<>'ELIGIBLE' then raise exception 'ADMISSION_TEST';end if;
 if public.qa_s28i_finance(p,'KIA',0.002,false,'SPEC_INTELLIGENCE',8192)<>'TOKEN_LIMIT' then raise exception 'BYTES_TEST';end if;
 p.global_slots:=0;
 if public.qa_s28_finance_reason(p,'KIA',0.001,false)<>'SLOT_BUSY' then raise exception 'SLOT_TEST';end if;
end $$;
select qa_s28i_candidate('SPEC_INTELLIGENCE','KIA','1233')->>'scope' candidate,qa_s28i_candidate('SPEC_INTELLIGENCE','KIA','1234')->>'scope' ex;
do $$
declare j public.agent_jobs; src text; c jsonb; p public.products; panel jsonb; n int;
begin
 select * into j from public.agent_jobs where input->>'provider'='flight-paid' and status='COMPLETED' order by created_at desc limit 1;
 if found and public.qa_s28_flight_finish(j.id,j.claimed_at,null) is distinct from j.run_id then raise exception 'RESTART_REPLAY';end if;
 -- Parse a synthetic clause in an isolated copy. No enqueue or usage records.
 src:=pg_get_functiondef('public.qa_s28i_candidate(text,text,text,uuid)'::regprocedure);
 execute replace(replace(src,'public.qa_s28i_candidate','pg_temp.fixture_candidate'),
   'body:=panel#>>''{v,excerpt}'';', 'body:=''Teste • Faróis dianteiros com regulagem de altura por ajuste elétrico'';');
 c:=pg_temp.fixture_candidate('SPEC_INTELLIGENCE','KIA','1234');
 if c is null or not (((c->>'wire')::jsonb->>'input')::jsonb->'choices' ? 'EX_0013')
 or encode(sha256(convert_to(c->>'wire','UTF8')),'hex')<>c->>'hash' then raise exception 'EVIDENCE_SCOPE';end if;
 for p in select * from public.products where id in (1233,1234) loop
  panel:=public.qa_s28i_sheet(p,public.qa_s28h_panel(p));
  if panel is null then raise exception 'MISSING_SHEET';end if;
  select count(*) into n from public.qa_s28i_extract(panel) where code='AD_0009';
  if (p.id=1233) is distinct from (n=1) then raise exception 'TRIM_MISMATCH';end if;
  if exists(select from public.qa_s28i_extract(panel) h join public.specs s on s.code=h.code and s.is_active
   where not exists(select from public.product_specs ps where ps.product_id=p.id and ps.equipment_id=s.id
    and (ps.value,ps.is_present) is not distinct from (h.amount,h.present))) then raise exception 'UNRESOLVED_OR_CONFLICT';end if;
 end loop;
end $$;
select p.id,a->>'id',count(x.code),array_agg(x.code) filter(where x.amount is not null or x.code in ('EX_0035','AD_0009','CO_0032')) codes from products p cross join lateral (select qa_s28i_sheet(p,qa_s28h_panel(p)) a) q left join lateral qa_s28i_extract(a) x on true where p.id in(1233,1234) group by 1,2;
rollback;
