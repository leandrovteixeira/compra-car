-- Newly verified official redirect destinations, not a retry of a completed job.
begin;
do $$
declare p public.qa_execution_policy_revisions; v bigint; a text; parent uuid; evidence jsonb;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled)
   or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
   or exists(select from public.agent_jobs where input->>'s28dBrandRedirectRecovery'='true')
   or not exists(select from public.agent_jobs where input->>'s28dBrandSourceReplay'='true' and status='COMPLETED')
 then raise exception 'S28D_REDIRECT_RECOVERY_NOT_ELIGIBLE'; end if;
 evidence:='[{"from":"https://www.ford.com.br/veiculos-comerciais/xl-ch-mt.html","to":"https://www.ford.com.br/picapes/ranger/compare-as-versoes/xl-20-ch-4x4-mt/","http":200,"redirects":2},{"from":"https://www.ford.com.br/veiculos-comerciais/xl-ch-at.html","to":"https://www.ford.com.br/picapes/ranger/compare-as-versoes/xl-20-ch-4x4-at/","http":200,"redirects":3},{"from":"https://www.ford.com.br/veiculos-comerciais/transit-chassi.html","to":"https://www.ford.com.br/ford-pro/transit-chassi/","http":200,"redirects":2}]';
 select f.run_id into strict parent from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
 join public.agent_findings f on f.id=c.source_finding_id where c.status='ACTIVE' and t.market='BR' and upper(t.brand)='FORD';
 v:=p.version;
 foreach a in array array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
   v:=public.qa_s28_edit_agent_control(v,p.actor_id,'S28D verified redirect recovery: deterministic scope',a,a='BRAND_CONNECTOR');
 end loop;
 v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'brand','Ford',true);
 v:=public.qa_s28_edit_flight_policy(v,p.actor_id,'S28D verified redirect evidence; zero paid calls','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
 insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
 values('BRAND_CONNECTOR','QUEUED','BR','Ford',jsonb_build_object(
   'provider','deterministic-expansion','brandSourceExpandRunId',parent,'persistFindings',true,'mode','health-check',
   's28dBrandRedirectRecovery',true,'sourceRecoveryEvidence',evidence,
   'recoveryOfJobId',(select id from public.agent_jobs where input->>'s28dBrandSourceReplay'='true'),
   's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason','NEW_OFFICIAL_REDIRECT_EVIDENCE',
     'evidenceVersion',md5(evidence::text),'policyRevision',v,'maximumProviderCalls',0,'maximumUsd',0,
     'priority','P1','auditOrigin','S28D_OPERATOR_AUTHORIZED_RECOVERY')),p.actor_id);
end $$;
commit;
