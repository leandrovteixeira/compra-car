-- QA regression. No decisions, real jobs or catalog writes.
begin;
set local search_path='';
create temp table msrp_examples as select * from public.product_public_prices with no data;
insert into pg_temp.msrp_examples(id,product_id,amount,currency_code,price_type,status,starts_on,ends_on,published_at,source_snapshot)
select id,id,amount,'BRL','msrp','published','2026-12-23','2026-12-31','2026-12-23','{"panel":{"commercialTerms":"lote"}}'
from (values (1296,129900),(1297,139900)) t(id,amount);
do $test$
declare src text:=pg_get_viewdef('public.vw_product_public_price_periods'::regclass);
begin
 if strpos(src,'public.product_public_prices')=0 then raise exception 'Unexpected view';end if;
 execute 'create temp view periods as '||replace(src,'public.product_public_prices','pg_temp.msrp_examples');
end $test$;
create temp view cases as select p.*,d,public.qa_s28k_msrp_status(d,p.starts_on,p.ends_on,p.next_starts_on) result
from pg_temp.periods p cross join (values(date '2026-12-30'),(date '2027-01-04'),(date '2027-01-10')) t(d);
do $test$
begin
 if (select count(*) from pg_temp.cases where amount=case product_id when 1296 then 129900 else 139900 end
   and ends_on='2026-12-31' and commercial_terms='lote'
   and result=case when d='2026-12-30' then 'CURRENT' else 'LAST_KNOWN' end)<>6
   or public.qa_s28k_msrp_status('2027-01-04',null,null,null)<>'UNAVAILABLE' then raise exception 'period';end if;
 insert into pg_temp.msrp_examples(id,product_id,amount,currency_code,price_type,status,starts_on,published_at)
 select id+10,product_id,amount+1000,'BRL','msrp','published','2027-01-10','2027-01-10' from pg_temp.msrp_examples;
 if (select count(*) from pg_temp.cases where result<>'UNAVAILABLE')<>6
 or (select count(*) from pg_temp.cases where result='CURRENT' and d='2027-01-10' and amount in (130900,140900) and ends_on is null)<>2
 or (select count(*) from pg_temp.cases where d='2027-01-04' and result='LAST_KNOWN')<>2 then raise exception 'replacement';end if;
 update pg_temp.msrp_examples set status='archived' where id=1306;
 update pg_temp.msrp_examples set status='rejected' where id=1307;
 if exists(select from pg_temp.cases where d='2027-01-10' and result<>'UNAVAILABLE')
 or (select count(*) from pg_temp.msrp_examples)<>4 then raise exception 'withdrawal';end if;
end $test$;
set local search_path=public;

create temp table observed as select * from public.agent_price_observations with no data;
do $test$
declare src text:=pg_get_functiondef('public.qa_s28h_record_price(public.products,jsonb,uuid,jsonb)'::regprocedure);
 pr public.products; panel jsonb; receipt jsonb;
begin
 src:=replace(src,'FUNCTION public.qa_s28h_record_price','FUNCTION pg_temp.record_price');
 src:=replace(src,'public.agent_price_observations','pg_temp.observed');
 src:=replace(src,'public.vw_current_product_public_prices','(select 1296 as product_id,129900 as amount) v');
 if src not like '%FUNCTION pg_temp.record_price%' or src not like '%insert into pg_temp.observed%' then raise exception 'Unexpected writer';end if;
 src:=split_part(src,'select id into prior',1)||'raise exception ''Unexpected finding''; end $function$';
 execute src;
 select * into strict pr from public.products where id=1296;
 select jsonb_build_object('source_url',s.source_url,'observed_at',s.observed_at,'id',s.id,'v',v) into strict panel
 from public.agent_source_snapshots s cross join lateral jsonb_array_elements(s.semantic_document->'vehicles') v
 where s.id='5675bb5c-e3a9-4b1b-8abd-365c9ecde671' and v->>'version'='PRO';
 for i in 1..2 loop
   receipt:=pg_temp.record_price(pr,panel,gen_random_uuid(),'{"amount":129900,"observationOnly":true,"lastKnown":true}'::jsonb);
   if receipt->>'state' is distinct from 'REFRESH_REQUIRED' or receipt->>'published' is distinct from 'false' then raise exception 'invalid receipt';end if;
 end loop;
 if (select count(*) from pg_temp.observed)<>1 then raise exception 'duplicate or missing';end if;
end $test$;
do $test$
begin
 if (select count(*) from public.qa_s28h_price_review_evidence(array['0b69c40e-58dd-4a01-a0ac-d37c52fc999a','63d73c81-03d8-423f-ac50-d3649c432df2','faac591b-bc55-4367-a435-fd5315cbe705','38d9fe12-b9bb-45ef-a897-970ec83cb349']::uuid[]) e
   where verified and case when finding_id in ('0b69c40e-58dd-4a01-a0ac-d37c52fc999a','63d73c81-03d8-423f-ac50-d3649c432df2')
    then period->>'startsOn' is null and period->>'effectiveStartsOn'='2026-12-23'
     and period->>'endsOn'='2026-12-31' and period->>'commercialTerms' is not null
     and observed_amount=case when finding_id='0b69c40e-58dd-4a01-a0ac-d37c52fc999a' then 129900 else 139900 end
    else period->>'startsOn'='2026-12-04' and period->>'effectiveStartsOn'='2026-12-04' end)<>4
 then raise exception 'QA evidence changed';end if;
end $test$;
-- With the current supervised QA policy, expect REFRESH_REQUIRED.
do $test$
declare src text:=pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure);
begin
 src:=replace(src,'FUNCTION public.qa_s28h_gap','FUNCTION pg_temp.price_cycle');
 src:=replace(src,'from public.vw_current_product_public_prices where product_id=pr.id limit 1','from (select 129900 as amount,true as is_last_known) mock');
 src:=replace(src,'receipt:=public.qa_s28h_apply(p,pr,stage,panel,k,quote);','raise exception ''Unexpected job'';');
 if src like '%public.qa_s28h_apply(%' or src not like '%FUNCTION pg_temp.price_cycle%' then raise exception 'Unexpected function';end if;
 execute src;
end $test$;
select pg_temp.price_cycle(p,pr,'PRICE_INTELLIGENCE',null,null) cycle from (select * from public.qa_execution_policy_revisions order by version desc limit 1) p cross join public.products pr where pr.id=1296;
rollback;
