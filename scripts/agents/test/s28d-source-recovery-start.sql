-- Authorized QA recovery: failed sources only, zero model/provider calls.
begin;
do $$
declare p public.qa_execution_policy_revisions; v bigint; a text; baseline jsonb;
 j public.agent_jobs; urls jsonb; evidence text;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled)
   or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
   or exists(select from public.agent_jobs where input->>'s28dSourceRecovery'='true')
   or exists(select from jsonb_each(coalesce(p.profiles->'brandControls','{}')) b where b.value->>'enabled'='true')
 then raise exception 'S28D_SOURCE_RECOVERY_IDLE_REQUIRED'; end if;
 select jsonb_agg(s.source_url order by s.source_url),md5(jsonb_agg(jsonb_build_array(s.id,s.http_status) order by s.id)::text)
 into urls,evidence from public.agent_source_snapshots s join public.agent_jobs original
   on original.id='8ec600b4-2c12-48a1-9790-7e7a0c9b5f55'
 where s.brand='Ford' and s.http_status=599 and s.observed_at between original.claimed_at and original.completed_at;
 if jsonb_array_length(urls)<>5 then raise exception 'S28D_FAILED_RECEIPTS_REQUIRED'; end if;
 baseline:=jsonb_build_object('revision',p.version,'agentControls',p.profiles->'agentControls');v:=p.version;
 foreach a in array array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
   v:=public.qa_s28_edit_agent_control(v,p.actor_id,'S28D source recovery: zero-provider scope',a,a='BRAND_CONNECTOR');
 end loop;
 v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'brand','Ford',true);
 v:=public.qa_s28_edit_flight_policy(v,p.actor_id,'S28D authorized failed HTML recovery; Gate remains OFF','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
 j:=public.enqueue_source_monitor_job('Ford',p.actor_id);
 update public.agent_jobs set input=input||jsonb_build_object('s28dSourceRecovery',true,'s28dRecoveryBaseline',baseline,
   'sourceMonitorUrls',urls,'recoveryOfJobId','8ec600b4-2c12-48a1-9790-7e7a0c9b5f55',
   's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER',
     'evidenceVersion',evidence,'policyRevision',v,'normalizerRevision','S28D_UNICODE_REGEX_FIX',
     'auditOrigin','S28D_OPERATOR_AUTHORIZED_RECOVERY','maximumProviderCalls',0,'maximumUsd',0,'priority','P1'))
 where id=j.id;
end $$;
commit;
