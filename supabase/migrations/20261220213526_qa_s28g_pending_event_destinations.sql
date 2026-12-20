-- Pending transport changes are waiting for stability, not silently orphaned.
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_s28g_event_audit()'::regprocedure);
 modified:=replace(original,'begin', $state$begin
 if new.confirmation_status='PENDING' and new.handoff_job_id is null and new.consumed_by_job_id is null then
  new.handoff_status:='WAITING_CONFIRMATION';new.handoff_reason:='STABILITY_CONFIRMATION_REQUIRED';
 elsif tg_op='UPDATE' and old.confirmation_status='PENDING' and new.confirmation_status='CONFIRMED'
  and new.handoff_status='WAITING_CONFIRMATION' then
  new.handoff_status:='WAITING';new.handoff_reason:='SEMANTIC_CLASSIFICATION_READY';
 end if;
 $state$);
 if modified=original then raise exception 'AUDIT_DEFINITION_CHANGED';end if;execute modified;
end $$;
update public.agent_source_change_events set handoff_status='WAITING_CONFIRMATION',handoff_reason='STABILITY_CONFIRMATION_REQUIRED'
 where confirmation_status='PENDING' and handoff_job_id is null and consumed_by_job_id is null and handoff_status='WAITING';
