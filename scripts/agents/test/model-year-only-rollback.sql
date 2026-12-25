-- QA regression against copies of the live functions and tables. No persisted writes or sequences.
begin;
set local search_path=pg_temp,public;
create temp table products as select * from public.products;
create temp table product_specs as select * from public.product_specs;
create temp table product_price_offers as select * from public.product_price_offers;
create temp sequence my_only_product_id start 1000000000;
create temp sequence my_only_spec_id start 1000000000;
create temp sequence my_only_offer_id start 1000000000;
alter table pg_temp.products alter id set default nextval('pg_temp.my_only_product_id');
alter table pg_temp.product_specs alter id set default nextval('pg_temp.my_only_spec_id');
alter table pg_temp.product_price_offers alter id set default nextval('pg_temp.my_only_offer_id');
do $copy$
declare fn text; src text;
begin
 foreach fn in array array['qa_products_my_only_guard()',
  'duplicate_product_simple(bigint,integer,integer,boolean)',
  'duplicate_product_simple(integer,smallint,smallint,boolean)',
  'duplicate_product_model_year(bigint,integer,integer,boolean)'] loop
  src:=pg_get_functiondef(('public.'||fn)::regprocedure);
  src:=replace(src,'FUNCTION public.','FUNCTION pg_temp.');
  src:=replace(src,'public.products','pg_temp.products');
  src:=replace(src,'SET search_path TO ''pg_catalog'', ''public''','SET search_path TO ''pg_temp'', ''public''');
  if src ~* '(insert into|update|delete from) public[.]' then raise exception 'Unexpected persisted writer';end if;
  execute src;
 end loop;
end $copy$;
create trigger my_only_guard before insert or update on pg_temp.products
 for each row execute function pg_temp.qa_products_my_only_guard();
do $cases$
declare pro bigint; max_id bigint; copy_id bigint; historical_id bigint; historical_py integer;
 null_id bigint; baseline_specs text; baseline_prices text; caught boolean;
begin
 select md5(string_agg(to_jsonb(s)::text,'' order by id)) into baseline_specs from pg_temp.product_specs s;
 select md5(string_agg(to_jsonb(p)::text,'' order by id)) into baseline_prices from pg_temp.product_price_offers p;
 insert into pg_temp.products(brand,model,version,model_year,production_year,is_active,is_public)
 values('QA MY only fixture','Arcfox T1','PRO',2027,1900,true,false) returning id into pro;
 insert into pg_temp.products(brand,model,version,model_year,is_active,is_public)
 values('QA MY only fixture','Arcfox T1','MAX',2027,true,false) returning id into max_id;
 if exists(select from pg_temp.products where id in(pro,max_id) and production_year is not null)
 then raise exception 'New product acquired manufacturing metadata';end if;
 update pg_temp.products set is_public=true where id in(pro,max_id);
 update pg_temp.products set is_public=false where id in(pro,max_id);
 update pg_temp.products set version='Max' where id=max_id;
 caught:=false;
 begin
  insert into pg_temp.products(brand,model,version,model_year,production_year)
   values(' QA MY only fixture ',' ARCFox  T1 ',' pro ',2027,2026);
 exception when unique_violation then caught:=true;end;
 if not caught then raise exception 'Same MY accepted with different historical metadata';end if;
 copy_id:=pg_temp.duplicate_product_simple(pro,2028,null,true);
 if not exists(select from pg_temp.products where id=copy_id and model_year=2028 and production_year is null)
 then raise exception 'MY-only duplication failed';end if;
 caught:=false;
 begin perform pg_temp.duplicate_product_simple(pro,2027,2099,true);
 exception when unique_violation then caught:=true;end;
 if not caught then raise exception 'Duplicate RPC bypassed MY identity';end if;
 select id,production_year into strict historical_id,historical_py from pg_temp.products
  where production_year is not null order by id limit 1;
 update pg_temp.products set production_year=1900,is_active=true,is_public=false where id=historical_id;
 if (select production_year from pg_temp.products where id=historical_id) is distinct from historical_py
 then raise exception 'Historical PY changed';end if;
 select id into strict null_id from pg_temp.products where production_year is null and id<1000000000 order by id limit 1;
 update pg_temp.products set production_year=model_year,is_public=false where id=null_id;
 if (select production_year from pg_temp.products where id=null_id) is not null
 then raise exception 'Historical NULL was backfilled';end if;
 if baseline_specs is distinct from(select md5(string_agg(to_jsonb(s)::text,'' order by id)) from pg_temp.product_specs s)
 or baseline_prices is distinct from(select md5(string_agg(to_jsonb(p)::text,'' order by id)) from pg_temp.product_price_offers p)
 then raise exception 'Unrelated specs or prices changed';end if;
end $cases$;
select jsonb_build_object('cases',10,'result','PASS','scope','temporary copies of live QA functions; rollback') proof;
rollback;
