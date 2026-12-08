-- QA only. Historical entries stay unlinked unless independently attested.
alter table public.agent_spend_reservations
  add column job_id uuid references public.agent_jobs(id);
create unique index agent_spend_reservations_job_unique
  on public.agent_spend_reservations(job_id) where job_id is not null;

create function public.qa_agent_spend_admit_job(p_job_id uuid,p_budget_key text,p_model text,p_max_amount_usd numeric)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs; existing public.agent_spend_reservations; admission jsonb;
begin
  select * into j from public.agent_jobs where id=p_job_id for update;
  if not found or j.status<>'RUNNING' or p_model is distinct from j.job_type
    or p_budget_key is distinct from concat('qa:',upper(j.market),':',
      regexp_replace(upper(btrim(j.brand)),'\s+',' ','g'),':',j.job_type)
  then raise exception 'COST_INVALID_SCOPE'; end if;
  select * into existing from public.agent_spend_reservations where job_id=p_job_id;
  if found then
    -- A worker replay cannot prove the original attempt never reached the provider.
    raise exception 'COST_JOB_ALREADY_ADMITTED';
  end if;
  admission:=public.agent_spend_reserve_remaining(p_budget_key,p_model,p_max_amount_usd);
  update public.agent_spend_reservations set job_id=p_job_id where id=(admission->>'id')::uuid;
  return admission;
end $$;

create function public.qa_agent_spend_close_job(p_id uuid)
returns text language plpgsql security definer set search_path='' as $$
declare entry public.agent_spend_reservations;
begin
  select * into entry from public.agent_spend_reservations where id=p_id and job_id is not null
    and budget_key like 'qa:%' for update;
  if not found then raise exception 'COST_RESERVATION_NOT_FOUND'; end if;
  if entry.status='PENDING' then
    perform public.agent_spend_complete(p_id,false);
    return 'UNKNOWN';
  end if;
  return entry.status;
end $$;

create function public.qa_agent_spend_snapshot(p_budget_key text)
returns jsonb language sql stable security invoker set search_path='' as $$
  select jsonb_build_object('budgetKey',b.budget_key,'capUsd',b.cap_usd,
    'availableUsd',b.cap_usd-b.reserved_usd,'committedUsd',b.reserved_usd,
    'reservations',coalesce((
      select jsonb_agg(jsonb_build_object('id',r.id,'jobId',r.job_id,'runId',j.run_id,
        'reservedUsd',r.amount_usd,'status',r.status,'settledUsd',r.actual_cost_usd,
        'settlementSource',r.reconciliation_source,'createdAt',r.created_at,
        'estimatedUsd',usage.estimated,'calls',usage.calls,'inputTokens',usage.input_tokens,
        'outputTokens',usage.output_tokens,'searches',usage.searches) order by r.created_at desc)
      from public.agent_spend_reservations r left join public.agent_jobs j on j.id=r.job_id
      left join lateral (
        select sum(u.estimated_cost_usd) estimated,count(*) calls,sum(u.input_tokens) input_tokens,
          sum(u.output_tokens) output_tokens,sum(u.web_search_count) searches
        from public.agent_ai_usage_events u where u.job_id=j.id or u.run_id=j.run_id
          or u.intended_run_id=j.run_id
      ) usage on j.id is not null
      where r.budget_key=b.budget_key
    ),'[]'::jsonb))
  from public.agent_spend_budgets b where b.budget_key=p_budget_key and b.budget_key like 'qa:%';
$$;

revoke all on function public.qa_agent_spend_admit_job(uuid,text,text,numeric),
  public.qa_agent_spend_close_job(uuid),public.qa_agent_spend_snapshot(text)
  from public,anon,authenticated;
grant execute on function public.qa_agent_spend_admit_job(uuid,text,text,numeric),
  public.qa_agent_spend_close_job(uuid),public.qa_agent_spend_snapshot(text) to service_role;
