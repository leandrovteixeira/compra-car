-- SQL alias must not shadow the later PL/pgSQL record variable parent.
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
 modified:=replace(original,'public.agent_jobs parent on parent.run_id=r.id','public.agent_jobs upstream on upstream.run_id=r.id');
 modified:=replace(modified,'and parent.status=''COMPLETED'' and parent.market=j.market and parent.brand=j.brand',
  'and upstream.status=''COMPLETED'' and upstream.market=j.market and upstream.brand=j.brand');
 modified:=replace(modified,'and parent.completed_at<=j.created_at','and upstream.completed_at<=j.created_at');
 modified:=replace(modified,'and parent.completed_at>now()-interval ''1 hour''','and upstream.completed_at>now()-interval ''1 hour''');
 if modified=original then raise exception 'RECOVERY_ALIAS_DEFINITION_CHANGED';end if;execute modified;
end $$;
