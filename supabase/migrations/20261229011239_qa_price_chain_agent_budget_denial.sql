-- Keep agent-specific caps in both preflight and the locked reserve/Gate recheck.
do $$ declare ddl text;begin
 select pg_get_functiondef(oid) into strict ddl from pg_proc where pronamespace='public'::regnamespace
  and proname='qa_s28i_finance';
 execute replace(ddl,'FUNCTION public.qa_s28i_finance(','FUNCTION public.qa_price_prev_qa_s28i_finance(');
end $$;
revoke all on function public.qa_price_prev_qa_s28i_finance(public.qa_execution_policy_revisions,text,numeric,boolean,text,integer)
 from public,anon,authenticated;
grant execute on function public.qa_price_prev_qa_s28i_finance(public.qa_execution_policy_revisions,text,numeric,boolean,text,integer) to service_role;

create or replace function public.qa_s28i_finance(p public.qa_execution_policy_revisions,b text,usd numeric,held boolean,a text,bytes integer)
returns text language plpgsql stable set search_path='' as $$
declare why text;k text;begin
 why:=public.qa_price_prev_qa_s28i_finance(p,b,usd,held,a,bytes);
 if why<>'ELIGIBLE' or a<>'PRICE_INTELLIGENCE' or held then return why;end if;
 k:=concat('qa:BR:',b,':PRICE_INTELLIGENCE');
 if exists(select from public.agent_spend_budgets where budget_key=k)
  and public.qa_s28_key_available(k)<usd then return 'AGENT_BUDGET_LIMIT';end if;
 return why;
end $$;

create or replace function public.qa_price_chain_preflight(p public.qa_execution_policy_revisions,b text)
returns jsonb language plpgsql set search_path='' as $$
declare pr public.products;c jsonb; why text; state text; prior public.agent_jobs; result jsonb;
begin
 why:=public.qa_s28i_finance(p,b,null,false,'PRICE_INTELLIGENCE',0);
 if why<>'NO_NEW_EVIDENCE' then return jsonb_build_object('reason',why);end if;
 for pr in select x.* from public.products x left join public.qa_price_chain_state cs on cs.product_id=x.id
  where x.is_active and x.mmv_id is not null and public.qa_s28f_key(x.brand)=b
   and not exists(select from public.vw_current_product_public_prices where product_id=x.id)
  and (cs.retry_at is null or cs.retry_at<=now() or x.updated_at>cs.checked_at
    or exists(select from public.catalog_mmv_model_years y where y.mmv_id=x.mmv_id and y.updated_at>cs.checked_at)
    or exists(select from public.catalog_mmv_fipe_mappings fm where fm.mmv_id=x.mmv_id and fm.updated_at>cs.checked_at)
    or exists(select from public.qa_s28e_windows w where w.agent='PRICE_INTELLIGENCE'
      and w.brand=b and w.scanned_at>cs.checked_at)
    or exists(select from public.agent_source_snapshots ss where public.qa_s28f_key(ss.brand)=b
      and ss.observed_at>cs.checked_at and ss.http_status=200))
  order by cs.checked_at nulls first,x.id limit 4
 loop
  c:=public.qa_price_chain_candidate(pr.id::text);
  if c is null then
   insert into public.qa_price_chain_state(product_id,state,reason,checked_at,retry_at)
   values(pr.id,'BLOCKED_DEPENDENCY','DEPENDENCY_OR_PRICE_REVIEW_BLOCKED',clock_timestamp(),now()+interval '1 hour')
   on conflict(product_id) do update set state=excluded.state,reason=excluded.reason,
    checked_at=excluded.checked_at,retry_at=excluded.retry_at;
   continue;
  end if;
  why:=c->>'blocker';state:='BLOCKED_SOURCE';prior:=null;
  if why is null then
   -- Only send once for this semantic evidence, even across windows/restarts.
   select j.* into prior from public.agent_jobs j where j.input->>'provider'='flight-paid'
    and j.job_type='PRICE_INTELLIGENCE' and j.input->>'scope'=c->>'scope'
    order by j.created_at desc,j.id desc limit 1;
   if prior.id is not null and (prior.status in ('QUEUED','RUNNING','COMPLETED')
    or exists(select from public.qa_openai_send_decisions sd where sd.job_id=prior.id and sd.result='ALLOWED')) then
    select r.summary into result from public.agent_runs r where r.id=prior.run_id;
    why:=case when exists(select from public.agent_spend_reservations where job_id=prior.id and status='UNKNOWN')
     then 'UNKNOWN_RESERVATION_EXPOSURE' else coalesce(result->>'reason','UNCHANGED_EVIDENCE') end;
    state:=case when prior.status='COMPLETED' then coalesce(result->>'state','OUTCOME_RECORDED') else 'WAIT_EVIDENCE' end;
   elsif prior.created_at>now()-interval '1 hour' then
    why:=public.qa_s28i_finance(p,b,(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'));
    if why='ELIGIBLE' then why:='RETRY_WAIT';state:='RETRY_WAIT';
    else state:=case when why in ('DAY_LIMIT','MONTH_LIMIT','AGENT_LIMIT','JOB_LIMIT','AGENT_BUDGET_LIMIT')
     then 'BLOCKED_BUDGET' else 'BLOCKED_POLICY' end;end if;
   elsif c->'deterministicQuote' is distinct from 'null'::jsonb and c->'deterministicQuote' is not null then
    result:=public.qa_s28h_apply(p,pr,'PRICE_INTELLIGENCE',c->'panel',c->>'scope',c->'deterministicQuote');
    why:=result->>'state';state:='AWAITING_REVIEW';
   else
    why:=public.qa_s28i_finance(p,b,(c->>'usd')::numeric,false,'PRICE_INTELLIGENCE',octet_length(c->>'wire'));
    state:=case when why='ELIGIBLE' then 'READY' when why in ('DAY_LIMIT','MONTH_LIMIT','AGENT_LIMIT','JOB_LIMIT','AGENT_BUDGET_LIMIT')
     then 'BLOCKED_BUDGET' when why='SLOT_BUSY' then 'WAIT_CONCURRENCY' else 'BLOCKED_POLICY' end;
   end if;
  end if;
  insert into public.qa_price_chain_state(product_id,evidence_key,state,reason,job_id,details,checked_at,retry_at)
  values(pr.id,c->>'scope',state,coalesce(why,'UNAVAILABLE'),prior.id,
   jsonb_build_object('policyRevision',p.version,'maximumUsd',c->'usd','sourceEvidence',
    case when c->>'wire' is not null then ((c->>'wire')::jsonb->>'input')::jsonb->'officialSources' end,
    'deterministicFirst',true),clock_timestamp(),case when state='BLOCKED_BUDGET' then now()+interval '1 minute'
    when why<>'ELIGIBLE' then now()+interval '1 hour' end)
  on conflict(product_id) do update set evidence_key=excluded.evidence_key,state=excluded.state,reason=excluded.reason,
   job_id=excluded.job_id,details=case when qa_price_chain_state.evidence_key=excluded.evidence_key
   then qa_price_chain_state.details||excluded.details else excluded.details end,
   checked_at=excluded.checked_at,retry_at=excluded.retry_at;
  if why='ELIGIBLE' then return jsonb_build_object('reason',why,'candidate',c-'wire'-'panel'-'deterministicQuote','exposure',c->'usd');end if;
 end loop;
 return jsonb_build_object('reason',coalesce(why,'NO_ELIGIBLE_GAP'));
end $$;
