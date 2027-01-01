-- M4.2A readiness rollback only. Retains the corrected invoker bridge and all audit tables.
-- Refuses use after authority change or any V2 admission. No epoch decrease, deletes or resets.
do $guard$ begin
 if not exists(select from bootsy_authority.control where authority='V1' and epoch=1 and revision=1)
 or exists(select from bootsy_planner_v2.job_bindings) or exists(select from bootsy_planner_v2.job_leases)
 then raise exception 'M42A_ROLLBACK_REQUIRES_EMPTY_V2_AND_ORIGINAL_AUTHORITY';end if;
end $guard$;
do $guard$ begin if md5(pg_get_functiondef('bootsy_authority.assert_execution(text,uuid)'::regprocedure))<>'fed34197a582101bcba948e8a0797606' then raise exception 'M42A_ROLLBACK_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION bootsy_authority.assert_execution(p_table text, p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint; f bootsy_authority.execution_fences;
begin
  e:=bootsy_authority.assert_current();
  if p_id is null then raise exception 'PLANNER_AUTHORITY_EXECUTION_REQUIRED';end if;
  select * into f from bootsy_authority.execution_fences
    where execution_table=p_table and execution_id=p_id;
  if not found then
    -- Existing execution can be adopted only in its original V1/1 environment.
    -- After any epoch change adoption requires a separately certified operation.
    if e<>1 then raise exception 'PLANNER_AUTHORITY_ADOPTION_REQUIRED';end if;
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(p_table,p_id,'V1',e) on conflict do nothing;
    select * into strict f from bootsy_authority.execution_fences
      where execution_table=p_table and execution_id=p_id;
  end if;
  if f.epoch<>e then raise exception 'PLANNER_AUTHORITY_EXECUTION_STALE' using errcode='55000';end if;
end $function$
;
do $guard$ begin if md5(pg_get_functiondef('bootsy_authority.guard_execution()'::regprocedure))<>'ce192ecfef8ac362deccbb2b326c0435' then raise exception 'M42A_ROLLBACK_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION bootsy_authority.guard_execution()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare e bigint; active boolean;
begin
  if tg_op='INSERT' then
    e:=bootsy_authority.assert_current();
    insert into bootsy_authority.execution_fences(execution_table,execution_id,authority,epoch)
      values(tg_table_name,new.id,'V1',e) on conflict do nothing;
    perform bootsy_authority.assert_execution(tg_table_name,new.id);
  else
    if tg_table_name='agent_jobs' then
   if old.status='RUNNING' and new.status=old.status and old.input->>'provider'='flight-paid'
    and (to_jsonb(new)-array['input','updated_at'])=(to_jsonb(old)-array['input','updated_at'])
    and (new.input-'mmvFlight')=(old.input-'mmvFlight')
    and (not old.input ? 'mmvFlight' or old.input->'mmvFlight'=new.input->'mmvFlight')
    and jsonb_typeof(new.input->'mmvFlight')='object'
    and jsonb_typeof(new.input#>'{mmvFlight,diagnostic}')='object'
    and new.input#>>'{mmvFlight,diagnostic,clientRequestId}'=old.id::text
    and (new.input->'mmvFlight') ? 'receipt'
    and octet_length((new.input->'mmvFlight')::text)<=32768
    and exists(select from bootsy_authority.execution_fences f where f.execution_table='agent_jobs' and f.execution_id=old.id)
   then return new;end if;
  end if;
  active:= new.status in ('QUEUED','RUNNING','CLAIMED');
    if tg_table_name='agent_handoff_tasks' then
      active:=active or new.dispatch_enabled or new.claim_owner is distinct from old.claim_owner
        or new.lease_until is distinct from old.lease_until;
    elsif tg_table_name='agent_jobs' then
      active:=active or new.input is distinct from old.input;
    end if;
    -- Terminal settlement may finish an old execution; it grants no new work.
    if active then perform bootsy_authority.assert_execution(tg_table_name,new.id);end if;
  end if;
  return new;
end $function$
;
do $guard$ begin if md5(pg_get_functiondef('public.qa_s28_guard_agent_job()'::regprocedure))<>'8dc59b4cbabd745715d04b8d9a9da0b9' then raise exception 'M42A_ROLLBACK_DRIFT';end if;end $guard$;
CREATE OR REPLACE FUNCTION public.qa_s28_guard_agent_job()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions;
begin
  if new.status not in ('QUEUED','RUNNING') then return new; end if;
  if tg_op='UPDATE' then
    if new.status=old.status and new.job_type=old.job_type then
    if old.status='RUNNING' and public.qa_runtime_job_scope(new) is distinct from public.qa_runtime_job_scope(old) then raise exception 'RUNTIME_SCOPE_IMMUTABLE';end if;
    return new; end if;
  end if;
  perform 1 from public.qa_budget_policy where singleton for update nowait;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  -- The permit FK is populated immediately after this first insertion by the claim loop.
  if tg_op='INSERT' and new.status='QUEUED'
    and public.qa_s28_price_batch_job_allowed(p,new,false)
    and not exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')
      or input->>'expectedRequestHash'=new.input->>'expectedRequestHash')
  then return new; end if;
  if new.status='RUNNING' and not (public.qa_s28e_open(p,new) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)) then raise exception 'SCHEDULE_WAIT';end if;
  if not public.qa_s28_job_start_allowed(p,new) then raise exception 'AGENT_ADMISSION_DISABLED'; end if;
  return new;
end $function$
;
drop trigger qa_m42a_bound_job on public.agent_jobs;
revoke all on function public.qa_planner_v2_prepare_job(uuid,bigint),public.qa_planner_v2_materialize(uuid,bigint),public.qa_planner_v2_claim(timestamptz,text),public.qa_planner_v2_lease(uuid,uuid,timestamptz,text),public.qa_planner_v2_finish(uuid,uuid,timestamptz,text),public.qa_planner_v2_recover(uuid) from public,anon,authenticated,service_role;

