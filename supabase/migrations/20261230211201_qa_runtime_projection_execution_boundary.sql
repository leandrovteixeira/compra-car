do $$
begin
 if md5(pg_get_functiondef('public.qa_runtime_planning_policy(public.qa_execution_policy_revisions)'::regprocedure)) <> '73a281078b0bfef083f0a5f6bf1dff59' then
  raise exception 'RUNTIME_POLICY_PARALLEL_CHANGE';
 end if;
end $$;
-- The service-only pure projection owns its private helper call. It does not admit or execute work.
alter function public.qa_runtime_planning_policy(public.qa_execution_policy_revisions) security definer;
revoke all on function public.qa_runtime_planning_policy(public.qa_execution_policy_revisions) from public,anon,authenticated;
grant execute on function public.qa_runtime_planning_policy(public.qa_execution_policy_revisions) to service_role;
