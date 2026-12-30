create or replace function public.qa_watcher_schedule_contract() returns jsonb language plpgsql stable set search_path='' as $fn$
declare p public.qa_execution_policy_revisions;cfg jsonb;w record;f integer;h integer;a boolean;reason text;slot timestamptz;next_slot timestamptz;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 cfg:=p.profiles#>'{agentSchedules,WATCHER}';f:=coalesce((cfg->>'frequency')::int,0);h:=coalesce((cfg->>'hour')::int,0);a:=coalesce((cfg->>'autoRun')::boolean,false);
 select last_at,scanned_at into w from public.qa_s28e_windows where agent='WATCHER' and last_at<=now()
 and scanned_at is not null and now()<last_at+interval '1 hour' and scanned_at<=now()
 and public.qa_s28_brand_policy_reason(p,brand,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 order by scanned_at desc limit 1;
 select min(next_at) into next_slot from public.qa_s28e_windows where agent='WATCHER'
 and public.qa_s28_brand_policy_reason(p,brand,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
 reason:=case when p.paused then 'BLOCKED_PAUSED'
 when p.mode not in('SUPERVISED','AUTONOMOUS') then 'BLOCKED_GLOBAL_MODE'
 when not public.qa_s28_read_agent_control('WATCHER') then 'BLOCKED_AGENT_DISABLED'
 when not exists(select from jsonb_object_keys(p.profiles->'brandControls') b where public.qa_s28_brand_policy_reason(p,b,'WATCHER',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK') then 'BLOCKED_BRAND_SCOPE'
 when a then 'ELIGIBLE_AUTO_RUN'
 when w.scanned_at is not null then 'ELIGIBLE_SCHEDULE_WINDOW'
 when f=0 then 'SCHEDULE_DISABLED' else 'WAITING_SCHEDULE' end;
 if w.last_at is not null then slot:=w.last_at;
 elsif a and f in(1,2,3,4,6,8,12,24) then slot:=public.qa_s28e_next(now(),f,h)-make_interval(hours=>24/f);end if;
 return jsonb_build_object('revision','WATCHER_SCHEDULE_V2','policyVersion',p.version,'allowed',reason like 'ELIGIBLE_%',
 'status',reason,'autoRun',a,'frequency',f,'hour',h,'timezone','America/Sao_Paulo','nextAt',next_slot,'admissionWindow',slot);
end $fn$;
