-- Reuse the existing dispatcher and policy guards; no direct/manual enqueue.
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_dispatch_fipe_my(text,uuid,boolean)'::regprocedure);
 modified:=replace(original,'select catalog.id,catalog.brand,e.eligibility',
  'select catalog.id,catalog.brand,coalesce(public.qa_s28b_fipe_proposal(catalog.id)->>''eligibility'',e.eligibility) as eligibility');
 if modified=original then raise exception 'FIPE_DISPATCH_DEFINITION_CHANGED';end if;execute modified;
end $$;
notify pgrst,'reload schema';
