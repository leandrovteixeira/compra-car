-- Authorized S28D operational proof: exactly Ford, zero-provider transports.
-- Run only after QA deployment. This is NOT a rollback fixture.
begin;
do $$
declare p public.qa_execution_policy_revisions; baseline jsonb; v bigint; a text; j public.agent_jobs; c record;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled)
    or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
    or exists(select from public.agent_jobs where input->>'s28dOperationalPilot'='true')
    or exists(select from jsonb_each(coalesce(p.profiles->'brandControls','{}'::jsonb)) b where b.value->>'enabled'='true')
    then raise exception 'S28D_IDLE_BASELINE_REQUIRED_OR_PILOT_ALREADY_EXISTS'; end if;
  select bc.id,bc.fingerprint into strict c from public.brand_connectors bc join public.brand_connector_targets t on t.id=bc.target_id
    where bc.status='ACTIVE' and t.market='BR' and upper(btrim(t.brand))='FORD' order by bc.id limit 1;
  baseline:=jsonb_build_object('revision',p.version,'agentControls',p.profiles->'agentControls','mode',p.mode,'paused',p.paused,'brand',p.profiles#>'{brandControls,FORD}');
  v:=p.version;
  foreach a in array array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
    v:=public.qa_s28_edit_agent_control(v,p.actor_id,'S28D: teste operacional autorizado pelo PO, executado via API',a,false);
  end loop;
  v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'brand','Ford',true);
  v:=public.qa_s28_edit_flight_policy(v,p.actor_id,'S28D: piloto determinístico Ford via API; nenhuma autorização paga','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
  v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'agent','BRAND_CONNECTOR',true);
  j:=public.enqueue_source_monitor_job('Ford',p.actor_id);
  update public.agent_jobs set input=input||jsonb_build_object('s28dOperationalPilot',true,'s28dBaseline',baseline,
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER',
      'auditOrigin','S28D_AGENT_OPERATOR_AUTHORIZED_API','evidenceVersion',c.fingerprint,'connectorId',c.id,
      'policyRevision',v,'attempts',1,'priority','P2','maximumProviderCalls',0,'maximumUsd',0)) where id=j.id;
  -- Persist a real queued job with its agent OFF; it must remain blocked until released.
  perform public.qa_s28_toggle_flight_control(v,p.actor_id,'agent','BRAND_CONNECTOR',false);
end $$;
commit;
select j.id,j.status,public.qa_s28_flight_job_blocks(array[j.id]) as block from public.agent_jobs j where input->>'s28dOperationalPilot'='true';
