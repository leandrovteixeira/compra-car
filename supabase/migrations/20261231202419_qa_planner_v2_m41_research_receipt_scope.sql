-- Research receipt is execution metadata only for this zero-provider contract.
do $fix$ declare d text;begin
 select pg_get_functiondef('public.qa_runtime_job_scope(public.agent_jobs)'::regprocedure) into d;
 if md5(d)<>'913e893315d664cf59e8e31066657c5c' then raise exception 'M41_RECEIPT_SCOPE_DRIFT';end if;
 execute replace(d,'(j.input-array[','((case when j.input->>''provider''=''entity-source-research'' then j.input-''entityResearchReceipt'' else j.input end)-array[');
end $fix$;
