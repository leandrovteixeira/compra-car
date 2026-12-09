-- QA only. Dispatch/financial policy remains owned by the 28A revisions.
create table public.qa_openai_send_decisions (
  id bigint generated always as identity primary key,
  agent text not null,
  job_id uuid,
  policy_version bigint references public.qa_execution_policy_revisions(version),
  scope text not null,
  result text not null,
  created_at timestamptz not null default now()
);
alter table public.qa_openai_send_decisions enable row level security;
revoke all on public.qa_openai_send_decisions from public,anon,authenticated,service_role;
grant select on public.qa_openai_send_decisions to service_role;
create unique index qa_openai_send_once_per_job
  on public.qa_openai_send_decisions(job_id) where result='ALLOWED';

create function public.qa_s28_gate_openai_send(p_agent text,p_job uuid,p_scope text,p_hash text,p_count boolean default false)
returns text language plpgsql security definer set search_path='' as $$
declare p public.qa_execution_policy_revisions; decision text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
  decision:=case
    when p.version is null then 'POLICY_UNAVAILABLE'
    when p.paused or p.mode='DISABLED' then 'OFF'
    when p.mode='SHADOW' then 'SHADOW'
    when p.mode<>'SUPERVISED' then 'DISPATCHER_UNAVAILABLE'
    when p_count then case when exists (
      select 1 from public.qa_supervised_price_permits permit
      join public.agent_jobs j on j.id=permit.job_id and j.status='RUNNING'
      where permit.job_id=p_job and permit.policy_version=p.version
        and j.job_type='PRICE_INTELLIGENCE' and p_agent=j.job_type
    ) then 'COUNT_ALLOWED' else 'AUTHORIZATION_REQUIRED' end
    when not exists (
      select 1 from public.qa_execution_authorizations a
      join public.qa_supervised_price_permits permit on permit.job_id=a.job_id and permit.policy_version=p.version
      join public.agent_jobs j on j.id=a.job_id and j.status='RUNNING'
      join public.agent_spend_reservations r on r.id=a.reservation_id and r.job_id=j.id
        and r.status='PENDING' and r.budget_key like 'qa:%'
      where a.job_id=p_job and a.policy_version=p.version and a.request_hash=p_hash
        and j.job_type=p_agent and a.maximum_usd<=r.amount_usd
    ) then 'AUTHORIZATION_REQUIRED'
    when exists(select 1 from public.qa_openai_send_decisions where job_id=p_job and result='ALLOWED')
      then 'ALREADY_ATTEMPTED'
    else 'ALLOWED'
  end;
  insert into public.qa_openai_send_decisions(agent,job_id,policy_version,scope,result)
  values(left(coalesce(p_agent,'UNKNOWN'),80),p_job,p.version,left(coalesce(p_scope,''),240),decision);
  return case when decision='COUNT_ALLOWED' then 'ALLOWED' else decision end;
end $$;
revoke all on function public.qa_s28_gate_openai_send(text,uuid,text,text,boolean) from public,anon,authenticated;
grant execute on function public.qa_s28_gate_openai_send(text,uuid,text,text,boolean) to service_role;
