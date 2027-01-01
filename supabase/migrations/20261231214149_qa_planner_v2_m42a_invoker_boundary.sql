-- V1 producer boundary. Keep invoker privileges on all original RPCs.
create function public.qa_planner_assert_v1() returns bigint
language sql security definer set search_path='' as $fn$
 select bootsy_authority.assert_current()
$fn$;
revoke all on function public.qa_planner_assert_v1() from public,anon,authenticated;
grant execute on function public.qa_planner_assert_v1() to service_role;
do $patch$ declare r record;d text;needle text:='if bootsy_authority.assert_current() is null';begin
 for r in select * from bootsy_authority.root_fences where disposition='ENTRY_FENCED' loop
  select pg_get_functiondef(r.signature::regprocedure) into d;
  if md5(d)<>r.current_hash or position(needle in d)=0 then raise exception 'M42A_BOUNDARY_DRIFT: %',r.signature;end if;
  execute replace(d,needle,'if public.qa_planner_assert_v1() is null');
  update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(r.signature::regprocedure)) where signature=r.signature;
 end loop;
end $patch$;

