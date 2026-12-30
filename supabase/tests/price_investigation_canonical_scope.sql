-- QA-only regression. No provider, durable job or canonical mutation.
begin;
set local statement_timeout='20s';
do $test$
declare pid int;c jsonb;pr public.products;m public.catalog_mmvs;p public.qa_execution_policy_revisions;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 foreach pid in array array[1220,1221,1222,1223,1240,1241,1354] loop
  select * into strict pr from public.products where id=pid;
  select * into strict m from public.catalog_mmvs where id=pr.mmv_id;
  c:=public.qa_price_chain_candidate(pid::text);
  if c is null or c->>'hash' !~ '^[a-f0-9]{64}$' or (c->>'usd')::numeric<=0
    or octet_length(c->>'wire')+1024>8192 then raise exception 'BOUNDED_CANONICAL_CANDIDATE_REQUIRED %',pid;end if;
  if ((((c->>'wire')::jsonb->>'input')::jsonb)#>>'{target,version}') is distinct from m.official_version_label
   or ((((c->>'wire')::jsonb->>'input')::jsonb)#>>'{target,mmvId}') is distinct from m.id::text
  then raise exception 'CANONICAL_IDENTITY_BINDING_LOST %',pid;end if;
 end loop;
 if exists(select from public.catalog_mmv_fipe_mappings where mmv_id=(select mmv_id from public.products where id=1354) and status='CONFIRMED')
 then raise exception 'NO_FIPE_FIXTURE_CHANGED';end if;
 if public.qa_price_chain_candidate('1173') is not null or public.qa_price_chain_candidate('1296') is not null
 or public.qa_price_chain_candidate('1297') is not null then raise exception 'EXISTING_PRICE_REOPENED';end if;
 if md5(pg_get_functiondef('public.qa_price_review_contract(uuid)'::regprocedure))<>'ee83e61d2eaf82eaf5100dd09295693e'
 or md5(pg_get_functiondef('public.qa_review_actionability(text,uuid)'::regprocedure))<>'a4c86026e18f1117ac1268ad47da5130'
 then raise exception 'PUBLICATION_OR_INTEGRITY_CHANGED';end if;
 if md5(to_jsonb(p)::text)<>'c704e2d3a7b96dcb102e15304db660e8' then raise exception 'POLICY_CHANGED';end if;
end $test$;
rollback;
