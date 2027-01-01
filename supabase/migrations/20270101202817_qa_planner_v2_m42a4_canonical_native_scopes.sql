-- Match the canonical obligation owner to the already-existing native request builders.
-- No executor, financial contract, permit or application validation is broadened.
set local lock_timeout='2s';set local statement_timeout='8s';
do $patch$ declare d text;needle text;begin
 d:=pg_get_functiondef('bootsy_planner_v2.native_research_capability(bootsy_planner_v2.obligations)'::regprocedure);
 needle:='if n=1 then return ''EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1'';end if;';
 if position(needle in d)=0 then raise exception 'M44_CANONICAL_NATIVE_SCOPE_DRIFT';end if;
 d:=replace(d,needle,'if n=1 then return case o.goal when ''PRICE_RESEARCH'' then ''existing-price@V1'' else ''existing-spec@V1'' end;end if;');
 execute d;
 d:=pg_get_functiondef('bootsy_planner_v2.inspect_one_execution_evidence()'::regprocedure);
 needle:='a.decision->>''capability''=''ENTITY_SOURCE_RESEARCH@V1'' and a.goal';
 if position(needle in d)=0 then raise exception 'M44_CANONICAL_NATIVE_INSPECTOR_DRIFT';end if;
 d:=replace(d,needle,'a.decision->>''capability'' in(''ENTITY_SOURCE_RESEARCH@V1'',''EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1'') and a.goal');
 needle:='if o.decision->>''capability''=''ENTITY_SOURCE_RESEARCH@V1'' then';
 if position(needle in d)=0 then raise exception 'M44_CANONICAL_NATIVE_BUILDER_DRIFT';end if;
 d:=replace(d,needle,'if o.decision->>''capability'' in(''ENTITY_SOURCE_RESEARCH@V1'',''EXISTING_CANONICAL_PRODUCT_BRIDGE@M2_READ_V1'') then');
 execute d;
end $patch$;
