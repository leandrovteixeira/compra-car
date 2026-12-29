-- QA normal admission must commit bounded progress before the next brand/stage.
do $guard$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure))<>'71301b57296912deb9b11b24cf1e792d' then raise exception 'PRICE_MY_PREFLIGHT_PARALLEL_CHANGE:qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan';end if;
 select pg_get_functiondef('public.qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(','FUNCTION public.qa_my_prev_price_admission(');
end $guard$;
do $guard$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure))<>'1799ff3a653d54e579e5d52c51e69644' then raise exception 'PRICE_MY_PREFLIGHT_PARALLEL_CHANGE:qa_runtime_normal_qa_price_prev_qa_s28_paid_plan';end if;
 select pg_get_functiondef('public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(','FUNCTION public.qa_my_prev_other_admission(');
end $guard$;
do $guard$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_price_chain_preflight(qa_execution_policy_revisions,text)'::regprocedure))<>'ee3dd2b0f1aed01a4367e34636b499af' then raise exception 'PRICE_MY_PREFLIGHT_PARALLEL_CHANGE:qa_price_chain_preflight';end if;
 select pg_get_functiondef('public.qa_price_chain_preflight(qa_execution_policy_revisions,text)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_price_chain_preflight(','FUNCTION public.qa_my_prev_price_preflight(');
end $guard$;
do $guard$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_runtime_spec_preflight(qa_execution_policy_revisions,text)'::regprocedure))<>'9fb36086b08f58c4d757f7707650e8bb' then raise exception 'PRICE_MY_PREFLIGHT_PARALLEL_CHANGE:qa_runtime_spec_preflight';end if;
 select pg_get_functiondef('public.qa_runtime_spec_preflight(qa_execution_policy_revisions,text)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_runtime_spec_preflight(','FUNCTION public.qa_my_prev_spec_preflight(');
end $guard$;
create function public.qa_price_my_next_admission(p public.qa_execution_policy_revisions,family text)
returns jsonb language plpgsql set search_path='' as $cursor$
declare cursor_row public.qa_runtime_preflight_cursor;n bigint;next_scope jsonb;begin
 insert into public.qa_runtime_preflight_cursor(stage,brand) values(family,'*') on conflict do nothing;
 select * into strict cursor_row from public.qa_runtime_preflight_cursor where stage=family and brand='*' for update;
 select count(*) into n from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true';
 if n=0 then return null;end if;
 if family='PRICE_ADMISSION' then
  select jsonb_build_object('agent','PRICE_INTELLIGENCE','brand',key) into next_scope
   from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key
   offset mod(cursor_row.cursor_id,n) limit 1;
 else
  select jsonb_build_object('agent',agent,'brand',key) into next_scope from
   unnest(array['MMV_DISCOVERY','SPEC_INTELLIGENCE','BRAND_CONNECTOR','PRODUCT_YEAR']) with ordinality a(agent,ordinal)
   cross join jsonb_each(p.profiles->'brandControls') b where value->>'enabled'='true'
   order by ordinal,key offset mod(cursor_row.cursor_id,n*4) limit 1;
 end if;
 update public.qa_runtime_preflight_cursor set cursor_id=cursor_id+1,checked_at=now(),state=next_scope,input_version=p.version::text where stage=family and brand='*';
 return next_scope;
end $cursor$;

create or replace function public.qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $price$
declare scope jsonb;b text;c jsonb;begin
 if p.paused or p.mode<>'SUPERVISED' or p.actor_id is null or not exists(select from public.qa_budget_policy where singleton and enabled)
  or public.qa_runtime_queue_busy(p) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions) or public.qa_runtime_queue_busy(p) then return;end if;
 scope:=public.qa_price_my_next_admission(p,'PRICE_ADMISSION');b:=scope->>'brand';
 if b is not null then
  c:=public.qa_price_chain_preflight(p,b)->'candidate';
  if c is not null then
   insert into public.agent_jobs(job_type,market,brand,created_by,input)
   values('PRICE_INTELLIGENCE','BR',b,p.actor_id,c||jsonb_build_object('revision',p.version,'provider','flight-paid'));return;
  end if;
 end if;
 perform public.qa_price_prev_qa_s28_paid_plan(p);
end $price$;

create or replace function public.qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $paid$
declare scope jsonb;b text;a text;c jsonb;begin
 if p.paused or p.mode<>'SUPERVISED' or p.actor_id is null or not exists(select from public.qa_budget_policy where singleton and enabled)
  or public.qa_runtime_queue_busy(p) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions) then return;end if;
 scope:=public.qa_price_my_next_admission(p,'OTHER_PAID_ADMISSION');b:=scope->>'brand';a:=scope->>'agent';
 if a is null or b is null then return;end if;
 if a='MMV_DISCOVERY' then
  c:=public.qa_s28_conflict(b);
  if public.qa_s28_finance_reason(p,b,(c->>'usd')::numeric,false) is distinct from 'ELIGIBLE'
   or exists(select from public.agent_jobs j where j.input->>'provider'='flight-paid' and j.input->>'scope'=c->>'scope' and j.created_at>=now()-interval '1 hour') then return;end if;
  c:=c-'wire';
 else c:=public.qa_s28i_preflight(p,a,b)->'candidate';end if;
 if c is not null then
  insert into public.agent_jobs(job_type,market,brand,created_by,input)
   values(a,'BR',b,p.actor_id,c||jsonb_build_object('revision',p.version,'provider','flight-paid'));
 end if;
end $paid$;
CREATE OR REPLACE FUNCTION public.qa_price_chain_preflight(p qa_execution_policy_revisions, b text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
  order by cs.checked_at nulls first,x.id limit 1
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
end $function$;
CREATE OR REPLACE FUNCTION public.qa_runtime_spec_preflight(p qa_execution_policy_revisions, b text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cursor public.qa_runtime_preflight_cursor;fingerprint text;pid bigint;c jsonb;why text;examined int:=0;report jsonb;
begin
 fingerprint:=public.qa_runtime_spec_brand_revision(p,b);
 insert into public.qa_runtime_preflight_cursor(stage,brand) values('SPEC_INTELLIGENCE',b) on conflict do nothing;
 select * into strict cursor from public.qa_runtime_preflight_cursor where stage='SPEC_INTELLIGENCE' and brand=b for update;
 why:=public.qa_s28i_finance(p,b,null,false,'SPEC_INTELLIGENCE',0);
 if why<>'NO_NEW_EVIDENCE' then report:=jsonb_build_object('reason',why,'recovery','AUTHORIZED_POLICY_OR_BUDGET_CAPACITY');
 else
  if cursor.input_version is distinct from fingerprint then cursor.cursor_id:=0;cursor.next_at:=null;end if;
  if cursor.next_at>now() then return cursor.state;end if;
  for pid in select pr.id from public.products pr where pr.is_active and pr.mmv_id is not null
   and public.qa_s28f_key(pr.brand)=b and pr.id>cursor.cursor_id order by pr.id limit 1 loop
   examined:=examined+1;cursor.cursor_id:=pid;
   c:=public.qa_runtime_spec_candidate('SPEC_INTELLIGENCE',b,pid::text);
   if c is null then continue;end if;
   if exists(select from public.agent_jobs j where j.input->>'provider'='flight-paid' and j.input->>'scope'=c->>'scope'
     and (j.status in ('QUEUED','RUNNING','COMPLETED') or j.created_at>now()-interval '1 hour'
      or exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')))
   then continue;end if;
   why:=public.qa_s28i_finance(p,b,(c->>'usd')::numeric,false,'SPEC_INTELLIGENCE',octet_length(c->>'wire'));
   if why='ELIGIBLE' then report:=jsonb_build_object('reason',why,'candidate',c-'wire','exposure',c->'usd');exit;end if;
   report:=jsonb_build_object('reason',why,'recovery','BUDGET_CAPACITY_OR_UNKNOWN_RECONCILIATION');
  end loop;
  report:=coalesce(report,'{"reason":"NO_VERIFIED_UNMAPPED_SPEC_EVIDENCE","recovery":"NEW_SOURCE_IDENTITY_MY_OR_DICTIONARY_EVIDENCE"}');
  if examined<1 then cursor.cursor_id:=0;cursor.next_at:=now()+interval '1 hour';else cursor.next_at:=now()+interval '2 seconds';end if;
 end if;
 update public.qa_runtime_preflight_cursor set cursor_id=cursor.cursor_id,input_version=fingerprint,
  next_at=cursor.next_at,state=report,checked_at=now() where stage='SPEC_INTELLIGENCE' and brand=b;
 return report;
end $function$;
do $acl$ declare f record;begin
 for f in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and (proname like 'qa_price_my_%' or proname like 'qa_my_prev_%') loop
 execute format('revoke all on function %s from public,anon,authenticated',f.sig);execute format('grant execute on function %s to service_role',f.sig);
 end loop;
end $acl$;
