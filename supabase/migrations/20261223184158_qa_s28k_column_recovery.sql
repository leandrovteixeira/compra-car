do $patch$
declare src text:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$ -- An operator-enabled brand gets one natural initial read. No schedule/policy mutation.$old$)=0 then raise exception 'DRIFT qa_s28g_reconcile(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$ -- An operator-enabled brand gets one natural initial read. No schedule/policy mutation.$old$,$new$ -- One recovery read per connector revision for incomplete column captures.
 if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')
 and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true' then
  for connector in select t.brand,c.id,c.fingerprint from public.brand_connector_targets t
   join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
   where t.enabled and t.market='BR'
   and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR' and j.brand=t.brand
    and (j.created_at>now()-interval '5 minutes' or j.input#>>'{s28Planner,columnRecovery}'=c.fingerprint))
   and exists(select from jsonb_array_elements(c.source_entries) entry
    cross join lateral (select * from public.agent_source_snapshots ss where ss.brand=t.brand and ss.market=t.market
      and ss.source_url=entry->>'url' order by observed_at desc,id desc limit 1) s
    cross join lateral jsonb_array_elements(s.semantic_document->'vehicles') v
    join public.products pr on upper(pr.model)=upper(v->>'model') and upper(pr.version)=upper(v->>'version')
    where entry->>'type'='MODEL_PAGE' and s.http_status=200 and pr.brand=t.brand and pr.is_active
     and pr.mmv_id is not null and v->>'locator' like 'price-heading:%' and not (v ? 'rows')
     and not exists(select from public.product_specs ps where ps.product_id=pr.id))
   order by t.brand limit 1 loop
    created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
    update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
     'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
     'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'columnRecovery',connector.fingerprint))
    where id=created.id;
  end loop;
 end if;
 -- An operator-enabled brand gets one natural initial read. No schedule/policy mutation.$new$);
 execute src;
end $patch$;
