-- Isolated PostgreSQL fixture only. No inference or canonical decisions.
begin;
insert into public.profiles(id,status,role) values('10000000-0000-4000-8000-000000000001','active','admin');
insert into public.qa_budget_policy(singleton,enabled) values(true,false);
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
values('DISABLED',true,10,1,.5,1,1,'{}','Synthetic switch baseline');
insert into public.brand_connector_targets(brand) values('Volkswagen'),('Jeep');
set local role service_role;
do $$
declare p public.qa_execution_policy_revisions; v bigint; initial bigint; actor uuid:='10000000-0000-4000-8000-000000000001';
begin
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1; initial:=p.version;
  v:=public.qa_s28_toggle_flight_control(initial,actor,'brand','Volkswagen',true);
  select * into p from public.qa_execution_policy_revisions where version=v;
  if p.profiles#>>'{brandControls,VOLKSWAGEN,enabled}'<>'true' or p.profiles#>>'{brandControls,VOLKSWAGEN,mode}'<>'SUPERVISED' then raise exception 'visible ON ineffective'; end if;
  if (select count(*) from jsonb_each(p.profiles#>'{brandControls,VOLKSWAGEN,agents}') e where e.value='true')<>8 then raise exception 'hidden OFF defaults'; end if;
  if p.profiles#>'{brandControls,JEEP}' is not null then raise exception 'independent brand changed'; end if;
  if public.qa_s28_toggle_flight_control(v,actor,'brand','Volkswagen',true)<>v then raise exception 'duplicate toggle'; end if;
  v:=public.qa_s28_toggle_flight_control(v,actor,'agent','FIPE_DISCOVERY',false);
  select * into p from public.qa_execution_policy_revisions where version=v;
  if public.qa_s28_agent_enabled(p.profiles,'FIPE_DISCOVERY') then raise exception 'agent still ON'; end if;
  if not p.paused or p.mode<>'DISABLED' or exists(select from public.qa_budget_policy where enabled) then raise exception 'global changed'; end if;
  if p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5 or p.global_slots<>1 then raise exception 'budget changed'; end if;
  begin
    perform public.qa_s28_toggle_flight_control(initial,actor,'agent','FIPE_DISCOVERY',true);raise exception 'stale accepted';
  exception when others then if SQLERRM<>'COST_POLICY_STALE' then raise; end if; end;
  begin
    perform public.qa_s28_toggle_flight_control(v,actor,'agent','UNKNOWN',true);raise exception 'unknown accepted';
  exception when others then if SQLERRM<>'COST_POLICY_EDIT_INVALID' then raise; end if; end;
  if has_function_privilege('authenticated','public.qa_s28_toggle_flight_control(bigint,uuid,text,text,boolean)','EXECUTE') then raise exception 'permission widened'; end if;
end $$;
reset role;
rollback;
