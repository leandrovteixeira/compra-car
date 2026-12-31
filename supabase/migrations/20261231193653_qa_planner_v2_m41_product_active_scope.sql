-- PRODUCT uses the canonical active flag, including private active products.
do $fix$ declare d text;needle text:='from public.products where id=i::bigint and status=''ACTIVE''';begin
 select pg_get_functiondef('bootsy_authority.entity_research_scope(public.agent_jobs)'::regprocedure) into d;
 if position(needle in d)=0 then raise exception 'M41_PRODUCT_SCOPE_DRIFT';end if;
 execute replace(d,needle,'from public.products where id=i::bigint and is_active');
end $fix$;

