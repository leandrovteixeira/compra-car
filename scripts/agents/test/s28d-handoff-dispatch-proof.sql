-- Shared dispatcher proof in the isolated fixture: OFF -> Brand -> MMV -> no duplicate.
begin;
insert into public.profiles(id,status,role) values('10000000-0000-4000-8000-000000000001','active','admin');
insert into public.qa_budget_policy(singleton,enabled) values(true,false);
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,actor_id,profiles,reason)
values('SUPERVISED',true,10,1,.5,1,1,'10000000-0000-4000-8000-000000000001',
 '{"agentControls":{"BRAND_CONNECTOR":false,"MMV_DISCOVERY":false},"brandControls":{"FORD":{"enabled":true,"mode":"SUPERVISED","agents":{"BRAND_CONNECTOR":true,"MMV_DISCOVERY":true}}}}','Synthetic dispatcher');
insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,completed_at)
values('20000000-0000-4000-8000-000000000002','BRAND_CONNECTOR','COMPLETED','BR','Ford','deterministic-expansion','{}','{"productPagesVerified":13}',now());
set local role service_role;
do $$ declare j public.agent_jobs; child public.agent_jobs; p public.qa_execution_policy_revisions;
begin
 if (select count(*) from public.claim_next_agent_job())<>0 then raise exception 'PAUSE_BYPASSED';end if;
 update public.qa_execution_policy_revisions set paused=false;
 if (select count(*) from public.claim_next_agent_job())<>0 then raise exception 'BRAND_AGENT_OFF_BYPASSED';end if;
 update public.qa_execution_policy_revisions set profiles=jsonb_set(profiles,'{agentControls,BRAND_CONNECTOR}','true');
 select * into j from public.claim_next_agent_job();
 if j.job_type is distinct from 'BRAND_CONNECTOR' or j.status is distinct from 'RUNNING'
   or j.input->>'brandIdentitySourceRunId' is distinct from '20000000-0000-4000-8000-000000000002'
 then raise exception 'BRAND_CLASSIFICATION_NOT_CLAIMED';end if;
 update public.agent_jobs set status='COMPLETED',completed_at=now() where id=j.id;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,completed_at)
 values('50000000-0000-4000-8000-000000000005','BRAND_CONNECTOR','COMPLETED','BR','Ford','classified-sources',
   '{"classificationRevision":"FORD_LITERAL_IDENTITY_V1","classificationFingerprint":"stable-evidence","classifiedSources":[]}','{}',now());
 if (select count(*) from public.claim_next_agent_job())<>0 then raise exception 'MMV_OFF_BYPASSED';end if;
 update public.qa_execution_policy_revisions set profiles=jsonb_set(profiles,'{agentControls,MMV_DISCOVERY}','true');
 select * into child from public.claim_next_agent_job();
 if child.job_type is distinct from 'MMV_DISCOVERY' or child.status is distinct from 'RUNNING'
   or child.input->>'classifiedBrandRunId' is distinct from '50000000-0000-4000-8000-000000000005'
 then raise exception 'MMV_HANDOFF_NOT_CLAIMED';end if;
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 child.input:='{"provider":"openai"}';
 if public.qa_s28_job_start_allowed(p,child) is distinct from false then raise exception 'PAID_PATH_ALLOWED';end if;
 update public.agent_jobs set status='COMPLETED',completed_at=now() where id=child.id;
 if (select count(*) from public.claim_next_agent_job())<>0 or (select count(*) from public.agent_jobs)<>2
 then raise exception 'DUPLICATE_HANDOFF';end if;
 if exists(select from public.agent_spend_reservations) or exists(select from public.qa_budget_policy where enabled)
 then raise exception 'FINANCIAL_STATE_CHANGED';end if;
end $$;
reset role;
rollback;
