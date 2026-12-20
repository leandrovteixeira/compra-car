-- The invoker FIPE preflight plans the shared SQL CASE, including read-only MMV guards.
-- READ ONLY + SET LOCAL ROLE service_role reproduced 42501 before any FIPE transport.
-- Grant only pure invoker readers to the existing trusted backend role; no public grant,
-- no SECURITY DEFINER conversion, no paid authorization or budget change.
do $$ declare f record;n int:=0;begin
 for f in select oid,proname,provolatile,prosecdef from pg_proc where pronamespace='public'::regnamespace
  and proname in ('qa_s28_flight_match','qa_s28_conflict','qa_s28_finance_reason','qa_s28_window_usage') loop
  if f.provolatile not in ('s','i') or f.prosecdef then raise exception 'READ_HELPER_NOT_PURE';end if;
  execute format('grant execute on function %s to service_role',f.oid::regprocedure);
  n:=n+1;
 end loop;
 if n<>4 then raise exception 'READ_HELPER_CONTRACT_CHANGED';end if;
end $$;

-- Resume only the bounded attempt that could not pass the missing-permission preflight.
-- A new semantic MMV receipt must prove the exact canonical target. Retain prior failure
-- and attempt count: provider execution did not begin. Nothing is manually enqueued.
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
 modified:=replace(original,' -- Resume interrupted deterministic work with the same input/job ID after policy allows it.',
 $fix$
 if not exists(select from public.agent_jobs where status='RUNNING') then
  for existing in select j.* from public.agent_jobs j where j.job_type='FIPE_DISCOVERY' and j.status='FAILED'
   and j.market='BR' and j.error->>'code'='AGENT_JOB_EXECUTION_FAILED' and j.run_id is null
   and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.input#>>'{s28Planner,attempts}'='1'
   and not (j.input->'s28Planner' ? 'preflightRecovery')
   and not exists(select from public.agent_spend_reservations where job_id=j.id)
   and exists(select from public.agent_runs r join public.agent_jobs parent on parent.run_id=r.id
    where r.agent_type='MMV_DISCOVERY' and r.provider='semantic-evidence' and r.schema_version='28G.1'
     and r.status='COMPLETED' and parent.status='COMPLETED' and parent.market=j.market and parent.brand=j.brand
     and r.summary->'matchedMmvs' ? (j.input->>'mmvId') and parent.completed_at<=j.created_at
     and parent.completed_at>now()-interval '1 hour')
   and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id::text=j.input->>'mmvId' and c.created_at>=j.claimed_at)
   and not exists(select from public.agent_runs r where r.id=j.id or r.input->>'jobId'=j.id::text)
   order by j.created_at limit 2 loop
   if public.qa_s28_job_start_allowed(p,existing) and public.qa_s28e_open(p,existing)
    and existing.input#>>'{s28Planner,evidenceVersion}'=public.qa_s28b_fipe_proposal((existing.input->>'mmvId')::uuid)->>'evidenceVersion' then
    update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
     input=jsonb_set(input,'{s28Planner}',(input->'s28Planner')||jsonb_build_object('preflightRecovery',
      jsonb_build_object('at',now(),'code','READ_ONLY_GUARD_PERMISSION_42501','previousError',existing.error,
       'previousClaimedAt',existing.claimed_at,'previousCompletedAt',existing.completed_at,'providerStarted',false)))
     where id=existing.id;
   end if;
  end loop;
 end if;
 -- Resume interrupted deterministic work with the same input/job ID after policy allows it.
 $fix$);
 if modified=original then raise exception 'RECONCILER_DEFINITION_CHANGED';end if;execute modified;
end $$;
notify pgrst,'reload schema';
