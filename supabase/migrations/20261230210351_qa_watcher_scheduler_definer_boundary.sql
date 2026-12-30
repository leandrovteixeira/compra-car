do $$
begin
 if md5(pg_get_functiondef('public.qa_watcher_schedule_tick()'::regprocedure)) <> '4c2b4145f663eb5602d36ea91e8932fe' then
  raise exception 'WATCHER_SCHEDULER_PARALLEL_CHANGE';
 end if;
end $$;
-- Service-only scheduler owns the internal clock call; never grant its private helper.
alter function public.qa_watcher_schedule_tick() security definer;
revoke all on function public.qa_watcher_schedule_tick() from public, anon, authenticated;
grant execute on function public.qa_watcher_schedule_tick() to service_role;
