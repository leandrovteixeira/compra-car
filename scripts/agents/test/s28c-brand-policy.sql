-- Rollback-only synthetic policy proofs; no provider, extraction or canonical decisions.
begin;
insert into public.profiles(id,status,role) values('10000000-0000-4000-8000-000000000001','active','admin');
insert into public.qa_budget_policy(singleton,enabled) values(true,false);
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
 values('DISABLED',true,10,1,.5,1,1,'{}','Synthetic baseline');
insert into public.brand_connector_targets(brand) values('Volkswagen');
insert into public.catalog_mmvs(brand,market) values('Volkswagen','BR'),('Independent','BR');
set local role service_role;
do $$
declare p public.qa_execution_policy_revisions; v bigint; previous bigint; actor uuid:='10000000-0000-4000-8000-000000000001';
  agents text[]:=array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'];
begin
  if jsonb_array_length(public.qa_s28_flight_brands())<>2 then raise exception 'brand union'; end if;
  select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
  previous:=p.version;
  v:=public.qa_s28_edit_brand_control(previous,actor,'Volkswagen',true,'WATCH',agents);
  if v<=previous then raise exception 'version not advanced'; end if;
  if public.qa_s28_edit_brand_control(v,actor,'Volkswagen',true,'WATCH',agents)<>v then raise exception 'duplicate revision'; end if;
  begin
    perform public.qa_s28_edit_brand_control(previous,actor,'Volkswagen',false,'WATCH',agents);
    raise exception 'stale accepted';
  exception when others then if SQLERRM<>'COST_POLICY_STALE' then raise; end if; end;
  begin
    perform public.qa_s28_edit_brand_control(v,'10000000-0000-4000-8000-000000000099','Volkswagen',true,'WATCH',agents);
    raise exception 'forged actor';
  exception when others then if SQLERRM<>'COST_POLICY_ACTOR_DENIED' then raise; end if; end;
  v:=public.qa_s28_edit_flight_policy(v,actor,'Synthetic supervised activation','{"mode":"SUPERVISED","paused":false}');
  select * into p from public.qa_execution_policy_revisions where version=v;
  if public.qa_s28_brand_policy_reason(p,'Volkswagen','FIPE_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then raise exception 'watch deterministic'; end if;
  if public.qa_s28_brand_policy_reason(p,'Volkswagen','PRICE_INTELLIGENCE',true)<>'WATCH_DETERMINISTIC_ONLY' then raise exception 'watch paid'; end if;
  if public.qa_s28_brand_policy_reason(p,'Independent','FIPE_DISCOVERY',false)<>'BRAND_DISABLED' then raise exception 'default brand'; end if;
  p.paused:=true;
  if public.qa_s28_brand_policy_reason(p,'Volkswagen','FIPE_DISCOVERY',false)<>'GLOBAL_PAUSED' then raise exception 'pause precedence'; end if;
  p.paused:=false;p.mode:='SHADOW';
  if public.qa_s28_brand_policy_reason(p,'Volkswagen','FIPE_DISCOVERY',false)<>'SHADOW_PLAN_ONLY' then raise exception 'shadow'; end if;
  p.mode:='SUPERVISED';p.profiles:=p.profiles||'{"agentControls":{"FIPE_DISCOVERY":false}}';
  if public.qa_s28_brand_policy_reason(p,'Volkswagen','FIPE_DISCOVERY',false)<>'AGENT_DISABLED' then raise exception 'switch'; end if;
  v:=public.qa_s28_edit_brand_control(v,actor,'Volkswagen',true,'WATCH',array['WATCHER']);
  select * into p from public.qa_execution_policy_revisions where version=v;
  if public.qa_s28_brand_policy_reason(p,'Volkswagen','FIPE_DISCOVERY',false)<>'BRAND_AGENT_DISABLED' then raise exception 'matrix'; end if;
  if p.month_usd<>10 or p.day_usd<>1 or p.agent_day_usd<>.5 or p.global_slots<>1 or p.brand_slots<>1 then raise exception 'limits changed'; end if;
  if exists(select from public.qa_budget_policy where enabled) then raise exception 'admission activated'; end if;
  if (select count(*) from jsonb_object_keys(p.profiles#>'{brandControls,VOLKSWAGEN,agents}'))<>8 then raise exception 'eight agents missing'; end if;
  begin
    perform public.qa_s28_edit_flight_policy(v,actor,'Synthetic forbidden expansion','{"monthUsd":11,"dayUsd":1,"agentDayUsd":0.5,"globalSlots":1}');
    raise exception 'budget expanded';
  exception when others then if SQLERRM<>'COST_POLICY_EDIT_INVALID' then raise; end if; end;
  if has_table_privilege('service_role','public.qa_execution_policy_revisions','UPDATE') then raise exception 'financial grant'; end if;
  if has_function_privilege('authenticated','public.qa_s28_edit_brand_control(bigint,uuid,text,boolean,text,text[])','EXECUTE') then raise exception 'public mutation'; end if;
end $$;
reset role;
rollback;
