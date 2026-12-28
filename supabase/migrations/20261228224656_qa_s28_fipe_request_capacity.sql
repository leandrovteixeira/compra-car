-- Queue admission does not consume capacity. Claim retains its global lock/single-slot checks.
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.qa_operator_fipe_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 anchor:=$old$and not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')$old$;
 if strpos(src,anchor)=0 then raise exception 'FIPE_CAPACITY_GUARD_DRIFT';end if;
 execute replace(src,anchor,$new$and (j.status='QUEUED' or (not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')))$new$);
end $$;

