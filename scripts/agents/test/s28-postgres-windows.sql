-- Run only on the disposable fixture database.
begin;
insert into profiles values('00000000-0000-0000-0000-000000000010','active','admin');
insert into qa_financial_baseline(cut_key,cutoff_at,actor_id,policy_version,reason,preflight,legacy_reservations)
values(gen_random_uuid(),date_trunc('month',now(),'UTC')-interval '2 months',
  '00000000-0000-0000-0000-000000000010',1,'Synthetic windows fixture','{}','[]');
insert into qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
values('SUPERVISED',false,100,3,1,3,1,'{}','Synthetic windows policy');
update qa_budget_policy set enabled=true,pilot_brand='Windows';
insert into agent_spend_budgets(budget_key,cap_usd) values('qa:BR:WINDOWS:PRICE_INTELLIGENCE',2);
do $test$
declare
  j uuid;
  k text:='qa:BR:WINDOWS:PRICE_INTELLIGENCE';
  result jsonb;
  before_month timestamptz:=date_trunc('month',now(),'UTC')-interval '1 second';
  before_day timestamptz:=date_trunc('day',now(),'UTC')-interval '1 second';
begin
  insert into agent_jobs(job_type,status,market,brand) values('PRICE_INTELLIGENCE','RUNNING','BR','Windows') returning id into j;
  insert into agent_spend_reservations(budget_key,model,amount_usd,status,actual_cost_usd,created_at)
  values(k,'PRICE_INTELLIGENCE',100,'COMPLETED',100,before_month),
    (k,'PRICE_INTELLIGENCE',1,'COMPLETED',1,before_day);
  begin
    result:=qa_s28_admit_job(j,k,'PRICE_INTELLIGENCE',.03);
    if result->>'id' is null then raise exception 'closed prior windows counted: %',result; end if;
    raise exception 'fixture rollback' using errcode='P0002';
  exception when no_data_found then null;
  end;
  if exists(select 1 from agent_spend_reservations where job_id=j)
    or exists(select 1 from qa_budget_admission_events where job_id=j)
    or (select reserved_usd from agent_spend_budgets where budget_key=k)<>0
  then raise exception 'rolled back admission persisted'; end if;
  insert into agent_spend_reservations(budget_key,model,amount_usd,status,created_at)
  values(k,'PRICE_INTELLIGENCE',1,'UNKNOWN',before_month);
  result:=qa_s28_admit_job(j,k,'PRICE_INTELLIGENCE',.03);
  if result->>'blocked' is distinct from 'COST_BUDGET_EXHAUSTED'
    then raise exception 'UNKNOWN failed to cross windows: %',result;end if;
end $test$;
select 'UTC daily/monthly boundary, UNKNOWN carryover and rollback passed';
rollback;
