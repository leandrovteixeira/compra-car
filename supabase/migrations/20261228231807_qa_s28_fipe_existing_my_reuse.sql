-- Reconcile canonical MY from accepted FIPE evidence while reusing one existing product.
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.qa_s28k_dependencies(public.qa_execution_policy_revisions)'::regprocedure);
 anchor:='node text;';
 if strpos(src,anchor)=0 then raise exception 'FIPE_MY_DECLARE_DRIFT';end if;
 src:=replace(src,anchor,'node text; reuse_product boolean;');
 anchor:=$old$if exists(select from public.products pr where pr.model_year=x.yr and (pr.mmv_id=m.id or
     (public.qa_s28f_key(pr.brand)=public.qa_s28f_key(m.brand) and upper(pr.model)=upper(m.model)
      and upper(pr.version)=upper(m.official_version_label)))) then continue;end if;$old$;
 if strpos(src,anchor)=0 then raise exception 'FIPE_MY_PRODUCT_GUARD_DRIFT';end if;
 src:=replace(src,anchor,$new$pid:=null;
   select min(pr.id) into pid from public.products pr where pr.mmv_id=m.id and pr.model_year=x.yr and pr.is_active
    having count(*)=1;
   reuse_product:=pid is not null;
   if not reuse_product and exists(select from public.products pr where pr.model_year=x.yr and (pr.mmv_id=m.id or
     (public.qa_s28f_key(pr.brand)=public.qa_s28f_key(m.brand) and upper(pr.model)=upper(m.model)
      and upper(pr.version)=upper(m.official_version_label)))) then continue;end if;$new$);
 anchor:=$old$insert into public.products(brand,model,version,model_year,is_active,is_public,mmv_id)
    values(m.brand,m.model,m.official_version_label,x.yr,true,false,m.id) returning id into pid;$old$;
 if strpos(src,anchor)=0 then raise exception 'FIPE_MY_PRODUCT_INSERT_DRIFT';end if;
 src:=replace(src,anchor,'if not reuse_product then '||anchor||' end if;');
 anchor:=$old$'method','FIPE_EXACT_MY'$old$;
 if strpos(src,anchor)=0 then raise exception 'FIPE_MY_RECEIPT_DRIFT';end if;
 execute replace(src,anchor,$new$'reusedExistingProduct',reuse_product,'method',case when reuse_product then 'FIPE_EXISTING_PRODUCT_MY_RECONCILIATION' else 'FIPE_EXACT_MY' end$new$);
end $$;

-- Equal MY is allowed only to reconcile one already-linked active product.
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.qa_s28k_dependencies(public.qa_execution_policy_revisions)'::regprocedure);
 anchor:='if x.yr<=public.qa_s28l_catalog_max(m.id) then continue;end if;';
 if strpos(src,anchor)=0 then raise exception 'FIPE_MY_FORWARD_GUARD_DRIFT';end if;
 src:=replace(src,anchor,'if x.yr<public.qa_s28l_catalog_max(m.id) then continue;end if;');
 anchor:='reuse_product:=pid is not null;';
 if strpos(src,anchor)=0 then raise exception 'FIPE_MY_REUSE_GUARD_DRIFT';end if;
 execute replace(src,anchor,anchor||E'\n   if x.yr=public.qa_s28l_catalog_max(m.id) and not reuse_product then continue;end if;');
end $$;
