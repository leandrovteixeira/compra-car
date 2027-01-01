-- An IF expression preserves the original block's initial FOUND/ROW_COUNT.
-- Do not let a guard's PERFORM affect legacy control flow.
do $fix$ declare r record;d text;needle text:='perform bootsy_authority.assert_current(); -- PLANNER_AUTHORITY_V1 entry fence';begin
 for r in select * from bootsy_authority.root_fences where disposition='ENTRY_FENCED' loop
  select pg_get_functiondef(r.signature::regprocedure) into d;
  if md5(d)<>r.current_hash or position(needle in d)=0 then raise exception 'M41_GUARD_CONTEXT_DRIFT: %',r.signature;end if;
  execute replace(d,needle,'if bootsy_authority.assert_current() is null then raise exception ''PLANNER_AUTHORITY_UNAVAILABLE'';end if; -- PLANNER_AUTHORITY_V1 entry fence');
  update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(r.signature::regprocedure)) where signature=r.signature;
 end loop;
end $fix$;
