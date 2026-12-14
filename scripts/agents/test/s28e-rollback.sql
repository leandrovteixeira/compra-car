begin;
savepoint a;
do $test$
declare p public.qa_execution_policy_revisions; a uuid; v bigint; j public.agent_jobs; w public.qa_s28e_windows; i int; total int;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 a:=p.actor_id;v:=p.version;
 if not p.paused or (select enabled from public.qa_budget_policy where singleton) or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then raise exception 'QA_NOT_IDLE';end if;
 for i in 1..4 loop
 if public.qa_s28e_next('2026-12-14 23:00-03',i,23)<>'2026-12-14 23:00-03'::timestamptz+make_interval(hours=>24/i) then raise exception 'BAD_INTERVAL';end if;
 end loop;
 if public.qa_s28e_next(now(),0,1) is not null then raise exception 'MANUAL';end if;
 v:=public.qa_s28_toggle_flight_control(v,a,'brand','FORD',true);
 v:=public.qa_s28e_schedule(v,a,'BRAND_CONNECTOR',4,23,false);
 v:=public.qa_s28_edit_flight_policy(v,a,'S28E QA rollback','{"mode":"SUPERVISED","paused":false}');
 select * into p from public.qa_execution_policy_revisions where version=v;
 select * into strict w from public.qa_s28e_windows where agent='BRAND_CONNECTOR' and brand='FORD';
 if w.next_at is null then raise exception 'CLOCK_MISSING';end if;
 select * into strict j from public.agent_jobs where job_type='SOURCE_MONITOR' and brand='Ford' order by created_at desc limit 1;
 if public.qa_s28e_open(p,j) then raise exception 'EARLY';end if;
 update public.qa_s28e_windows set next_at=now()-interval '2 days' where brand='FORD' and agent='BRAND_CONNECTOR';
 perform public.qa_s28e_tick(p);
 select * into strict w from public.qa_s28e_windows where brand='FORD' and agent='BRAND_CONNECTOR';
 if w.next_at<=now() then raise exception 'CATCHUP'; end if;
 perform public.qa_s28e_tick(p);
 if exists(select from public.qa_s28e_windows where brand='FORD' and agent='BRAND_CONNECTOR' and next_at<>w.next_at) then raise exception 'REPLAY';end if;
 v:=public.qa_s28e_schedule(v,a,'BRAND_CONNECTOR',0,0,true);
 select * into p from public.qa_execution_policy_revisions where version=v;
 if not public.qa_s28e_open(p,j) then raise exception 'EVENT_MISSED';end if;
 j.brand:='Kia';
 if public.qa_s28_job_start_allowed(p,j) then raise exception 'BRAND_SCOPE';end if;
 j.brand:='Ford';
 v:=public.qa_s28_toggle_flight_control(v,a,'agent','BRAND_CONNECTOR',false);
 select * into p from public.qa_execution_policy_revisions where version=v;
 if public.qa_s28_job_start_allowed(p,j) then raise exception 'OFF';end if;
 if (select (created_at at time zone 'America/Sao_Paulo')::date from public.agent_findings where id='0e4c2bb5-fbf8-49a1-8a17-613eab89a451') is distinct from date '2026-12-13' then raise exception 'LOCAL_DATE';end if;
 if public.qa_s28b_fipe_proposal('afebc4da-4e46-45ee-95bd-f17136532368')->>'reviewBlocked'<>'false' then raise exception 'STALE_MAPPING';end if;
end $test$;
select 'PASS' as checks;
rollback to a;
do $test$
declare p public.qa_execution_policy_revisions; a uuid; v bigint; j public.agent_jobs; w public.qa_s28e_windows;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 a:=p.actor_id;v:=p.version;
 if not p.paused or (select enabled from public.qa_budget_policy where singleton) or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then raise exception 'QA_NOT_IDLE';end if;
 v:=public.qa_s28_edit_brand_control(v,a,'FORD',true,'WATCH',array['BRAND_CONNECTOR']);
 v:=public.qa_s28e_schedule(v,a,'BRAND_CONNECTOR',1,extract(hour from now() at time zone 'America/Sao_Paulo')::int,false);
 v:=public.qa_s28_edit_flight_policy(v,a,'S28E QA rollback','{"mode":"SUPERVISED","paused":false}');
 select * into p from public.qa_execution_policy_revisions where version=v;
 select * into strict j from public.agent_jobs where status='COMPLETED' and input->>'fordConfigurator'='true' order by completed_at desc limit 1;
 insert into public.agent_jobs(job_type,status,brand,market,created_by,input) values(j.job_type,'QUEUED',j.brand,j.market,a,
  jsonb_build_object('provider','classified-sources','brandIdentitySourceRunId',j.input->>'brandIdentitySourceRunId','fordConfigurator',true));
 if exists(select from public.claim_next_agent_job()) then raise exception 'EARLY_CLAIM';end if;
 if (select count(*) from public.agent_jobs where status='QUEUED' and input->>'fordConfigurator'='true')<>1 then raise exception 'EVENT_NOT_QUEUED';end if;
 update public.qa_s28e_windows set next_at=now()-interval '2 days' where brand='FORD' and agent='BRAND_CONNECTOR';
 select * into strict j from public.claim_next_agent_job();
 if j.brand<>'Ford' or j.job_type<>'BRAND_CONNECTOR' then raise exception 'BAD_CLAIM';end if;
 if exists(select from public.claim_next_agent_job()) then raise exception 'SLOT_VIOLATION'; end if;
 if (select count(*) from public.agent_jobs where status='RUNNING' and input->>'fordConfigurator'='true')<>1 then raise exception 'REPEATED';end if;
end $test$;
select 'PASS' as checks;
rollback to a;
do $test$
declare p public.qa_execution_policy_revisions; a uuid; v bigint; j public.agent_jobs; w public.qa_s28e_windows;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 a:=p.actor_id;v:=p.version;
 if not p.paused or (select enabled from public.qa_budget_policy where singleton) or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then raise exception 'QA_NOT_IDLE';end if;
 v:=public.qa_s28_edit_brand_control(v,a,'FORD',true,'WATCH',array['WATCHER']);
 v:=public.qa_s28e_schedule(v,a,'WATCHER',1,extract(hour from now() at time zone 'America/Sao_Paulo')::int,false);
 v:=public.qa_s28_edit_flight_policy(v,a,'S28E QA rollback','{"mode":"SUPERVISED","paused":false}');

 update public.qa_s28e_windows set next_at=now()-interval '2 days' where brand='FORD' and agent='WATCHER';
 perform public.claim_next_agent_job();
 perform public.claim_next_agent_job();
 if (select count(*) from public.watcher_schedule_jobs where status='QUEUED')<>1 then raise exception 'WATCHER_WINDOW';end if;
 if not exists(select from public.watcher_claim_schedule_job()) then raise exception 'WATCHER_MISSED';end if;
 if exists(select from public.watcher_claim_schedule_job()) then raise exception 'WATCHER_CONCURRENT';end if;
end $test$;
select 'PASS' as checks;
rollback to a;
do $run$
declare p public.qa_execution_policy_revisions; a uuid; v bigint; agent text;
 allowed text[]:=array['BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','PRICE_INTELLIGENCE','SPEC_INTELLIGENCE'];
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 a:=p.actor_id;v:=p.version;
 if not p.paused or (select enabled from public.qa_budget_policy where singleton) or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) or exists(select from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true') then raise exception 'QA_NOT_IDLE';end if;
 v:=public.qa_s28_edit_brand_control(v,a,'FORD',true,'WATCH',allowed);
 foreach agent in array allowed loop
 v:=public.qa_s28e_schedule(v,a,agent,0,0,true);
 end loop;
 v:=public.qa_s28_edit_flight_policy(v,a,'S28E QA Ford deterministic zero provider','{"mode":"SUPERVISED","paused":false}');
end $run$;
select version,mode,paused,profiles#>'{brandControls,FORD}' as ford from qa_execution_policy_revisions order by version desc limit 1;
do $check$
begin
 perform public.claim_next_agent_job();
 perform public.claim_next_agent_job();
 if exists(select from public.agent_jobs where status in ('QUEUED','RUNNING')) then raise exception 'UNEXPECTED_REPLAY';end if;
end $check$;
select 'PASS' as checks;
rollback;
