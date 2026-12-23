do $patch$
declare src text:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$or j.input#>>'{s28Planner,columnRecovery}'=c.fingerprint))$old$)=0 then raise exception 'DRIFT qa_s28g_reconcile(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$or j.input#>>'{s28Planner,columnRecovery}'=c.fingerprint))$old$,$new$or j.input#>>'{s28Planner,columnRecovery}'=c.fingerprint)
    and (j.input#>>'{s28Planner,columnRecovery}' is distinct from c.fingerprint
      or j.status<>'COMPLETED' or j.completed_at>now()-interval '5 minutes'
      or exists(select from public.agent_jobs again where again.brand=t.brand
        and again.job_type='SOURCE_MONITOR' and again.input#>>'{s28Planner,columnConfirmation}'=c.fingerprint)))$new$);
 if strpos(src,$old$and not (v ? 'rows')$old$)=0 then raise exception 'DRIFT qa_s28g_reconcile(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$and not (v ? 'rows')$old$,$new$and (not (v ? 'rows') or (jsonb_array_length(v->'rows')>0
       and exists(select from public.agent_source_change_events ev where ev.current_snapshot_id=s.id and ev.confirmation_status='PENDING'
          and ev.detected_at<=now()-interval '5 minutes')
       and exists(select from public.agent_jobs initial where initial.brand=t.brand and initial.job_type='SOURCE_MONITOR'
         and initial.status='COMPLETED' and initial.input#>>'{s28Planner,columnRecovery}'=c.fingerprint
         and s.observed_at between initial.claimed_at and initial.completed_at)))$new$);
 if strpos(src,$old$'columnRecovery',connector.fingerprint))$old$)=0 then raise exception 'DRIFT qa_s28g_reconcile(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$'columnRecovery',connector.fingerprint))$old$,$new$'columnRecovery',connector.fingerprint,
     'columnConfirmation',case when exists(select from public.agent_jobs first_read
       where first_read.brand=connector.brand and first_read.job_type='SOURCE_MONITOR'
       and first_read.input#>>'{s28Planner,columnRecovery}'=connector.fingerprint)
      then connector.fingerprint end))$new$);
 execute src;
end $patch$;
