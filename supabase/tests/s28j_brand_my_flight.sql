-- QA regression. Rollback checks and isolated synthetic parser inputs only.
begin;
do $$
declare p public.qa_execution_policy_revisions; test public.qa_execution_policy_revisions;
 a text; item jsonb; saved jsonb; n bigint; j public.agent_jobs;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.profiles#>>'{brandControls,BAIC,enabled}' is distinct from 'false' or exists(select from public.brand_connector_targets where brand='BAIC' and enabled)
 then raise exception 'BAIC_MUST_REMAIN_OFF';end if;
 if not exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b where b->>'key'='BAIC')
 then raise exception 'MISSING_SWITCH';end if;
 foreach a in array array['BRAND_CONNECTOR','PRODUCT_YEAR'] loop
  test:=p;
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,1100) is distinct from 'ELIGIBLE' then raise exception 'COST_%',a;end if;
  if public.qa_s28i_finance(test,'BAIC',0.002,false,a,1100) is distinct from 'BRAND_DISABLED' then raise exception 'OFF_%',a;end if;
  test.day_usd:=0.000001;
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,1100)<>'DAY_LIMIT' then raise exception 'BUDGET';end if;
  test:=p; test.global_slots:=0;
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,1100)<>'SLOT_BUSY' then raise exception 'SLOT';end if;
  test:=p; test.profiles:=jsonb_set(p.profiles,array['agentControls',a],'false');
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,1100)<>'AGENT_DISABLED' then raise exception 'AGENT';end if;
  test.profiles:=jsonb_set(p.profiles,array['brandPlanner','limitsByStage',a,'maxInputTokens'],'0');
  if public.qa_s28i_finance(test,'KIA',0.002,false,a,1100)<>'TOKEN_LIMIT' then raise exception 'TOKENS';end if;
  j.job_type:=a;j.market:='BR';j.brand:='KIA';j.input:=jsonb_build_object('provider','flight-paid','revision',p.version);
  if public.qa_s28_flight_match(p,j,false) then raise exception 'UNSCOPED';end if;
 end loop;
 -- Parser-only cases. No job, source, approval, reservation or provider call is created.
 select x into item from public.qa_s28j_options('BRAND_CONNECTOR','TEST',
  '{"text":"Versões • Example Touring R$ 124.500","vehicles":[]}', 'https://example.test/veiculos/example') x;
 if item->>'version' is distinct from 'Touring' then raise exception 'BRAND_PARSE';end if;
 if exists(select from public.qa_s28j_options('BRAND_CONNECTOR','TEST',
  '{"text":"Versões • Example pintura R$ 2.500","vehicles":[]}', 'https://example.test/veiculos/example'))
 then raise exception 'FALSE_POSITIVE';end if;
 if exists(select from public.qa_s28j_options('PRODUCT_YEAR','KIA',
  '{"vehicles":[{"model":"Niro","version":"EX","excerpt":"Niro EX linha 2027"}]}','https://example.test'))
 then raise exception 'DUPLICATE_YEAR';end if;
 if exists(select from public.qa_s28j_options('PRODUCT_YEAR','KIA',
  '{"vehicles":[{"model":"Niro","version":"EX","excerpt":"Niro EX promoção válida em 2027"}]}','https://example.test'))
 then raise exception 'DATE_AS_YEAR';end if;
end $$;
do $$
declare j public.agent_jobs; p public.qa_execution_policy_revisions; cnt integer;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select count(*) into cnt from public.agent_jobs;
 perform public.qa_s28j_expand(p);
 if cnt<>(select count(*) from public.agent_jobs) then raise exception 'UNEXPECTED_REPEAT';end if;
 for j in select * from public.agent_jobs where input->>'provider'='flight-paid' and status in ('FAILED','COMPLETED') and claimed_at is not null loop
  if public.qa_s28_flight_finish(j.id,j.claimed_at,null) is distinct from j.run_id then raise exception 'RESTART';end if;
 end loop;
end $$;
select b,(select count(*) from qa_s28j_sources(b)) pages,(select count(*) from qa_s28j_candidates('BRAND_CONNECTOR',b)) brand,(select count(*) from qa_s28j_candidates('PRODUCT_YEAR',b)) my from unnest(array['KIA','VOLKSWAGEN','JEEP','BAIC']) b;
rollback;
