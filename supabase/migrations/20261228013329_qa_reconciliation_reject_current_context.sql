-- REJECT never needs corrected fields and never edits the product.
do $patch$
declare src text;
begin
 src:=replace(pg_get_functiondef('public.qa_mmv_resolution_commit(uuid,text,uuid,jsonb)'::regprocedure),chr(13),'');
 if strpos(src,' idn:=p_command->''identity'';')=0 then raise exception 'REJECT_CONTEXT_DRIFT';end if;
 src:=replace(src,' idn:=p_command->''identity'';',' idn:=case when act=''REJECT'' then ctx->''currentIdentity'' else p_command->''identity'' end;');
 src:=replace(src,'if pr.id is not null and lvl=''MM'' then','if pr.id is not null and lvl=''MM'' and act<>''REJECT'' then');
 execute src;
end $patch$;
notify pgrst,'reload schema';
