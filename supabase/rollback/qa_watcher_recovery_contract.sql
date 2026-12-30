-- Redeploy previous Web and Scheduler first. Historical proposals, evidence and receipts are retained.
do $guard$ begin
 if md5(pg_get_functiondef('public.qa_register_incremental_identity(jsonb,uuid,uuid)'::regprocedure))<>'de3f5618b7ec775c14f0648e7438bc8f'
 or md5(pg_get_functiondef('public.qa_watcher_chain_health()'::regprocedure))<>'4710bfc2ae5a9a60de89eb55eec6c082'
 or md5(pg_get_functiondef('public.qa_watcher_analysis_handoff()'::regprocedure))<>'32ba542b989f07748df7a19cbac23413'
 or md5(pg_get_functiondef('public.qa_watcher_schedule_tick()'::regprocedure))<>'c92bc9e72da7f55b06946f38d0f87fbb'
 or md5(pg_get_functiondef('public.qa_watcher_recover_candidates()'::regprocedure))<>'55b80b5e3bf2d08fb1bf2d56a04a14f2'
 then raise exception 'PARALLEL_WATCHER_CONTRACT_CHANGE';end if;
end $guard$;
drop trigger qa_watcher_completed_analysis_handoff on public.watcher_ai_revision_jobs;
drop function public.qa_watcher_analysis_handoff();
drop function public.qa_register_incremental_identity(jsonb,uuid,uuid);
drop function public.qa_watcher_schedule_tick();
drop function public.qa_watcher_recover_candidates();
drop function public.qa_watcher_chain_health();
