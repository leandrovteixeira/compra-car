-- Evaluate the existing global checkpoint before expensive unchanged MY scans.
do $patch$
declare src text; old text; replacement text;
begin
 src:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 old:=$old$    perform public.qa_s28k_dependencies(p);
    perform public.qa_s28h_hour(p);
    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j)) then return; end if;$old$;
 replacement:=$new$    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j)) then return; end if;
    perform public.qa_s28k_dependencies(p);
    perform public.qa_s28h_hour(p);$new$;
 if strpos(src,old)=0 then raise exception 'CLAIM_CHECKPOINT_ORDER_DRIFT';end if;
 src:=replace(src,old,replacement);
 src:=replace(src,'      replan_stage:=''REPLAN_FINGERPRINT'';','      checkpoint:=null;'||chr(10)||'      replan_stage:=''REPLAN_FINGERPRINT'';');
 execute src;
end $patch$;
notify pgrst,'reload schema';
