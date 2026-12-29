-- Generic alias aggregation prevents scalar-subquery failures without expanding domain authorization.
CREATE OR REPLACE FUNCTION public.qa_commercial_source_context(p_job uuid, p_claimed timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs;p public.qa_execution_policy_revisions;rid uuid;domains jsonb;entries jsonb;seeds jsonb;targets jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed for update;
 if not public.qa_commercial_source_allowed(p,j) then raise exception 'COMMERCIAL_SCOPE_DENIED';end if;
 select jsonb_agg(distinct to_jsonb(d)) into domains from public.brand_connectors bc
 join public.brand_connector_targets t on t.id=bc.target_id cross join lateral unnest(bc.allowed_domains) d
 where bc.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(j.brand);
 select jsonb_agg(e) into entries from public.brand_connectors bc
 join public.brand_connector_targets t on t.id=bc.target_id cross join lateral jsonb_array_elements(bc.source_entries) e
 where bc.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(j.brand);
 if domains is null or entries is null then raise exception 'NO_VERIFIED_COMMERCIAL_CONNECTOR';end if;
 rid:=(j.input->>'commercialRunId')::uuid;
 if rid is null then
  rid:=gen_random_uuid();
  insert into public.agent_runs(id,agent_type,status,market,brand,provider,started_at,input,summary,created_by,schema_version)
  values(rid,'PRICE_INTELLIGENCE','RUNNING','BR',j.brand,'commercial-source',clock_timestamp(),
   jsonb_build_object('jobId',j.id,'policyRevision',p.version,'maximumProviderCalls',0,'maximumUsd',0),
   '{}',j.created_by,'COMMERCIAL_SOURCE_V1');
  update public.agent_jobs set input=input||jsonb_build_object('commercialRunId',rid),updated_at=now() where id=j.id;
 end if;
 select jsonb_agg(jsonb_build_object('url',e->>'url','category',e->>'type')) into seeds from (
  select e from (select distinct on(e->>'url') e from jsonb_array_elements(entries) e
   order by e->>'url',(e->>'priority')::int) deduped
  where e->>'type' in ('MODEL_INDEX','MODEL_PAGE','PRICE_LIST','MEDIA_CENTER','CONFIGURATOR')
  order by case e->>'type' when 'MODEL_INDEX' then 0 when 'MODEL_PAGE' then 1 else 2 end,(e->>'priority')::int limit 4) q;
 seeds:=coalesce(seeds,'[]')||coalesce((select jsonb_agg(jsonb_build_object('url',known.source_url,
  'category',known.semantic_document#>>'{commercial,category}')) from (
   select distinct on(s.source_url) s.source_url,s.semantic_document from public.agent_source_snapshots s
   where s.market='BR' and s.brand=j.brand and s.observed_at>now()-interval '7 days'
    and s.semantic_document#>>'{commercial,revision}'='COMMERCIAL_SOURCE_V1'
    and public.qa_commercial_url_allowed(j.brand,s.source_url)
    and not exists(select from jsonb_array_elements(seeds) seed where seed->>'url'=s.source_url)
    and exists(select from public.qa_commercial_evidence ce where ce.snapshot_id=s.id and ce.evidence->>'kind' in('MSRP','PROMOTIONAL'))
   order by s.source_url,s.observed_at desc limit 3) known),'[]');
 select coalesce(jsonb_agg(jsonb_build_object('productId',pr.id::text,'mmvId',pr.mmv_id,'brand',pr.brand,
  'model',pr.model,'version',pr.version,'modelYear',pr.model_year,'aliases',coalesce((
   select jsonb_agg(observed_label) from public.price_identity_reconciliation_cache a
   where a.product_id=pr.id and a.confidence>=.8),'[]'))),'[]') into targets
 from public.products pr join public.catalog_mmvs m on m.id=pr.mmv_id and m.status='ACTIVE'
 where pr.is_active and public.qa_s28f_key(pr.brand)=public.qa_s28f_key(j.brand);
 return jsonb_build_object('runId',rid,'brand',j.brand,'domains',domains,'seeds',seeds,'targets',targets);
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_paid_plan(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b text;j public.agent_jobs;fingerprint text;begin
 update public.agent_jobs set status='CANCELLED',completed_at=now(),updated_at=now(),error='{"code":"STALE_COMMERCIAL_POLICY"}'
  where status='QUEUED' and input->>'provider'='commercial-source' and input->>'revision' is distinct from p.version::text;
 if p.paused or p.mode<>'SUPERVISED' or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  if public.qa_s28_brand_policy_reason(p,b,'PRICE_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  fingerprint:=md5(jsonb_build_array('COMMERCIAL_SOURCE_V1',b,
   (select case when count(*)=1 then min(c.fingerprint) else md5(string_agg(c.fingerprint,':' order by c.id)) end from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where c.status='ACTIVE' and t.market='BR' and public.qa_s28f_key(t.brand)=b),
   (select jsonb_agg(jsonb_build_array(id,mmv_id,model_year,version) order by id) from public.products
    where is_active and public.qa_s28f_key(brand)=b),
   (select max(confirmed_at) from public.agent_source_change_events ev where ev.market='BR'
    and public.qa_s28f_key(ev.brand)=b and ev.confirmation_status='CONFIRMED'
    and ev.semantic_state in ('RELEVANT','UNKNOWN') and ev.handoff_status is distinct from 'DISCARDED'))::text);
  if exists(select from public.agent_jobs prior where prior.input->>'provider'='commercial-source' and prior.brand=b
   and (prior.status in ('RUNNING','QUEUED') or
    (prior.status<>'FAILED' and prior.input#>>'{sourceMonitorReceipt,outcome}' is distinct from 'EXTRACTION_FAILED'
      and prior.input->>'evidenceVersion'=fingerprint and prior.created_at>now()-interval '6 hours')
    or ((prior.status='FAILED' or prior.input#>>'{sourceMonitorReceipt,outcome}'='EXTRACTION_FAILED')
      and prior.input->>'reviewStorageRevision'='EXCERPT_1000_V1' and prior.created_at>now()-interval '1 hour'))) then continue;end if;
  j.id:=gen_random_uuid();j.job_type:='SOURCE_MONITOR';j.market:='BR';j.brand:=b;j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','commercial-source','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
    'evidenceVersion',fingerprint,'reviewStorageRevision','EXCERPT_1000_V1','retryOfJob',
    (select prior.id from public.agent_jobs prior where prior.brand=b and prior.input->>'provider'='commercial-source'
      and prior.status='FAILED' and prior.input->>'evidenceVersion'=fingerprint order by prior.created_at desc limit 1),'origin','PRICE_ADAPTIVE_SOURCE_RECOVERY');
  if not public.qa_commercial_source_allowed(p,j) then continue;end if;
  insert into public.agent_jobs(id,job_type,market,brand,created_by,input)
  values(j.id,j.job_type,j.market,j.brand,j.created_by,j.input);return;
 end loop;
 perform public.qa_commercial_previous_qa_s28_paid_plan(p);
end $function$;

-- Source Monitor is transport; Price owns the schedule for this provider.
do $$ declare ddl text;begin
 select pg_get_functiondef('public.qa_s28e_open(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure) into ddl;
 execute replace(ddl,'FUNCTION public.qa_s28e_open(','FUNCTION public.qa_commercial_previous_qa_s28e_open(');
end $$;
revoke all on function public.qa_commercial_previous_qa_s28e_open(public.qa_execution_policy_revisions,public.agent_jobs) from public,anon,authenticated;
grant execute on function public.qa_commercial_previous_qa_s28e_open(public.qa_execution_policy_revisions,public.agent_jobs) to service_role;
create or replace function public.qa_s28e_open(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select case when j.job_type='SOURCE_MONITOR' and j.input->>'provider'='commercial-source' then
 coalesce(p.profiles#>>'{agentSchedules,PRICE_INTELLIGENCE,autoRun}'='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent='PRICE_INTELLIGENCE'
  and w.brand=public.qa_s28f_key(j.brand) and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 else public.qa_commercial_previous_qa_s28e_open(p,j) end
$$;
