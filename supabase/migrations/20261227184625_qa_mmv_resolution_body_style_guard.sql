-- QA only. Treat a known body-style divergence as an incompatible configuration.
do $patch$
declare src text;old text;
begin
 src:=pg_get_functiondef('public.qa_mmv_resolution_search(uuid,text,uuid,jsonb,text)'::regprocedure);
 old:=$old$public.qa_legacy_mmv_label(p_identity->>'powertrain')<>public.qa_legacy_mmv_label(c.powertrain_label))) technical_conflict$old$;
 if strpos(src,old)=0 then raise exception 'MMV_BODY_STYLE_GUARD_DRIFT';end if;
 src:=replace(src,old,$new$public.qa_legacy_mmv_label(p_identity->>'powertrain')<>public.qa_legacy_mmv_label(c.powertrain_label))
    or (nullif(p_identity->>'bodyStyle','') is not null and c.body_style is not null
     and public.qa_legacy_mmv_label(p_identity->>'bodyStyle')<>public.qa_legacy_mmv_label(c.body_style))) technical_conflict$new$);
 old:=$old$'differences',jsonb_strip_nulls(jsonb_build_object('version',$old$;
 if strpos(src,old)=0 then raise exception 'MMV_BODY_STYLE_DIFFERENCE_DRIFT';end if;
 src:=replace(src,old,$new$'differences',jsonb_strip_nulls(jsonb_build_object('bodyStyle',
     case when nullif(p_identity->>'bodyStyle','') is not null and public.qa_legacy_mmv_label(p_identity->>'bodyStyle') is distinct from public.qa_legacy_mmv_label(c.body_style) then c.body_style end,'version',$new$);
 execute src;
end $patch$;
notify pgrst,'reload schema';
