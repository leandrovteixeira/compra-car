-- Complete input immutability starts at claim. Authorized queued construction remains compatible.
create or replace function public.qa_runtime_job_scope(j public.agent_jobs)
returns jsonb language sql immutable set search_path='' as $scope$
 select jsonb_build_array(j.job_type,j.market,j.brand,j.created_by,j.claimed_at,
  (j.input-array['runtimeSpecRunId','commercialRunId','runtimeFailure','sourceMonitorReceipt','sourceReceipt','sourceReceipts',
   'executionDiagnostic','priceRecoveryBundle','agentRecoveryBundle','priceExecutionReceipt','priceDirectProbeResult',
   'semanticBundle','brandHandoffBundle','mmvHandoffBundle','mmvHandoffRunId','canonicalProposal','classifiedSources',
   'automaticCanonicalReceipt','mmvCanonicalReceipt','mmvFlight','s28Planner']),
  (j.input->'s28Planner')-array['replanCheckpoint','replanCheckedAt','replanInputRevision','replanHistory',
   'reviewReplanError','replanRetryAt','preflightRecovery','recoveryHistory'])
$scope$;
create or replace function public.qa_runtime_guard_job_scope()
returns trigger language plpgsql security definer set search_path='' as $guard$ begin
 if old.status='RUNNING' and new.status=old.status
  and public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old)
 then raise exception 'RUNTIME_SCOPE_IMMUTABLE';end if;
 return new;
end $guard$;
do $guard$ declare d text;begin
 select pg_get_functiondef('public.qa_s28_guard_agent_job()'::regprocedure) into d;
 if strpos(d,'if public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old)')=0 then
  raise exception 'RUNTIME_SCOPE_GUARD_DRIFT';end if;
 execute replace(d,'if public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old)',
  'if old.status=''RUNNING'' and public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old)');
end $guard$;
