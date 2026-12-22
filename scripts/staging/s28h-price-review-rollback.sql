-- Isolated Staging regression. Cloned functions write only to temporary tables.
begin;
create temp table agent_reviews (like public.agent_reviews including all);
create temp table product_public_prices (like public.product_public_prices including all);
create temp table agent_findings as select * from public.agent_findings
 where id in ('faac591b-bc55-4367-a435-fd5315cbe705','38d9fe12-b9bb-45ef-a897-970ec83cb349');
create temp table products as select * from public.products where id in (1233,1234);
create temp table audit_fixture (audit_actor uuid, price bigint);
do $test$
declare fn regprocedure; def text; name text; f record; result jsonb; actor uuid:=gen_random_uuid();
begin
 foreach fn in array array['public.publish_product_public_price(bigint,uuid,integer,uuid)'::regprocedure,
 'public.s28_decide_price_finding(uuid,text,uuid,text,date)'::regprocedure] loop
  def:=pg_get_functiondef(fn);
  foreach name in array array['agent_findings','agent_reviews','product_public_prices','products',
    'publish_product_public_price','s28_decide_price_finding'] loop
   def:=replace(def,'public.'||name,'pg_temp.'||name);
  end loop;
  -- Synthetic principal confined to this transaction. Do not use a real user or JWT.
  def:=replace(def,'auth.uid()',quote_literal(actor)||'::uuid');
  def:=regexp_replace(def,'perform public.assert_active_pricing_admin\([^)]+\);','','gi');
  def:=regexp_replace(def,'perform public.insert_pricing_publish_audit\([^;]+;',
    'insert into pg_temp.audit_fixture values(p_actor_id,price_record.id);','i');
  def:=replace(def,'perform public.rollover_product_public_price','raise exception ''UNEXPECTED_ROLLOVER''; --');
  def:=replace(def,'SECURITY DEFINER','SECURITY INVOKER');
  if def not like 'CREATE OR REPLACE FUNCTION pg_temp.%' or def ~* '(insert into|update|delete from) public\.'
     or def ~* 'perform public\.' then raise exception 'ISOLATION_FAILURE';end if;
  execute def;
 end loop;
 for f in select * from pg_temp.agent_findings loop
  begin
   result:=pg_temp.s28_decide_price_finding(f.id,f.fingerprint,null,'REJECT',null);
   if result->>'status' is distinct from 'REJECTED' or exists(select from pg_temp.product_public_prices where product_id=(f.subject->>'productId')::bigint)
    then raise exception 'REJECT_FAILED';end if;
   raise exception 'RESET_REJECT_FIXTURE';
  exception when raise_exception then
   if sqlerrm<>'RESET_REJECT_FIXTURE' then raise;end if;
  end;
  result:=pg_temp.s28_decide_price_finding(f.id,f.fingerprint,null,'ACCEPT',null);
  if result->>'status' is distinct from 'APPROVED' or not exists(
   select from pg_temp.product_public_prices p join pg_temp.audit_fixture a on a.price=p.id
   where p.product_id=(f.subject->>'productId')::bigint and p.amount=(f.proposal->>'amount')::numeric
    and p.currency_code='BRL' and p.starts_on='2026-12-04' and p.ends_on='2027-01-04'
    and p.status='published' and p.price_type='msrp' and p.source_reference='https://www.kia.com.br/niro'
    and p.source_snapshot->>'operatorReviewedFindingId'=f.id::text and p.source_snapshot->>'mmvId'=f.subject->>'mmvIdentity'
    and p.created_by=actor and p.published_by=actor and p.reviewed_by=actor and a.audit_actor=actor
  ) then raise exception 'PUBLICATION_FAILED';end if;
  begin
   perform pg_temp.s28_decide_price_finding(f.id,f.fingerprint,null,'ACCEPT',null);
   raise exception 'DUPLICATE_ACCEPTED';
  exception when raise_exception then if sqlerrm<>'S28_PRICE_REVIEW_STALE' then raise;end if;end;
 end loop;
 if (select count(*) from pg_temp.product_public_prices)<>2 or (select count(*) from pg_temp.agent_reviews)<>2
 then raise exception 'ROW_COUNT';end if;
end $test$;
select product_id,amount,currency_code,starts_on,ends_on,status from pg_temp.product_public_prices;
rollback;
