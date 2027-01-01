-- A stale READY projection must not starve unrelated targets. No guard is relaxed.
set local lock_timeout='2s';set local statement_timeout='8s';
do $patch$ declare d text;needle text:=' j:=bootsy_planner_v2.prepare_job(p_id,p_revision);';begin
 d:=pg_get_functiondef('public.qa_planner_v2_materialize(uuid,bigint)'::regprocedure);
 if position(needle in d)=0 or position('record_admission_denial' in d)=0
  or position('financialPreflightExecuted' in d)>0
 then raise exception 'M44_PREPARATION_DENIAL_CONTRACT_DRIFT';end if;
 d:=replace(d,needle,$replacement$
 begin
  j:=bootsy_planner_v2.prepare_job(p_id,p_revision);
 exception when sqlstate 'P0001' then
  -- This handler encloses preparation only, before financial preflight or any INSERT.
  -- Auth, epoch, revision, request-integrity, infrastructure and financial errors propagate.
  if sqlerrm not in('V2_FIPE_CANONICAL_READINESS_REQUIRED','V2_CANONICAL_SCOPE_INVALID',
   'V2_EXACT_PRODUCT_BINDING_REQUIRED','V2_VERIFIED_EXECUTION_EVIDENCE_REQUIRED',
   'V2_SOURCE_EVIDENCE_BINDING_REQUIRED') then raise;end if;
  select a.receipt||jsonb_build_object('admissionOutcomeId',a.id,'state',a.state,
    'retryAt',a.retry_at,'recovery',a.recovery,'replayed',true) into c
   from bootsy_planner_v2.admission_outcomes a where a.obligation_id=o.id and a.epoch=e
    and a.work_key=o.decision->>'workKey' and a.facts_revision=o.decision->>'factsRevision'
    and a.evidence_revision=o.decision->>'evidenceRevision'
    and a.policy_version=(o.decision->>'policyVersion')::bigint and a.reason=sqlerrm
    and a.resolved_at is null and a.retry_at>clock_timestamp() order by a.observed_at desc,a.id limit 1;
  if found then return c;end if;
  return bootsy_planner_v2.record_admission_denial(o.id,jsonb_build_object(
   'admitted',false,'admission',jsonb_build_object('allowed',false,'workerClaimable',false,
    'reason',sqlerrm,'phase','PREPARATION','financialPreflightExecuted',false),
   'recovery','CURRENT_FACTS_OR_EVIDENCE_THEN_EXISTING_PREFLIGHT'));
 end;
$replacement$);
 execute d;
end $patch$;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
where signature='qa_planner_v2_materialize(uuid,bigint)';
notify pgrst,'reload schema';
