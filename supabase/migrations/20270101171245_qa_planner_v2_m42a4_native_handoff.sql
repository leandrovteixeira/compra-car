-- Shared compatibility handoff. Read/inspection only; no jobs, reserves, sends or authority change.
set local lock_timeout='2s';set local statement_timeout='8s';
create function bootsy_planner_v2.native_research_capability(o bootsy_planner_v2.obligations) returns text
language plpgsql stable security definer set search_path='' as $f$
declare pid bigint;n bigint;
begin
 if o.goal not in('PRICE_RESEARCH','SPEC_RESEARCH') then return null;end if;
 if o.entity_ref->>'kind'='PRODUCT' then
  select p.id into pid from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
   where p.id::text=o.entity_ref->>'id' and p.is_active and m.status='ACTIVE' and m.market=o.entity_ref->>'market'
    and public.qa_s28f_key(p.brand)=public.qa_s28f_key(o.entity_ref->>'brand')
    and public.qa_s28f_key(m.brand)=public.qa_s28f_key(p.brand)
    and exists(select from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year=p.model_year and y.status='ACTIVE');
  if pid is null then return null;end if;
  return case o.goal when 'PRICE_RESEARCH' then 'existing-price@V1' else 'existing-spec@V1' end;
 elsif o.entity_ref->>'kind'='MMV' then
  select count(*) into n from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
   where m.id::text=o.entity_ref->>'id' and p.is_active and m.status='ACTIVE' and m.market=o.entity_ref->>'market'
    and public.qa_s28f_key(p.brand)=public.qa_s28f_key(o.entity_ref->>'brand')
    and public.qa_s28f_key(m.brand)=public.qa_s28f_key(p.brand)
    and exists(select from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year=p.model_year and y.status='ACTIVE');
  if n=1 then return 'EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1';end if;
 end if;
 return null;
end $f$;
revoke all on function bootsy_planner_v2.native_research_capability(bootsy_planner_v2.obligations) from public,anon,authenticated,service_role;

-- Probe only one bounded target BEFORE canonical/source work. The selected native request
-- still passes the unchanged request builder, official snapshot, hash and temporal validation.
do $patch$ declare d text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.inspect_one_execution_evidence()'::regprocedure);
 if position('and a.decision->>''financialClass''=''PREFLIGHT_REQUIRED''' in d)=0
  or position('j:=bootsy_planner_v2.read_candidate_request(o,p);' in d)=0
  or position('order by e.checked_at nulls first,a.goal_key limit 1 for update of a skip locked;' in d)=0
 then raise exception 'M44_NATIVE_INSPECTOR_DRIFT';end if;
 d:=replace(d,'declare o bootsy_planner_v2.obligations;','declare native_cap text;o bootsy_planner_v2.obligations;');
 d:=replace(d,'and a.decision->>''financialClass''=''PREFLIGHT_REQUIRED''',
  'and (a.decision->>''financialClass''=''PREFLIGHT_REQUIRED'' or (a.decision->>''capability''=''ENTITY_SOURCE_RESEARCH@V1'' and a.goal in(''PRICE_RESEARCH'',''SPEC_RESEARCH'') and a.entity_ref->>''kind'' in(''PRODUCT'',''MMV'')))');
 d:=replace(d,'j:=bootsy_planner_v2.read_candidate_request(o,p);',
  'if o.decision->>''capability''=''ENTITY_SOURCE_RESEARCH@V1'' then
    native_cap:=bootsy_planner_v2.native_research_capability(o);
    if native_cap is null then raise exception ''V2_NATIVE_CANONICAL_SCOPE_REQUIRED'';end if;
    o.decision:=jsonb_set(o.decision,''{capability}'',to_jsonb(native_cap));
   end if;
   j:=bootsy_planner_v2.read_candidate_request(o,p);');
 d:=replace(d,'''reference'',concat(''official-request:'',j.input->>''hash''),',
  '''reference'',concat(''official-request:'',j.input->>''hash''),''capability'',o.decision->>''capability'',');
 if position('''capability'',o.decision->>''capability''' in d)=0 then raise exception 'M44_NATIVE_PROOF_DRIFT';end if;
 execute d;
end $patch$;
