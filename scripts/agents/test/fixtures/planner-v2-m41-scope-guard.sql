CREATE OR REPLACE FUNCTION public.qa_runtime_guard_job_scope()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ begin
 if old.status='RUNNING' and new.status=old.status
  and public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old)
 then raise exception 'RUNTIME_SCOPE_IMMUTABLE';end if;
 return new;
end $function$;
CREATE OR REPLACE FUNCTION public.qa_runtime_job_scope(j agent_jobs)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_array(j.job_type,j.market,j.brand,j.created_by,j.claimed_at,
  (j.input-array['runtimeSpecRunId','commercialRunId','runtimeFailure','sourceMonitorReceipt','sourceReceipt','sourceReceipts',
   'executionDiagnostic','priceRecoveryBundle','agentRecoveryBundle','priceExecutionReceipt','priceDirectProbeResult',
   'semanticBundle','brandHandoffBundle','mmvHandoffBundle','mmvHandoffRunId','canonicalProposal','classifiedSources',
   'automaticCanonicalReceipt','mmvCanonicalReceipt','mmvFlight','s28Planner']),
  (j.input->'s28Planner')-array['replanCheckpoint','replanCheckedAt','replanInputRevision','replanHistory',
   'reviewReplanError','replanRetryAt','preflightRecovery','recoveryHistory'])
$function$;
