-- Redeploy previous Web and Scheduler first. Historical proposals, evidence and receipts are retained.
do $guard$ begin
 if md5(pg_get_functiondef('public.qa_register_incremental_identity(jsonb,uuid,uuid)'::regprocedure))<>'de3f5618b7ec775c14f0648e7438bc8f'
 or md5(pg_get_functiondef('public.qa_watcher_chain_health()'::regprocedure))<>'c6b8b8cafecf684a207f40f2dc27ee9e'
 or md5(pg_get_functiondef('public.qa_watcher_schedule_tick()'::regprocedure))<>'c92bc9e72da7f55b06946f38d0f87fbb'
 or md5(pg_get_functiondef('public.qa_watcher_recover_candidates()'::regprocedure))<>'55b80b5e3bf2d08fb1bf2d56a04a14f2'
 then raise exception 'PARALLEL_WATCHER_CONTRACT_CHANGE';end if;
end $guard$;
drop function public.qa_register_incremental_identity(jsonb,uuid,uuid);
drop function public.qa_watcher_schedule_tick();
drop function public.qa_watcher_recover_candidates();
drop function public.qa_watcher_chain_health();
