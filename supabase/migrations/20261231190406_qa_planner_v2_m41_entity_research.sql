-- Research-only capability; no new producer, product, finding or financial ledger.
create function bootsy_authority.entity_research_scope(j public.agent_jobs) returns jsonb
language plpgsql stable security definer set search_path='' as $fn$
declare r jsonb:=j.input->'entityResearch'; k text; i text; g text; b text; m text;
begin
 if j.input->>'provider' is distinct from 'entity-source-research'
  or r->>'version' is distinct from 'ENTITY_SOURCE_RESEARCH_V1'
  or j.input->>'maximumProviderCalls' is distinct from '0'
  or j.input->>'maximumUsd' is distinct from '0'
  or r ?| array['productId','modelYear','amount','publish']
  or j.input ?| array['productId','modelYear','wire','usd'] then return null;end if;
 k:=r->>'kind';i:=r->>'id';g:=r->>'goal';
 if k in ('MM','MMV','SOURCE_OPPORTUNITY') and i !~ '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$'
  then return null;end if;
 if k='MM' and g in ('PRICE_RESEARCH','SPEC_RESEARCH') then
  select brand,model into b,m from public.catalog_models where id=i::uuid and market=j.market and status='ACTIVE';
 elsif k='MMV' and g in ('PRICE_RESEARCH','SPEC_RESEARCH') then
  select brand,model into b,m from public.catalog_mmvs where id=i::uuid and market=j.market and status='ACTIVE';
 elsif k='PRODUCT' and g in ('MM','PRICE_RESEARCH','SPEC_RESEARCH') and i ~ '^[1-9][0-9]{0,14}$' then
  select brand,model into b,m from public.products where id=i::bigint and status='ACTIVE';
 elsif k='SOURCE_OPPORTUNITY' and g='RESOLVE_IDENTITY' then
  select brand,model_hint into b,m from public.watcher_candidates where id=i::uuid and market=j.market;
 else return null;end if;
 if b is null or nullif(btrim(m),'') is null or public.qa_s28f_key(b) is distinct from public.qa_s28f_key(j.brand)
  or j.job_type is distinct from (case g when 'PRICE_RESEARCH' then 'PRICE_INTELLIGENCE'
   when 'SPEC_RESEARCH' then 'SPEC_INTELLIGENCE' when 'MM' then 'BRAND_CONNECTOR' else 'MMV_DISCOVERY' end)
 then return null;end if;
 return jsonb_build_object('request',r,'brand',b,'model',m);
exception when invalid_text_representation or numeric_value_out_of_range then return null;
end $fn$;
revoke all on function bootsy_authority.entity_research_scope(public.agent_jobs) from public,anon,authenticated,service_role;

create function public.qa_m41_register_entity_worker(p_boot timestamptz,p_commit text) returns void
language plpgsql security definer set search_path='' as $fn$
begin
 perform bootsy_authority.assert_current();
 update public.qa_runtime_worker_capabilities set capabilities=capabilities||'"ENTITY_SOURCE_RESEARCH_V1"'::jsonb
 where boot_at=p_boot and commit_sha=p_commit and not capabilities ? 'ENTITY_SOURCE_RESEARCH_V1';
 if not exists(select from public.qa_runtime_worker_capabilities where boot_at=p_boot and commit_sha=p_commit)
  then raise exception 'SOURCE_RESEARCH_WORKER_NOT_REGISTERED';end if;
end $fn$;
revoke all on function public.qa_m41_register_entity_worker(timestamptz,text) from public,anon,authenticated;
grant execute on function public.qa_m41_register_entity_worker(timestamptz,text) to service_role;

create function public.qa_m41_entity_research_context(p_job uuid,p_claimed timestamptz) returns jsonb
language plpgsql security definer set search_path='' as $fn$
declare j public.agent_jobs; c jsonb;
begin
 perform bootsy_authority.assert_execution('agent_jobs',p_job);
 perform public.qa_runtime_assert_claim(p_job,p_claimed);
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed for share;
 c:=bootsy_authority.entity_research_scope(j);
 if c is null then raise exception 'SOURCE_RESEARCH_SCOPE_INVALID';end if;
 return c;
end $fn$;
revoke all on function public.qa_m41_entity_research_context(uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.qa_m41_entity_research_context(uuid,timestamptz) to service_role;

create function public.qa_m41_entity_research_checkpoint(p_job uuid,p_claimed timestamptz,p_receipt jsonb) returns void
language plpgsql security definer set search_path='' as $fn$
declare c jsonb;
begin
 c:=public.qa_m41_entity_research_context(p_job,p_claimed);
 if p_receipt->>'version' is distinct from 'ENTITY_SOURCE_RESEARCH_V1'
  or p_receipt->'request' is distinct from c->'request'
  or p_receipt->>'providerCalls' is distinct from '0' or p_receipt->>'costUsd' is distinct from '0'
  or p_receipt->>'satisfiesCoverage' is distinct from 'false'
  or p_receipt->>'applicationAuthorized' is distinct from 'false'
  or coalesce(p_receipt->>'outcome','') not in ('INVESTIGATING','SOURCE_OBSERVED_APPLICABILITY_NOT_ESTABLISHED','SOURCE_UNAVAILABLE','SOURCE_INVESTIGATION_FAILED')
  or jsonb_typeof(p_receipt->'observations') is distinct from 'array'
  or jsonb_array_length(p_receipt->'observations')>3 or octet_length(p_receipt::text)>100000
 then raise exception 'SOURCE_RESEARCH_RECEIPT_INVALID';end if;
 update public.agent_jobs set input=input||jsonb_build_object('entityResearchReceipt',p_receipt),updated_at=now() where id=p_job;
end $fn$;
revoke all on function public.qa_m41_entity_research_checkpoint(uuid,timestamptz,jsonb) from public,anon,authenticated;
grant execute on function public.qa_m41_entity_research_checkpoint(uuid,timestamptz,jsonb) to service_role;

-- Preserve complete existing admission logic, ACLs and financial checks.
-- Refuse drift rather than overwriting a parallel deployment.
do $patch$ declare d text;begin
 select pg_get_functiondef('public.qa_runtime_job_lane(public.agent_jobs)'::regprocedure) into d;
 if md5(d)<>'aee42f1890a4fe72b78a7138d1009f85' then raise exception 'M41_RUNTIME_LANE_DRIFT';end if;
 d:=replace(d,'''flight-paid'',''commercial-source''','''entity-source-research'',''flight-paid'',''commercial-source''');
 execute d;
 select pg_get_functiondef('public.qa_runtime_job_contract(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure) into d;
 if md5(d)<>'03e48e63cce18d05921437d0fe67dc6b' then raise exception 'M41_RUNTIME_CONTRACT_DRIFT';end if;
 d:=replace(d,'elsif j.input->>''provider''=''runtime-spec-source'' then',
  'elsif j.input->>''provider''=''entity-source-research'' then
   ok:=bootsy_authority.entity_research_scope(j) is not null
     and public.qa_runtime_worker_ready(''ENTITY_SOURCE_RESEARCH_V1'')
     and j.created_by=p.actor_id and j.input->>''revision''=p.version::text;
  elsif j.input->>''provider''=''runtime-spec-source'' then');
 execute d;
end $patch$;
