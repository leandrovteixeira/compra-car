-- Identify expensive preflight separately from claim/replan without raw SQL in RPC details.
do $patch$
declare src text;
begin
 src:=pg_get_functiondef('public.qa_s28_flight_poll()'::regprocedure);
 if strpos(src,'when failure_context like ''%claim_next_agent_job%''')=0 then raise exception 'POLL_DIAGNOSTIC_DRIFT';end if;
 src:=replace(src,'  when failure_context like ''%claim_next_agent_job%''',
  '  when failure_context like ''%qa_s28_paid_plan%'' then ''PAID_PREFLIGHT'''||chr(10)||
  '  when failure_context like ''%qa_s28g_reconcile%'' then ''SOURCE_HANDOFF'''||chr(10)||
  '  when failure_context like ''%claim_next_agent_job%''');
 execute src;
end $patch$;
notify pgrst,'reload schema';
