-- Existing shared queue + admission trigger. Deterministic Worker branch only.
begin;
do $$
declare p public.qa_execution_policy_revisions; parent uuid; evidence text; j uuid;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'SUPERVISED' or p.paused or exists(select from public.qa_budget_policy where enabled)
   or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
   or not exists(select from public.agent_jobs where input->>'s28dSourceRecovery'='true' and status='COMPLETED')
   or exists(select from public.agent_jobs where input->>'s28dBrandSourceReplay'='true')
 then raise exception 'S28D_REPLAY_NOT_ELIGIBLE'; end if;
 select f.run_id,md5(jsonb_build_array(c.fingerprint,(select jsonb_agg(jsonb_build_array(s.id,s.normalized_sha256) order by s.id)
   from public.agent_source_snapshots s join public.agent_jobs recovery on recovery.input->>'s28dSourceRecovery'='true'
   where s.observed_at between recovery.claimed_at and recovery.completed_at and s.http_status=200))::text)
 into strict parent,evidence from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
 join public.agent_findings f on f.id=c.source_finding_id where c.status='ACTIVE' and t.market='BR' and upper(t.brand)='FORD';
 insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
 values('BRAND_CONNECTOR','QUEUED','BR','Ford',jsonb_build_object(
   'provider','deterministic-expansion','brandSourceExpandRunId',parent,'persistFindings',true,'mode','health-check',
   's28dBrandSourceReplay',true,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
     'reason','RECOVERED_OFFICIAL_SOURCE_EVIDENCE','evidenceVersion',evidence,'policyRevision',p.version,
     'maximumProviderCalls',0,'maximumUsd',0,'priority','P1','auditOrigin','S28D_OPERATOR_AUTHORIZED_RECOVERY')),p.actor_id)
 returning id into j;
end $$;
commit;
