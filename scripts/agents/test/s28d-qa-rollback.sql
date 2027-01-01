-- QA real functions, Worker role, rollback-only. Not an operational run.
begin;
set local role service_role;
do $$
declare p public.qa_execution_policy_revisions; actor uuid; v bigint; j public.agent_jobs; first_version bigint; blocks jsonb;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled) then raise exception 'QA_IDLE_REQUIRED'; end if;
  actor:=p.actor_id;first_version:=p.version;
  v:=public.qa_s28_toggle_flight_control(p.version,actor,'brand','Ford',true);
  select * into p from public.qa_execution_policy_revisions where version=v;
  if p.profiles#>>'{brandControls,FORD,enabled}'<>'true' then raise exception 'brand not enabled'; end if;
  if p.profiles#>'{brandControls,JEEP}' is not null then raise exception 'other brand affected'; end if;
  v:=public.qa_s28_edit_flight_policy(v,actor,'S28D rollback-only proof','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
  j:=public.enqueue_source_monitor_job('Ford',actor);
  v:=public.qa_s28_toggle_flight_control(v,actor,'agent','BRAND_CONNECTOR',false);
  select * into p from public.qa_execution_policy_revisions where version=v;
  if public.qa_s28_job_start_allowed(p,j) then raise exception 'disabled agent admitted'; end if;
  blocks:=public.qa_s28_flight_job_blocks(array[j.id]);
  if blocks->>j.id::text<>'AGENT_DISABLED' then raise exception 'real queued block projection'; end if;
  v:=public.qa_s28_toggle_flight_control(v,actor,'agent','BRAND_CONNECTOR',true);
  select * into p from public.qa_execution_policy_revisions where version=v;
  if not public.qa_s28_job_start_allowed(p,j) then raise exception 'deterministic transport denied'; end if;
  j.job_type:='BRAND_CONNECTOR';j.input:='{"provider":"openai"}';
  if public.qa_s28_job_start_allowed(p,j) then raise exception 'unadmitted paid job allowed'; end if;
  begin
    perform public.qa_s28_toggle_flight_control(first_version,actor,'brand','Ford',false);raise exception 'stale accepted';
  exception when others then if SQLERRM<>'COST_POLICY_STALE' then raise; end if; end;
  if exists(select from public.qa_budget_policy where enabled) then raise exception 'AI Gate opened'; end if;
end $$;
rollback;
