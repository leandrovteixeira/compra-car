-- QA rollback. Preserve all jobs, findings and audit history.
begin;
CREATE OR REPLACE FUNCTION public.qa_s28k_dependencies(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 x record; m public.catalog_mmvs; c public.agent_fipe_model_year_candidates;
 j public.agent_jobs; rid uuid; fid uuid; yid uuid; pid bigint; result jsonb; k text; node text;
begin
 if p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS')
 or not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0))
 or public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
 or exists(select from public.agent_jobs where status='RUNNING')
 or exists(select from public.watcher_schedule_jobs where status='RUNNING')
 or not exists(select from public.profiles where id=p.actor_id and status='active' and lower(role::text) in ('admin','master'))
 then return; end if;
 for x in select * from public.qa_s28k_fipe_years() q
 where public.qa_s28_brand_policy_reason(p,q.brand,'PRODUCT_YEAR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 order by q.event_key nulls last,q.yr desc,q.candidate loop
  begin
   j.job_type:='PRODUCT_YEAR'; j.brand:=x.brand;
   k:=md5(jsonb_build_array('FIPE_MY',x.candidate,x.history_id)::text);
   if not public.qa_s28e_open(p,j) or exists(select from public.agent_jobs a where a.market='BR'
     and a.job_type='PRODUCT_YEAR' and coalesce(a.input->>'mmvId',a.input#>>'{s28Planner,target,mmvId}')=x.mid::text
     and (a.status in ('QUEUED','RUNNING') or a.input#>>'{s28Planner,scopeKey}'=k
      or (a.status='FAILED' and a.completed_at+interval '1 millisecond'*
        coalesce((p.profiles#>>'{brandPlanner,limitsByStage,PRODUCT_YEAR,retryDelayMs}')::int,60000)>now())))
   then continue;end if;
   perform 1 from public.qa_budget_policy where singleton for update nowait;
   if p.version is distinct from (select max(version) from public.qa_execution_policy_revisions) then return;end if;
   select * into strict m from public.catalog_mmvs where id=x.mid for update nowait;
   select * into strict c from public.agent_fipe_model_year_candidates where id=x.candidate for update nowait;
   perform 1 from public.catalog_mmv_fipe_mappings where mmv_id=m.id for share nowait;
   perform 1 from public.agent_fipe_valuation_history where id=x.history_id for share nowait;
   node:='my:mmv:'||m.id;
   perform 1 from public.agent_dependency_nodes where node_key=node for update nowait;
   if not exists(select from public.qa_s28k_fipe_years() where candidate=c.id and history_id=x.history_id)
   then continue;end if;
   -- Revalidate under the MMV lock, including historical and unlinked identities.
   if x.yr<=public.qa_s28l_catalog_max(m.id) then continue;end if;
   if exists(select from public.products pr where pr.model_year=x.yr and (pr.mmv_id=m.id or
     (public.qa_s28f_key(pr.brand)=public.qa_s28f_key(m.brand) and upper(pr.model)=upper(m.model)
      and upper(pr.version)=upper(m.official_version_label)))) then continue;end if;
   insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
   values('PRODUCT_YEAR','QUEUED','BR',m.brand,jsonb_build_object('provider','fipe-reference',
    'mmvId',m.id,'modelYear',x.yr,'candidateId',c.id,'historyId',x.history_id,'dependencyEvent',x.event_key,
    'fipeCode',c.fipe_code,'referenceYear',c.reference_year,'referenceMonth',c.reference_month,'source',c.source_url,
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason','FIPE_EXACT_MY',
     'scopeKey',k,'evidenceVersion',k,'policyRevision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
     'target',jsonb_build_object('mmvId',m.id,'modelYear',x.yr,'model',m.model,'version',m.official_version_label))),
     p.actor_id) returning * into j;
   update public.agent_jobs set status='RUNNING',claimed_at=now() where id=j.id;
   rid:=gen_random_uuid(); fid:=gen_random_uuid();
   insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
    started_at,completed_at,input,summary,created_by)
   values(rid,j.job_type,'COMPLETED','BR',m.brand,'fipe-reference','FIPE_EXACT_MY','28K.1',
    now(),now(),j.input||jsonb_build_object('jobId',j.id),'{}',p.actor_id);
   insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,requires_review,subject,payload)
   values(fid,rid,'NEW_PRODUCT_YEAR',encode(sha256(convert_to(k,'UTF8')),'hex'),m.id::text,
    'Ano-modelo comprovado pela FIPE',false,j.input#>'{s28Planner,target}',j.input);
   insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
    select gen_random_uuid(),fid,'FIPE',source_url,fipe_model_label||' MY '||model_year,
     encode(sha256(convert_to(k,'UTF8')),'hex'),j.input,fetched_at from public.agent_fipe_valuation_history where id=x.history_id;
   insert into public.catalog_mmv_model_years(mmv_id,model_year,status,source_finding_id,last_confirmed_finding_id)
    values(m.id,x.yr,'ACTIVE',fid,fid) returning id into yid;
   insert into public.products(brand,model,version,model_year,is_active,is_public,mmv_id)
    values(m.brand,m.model,m.official_version_label,x.yr,true,false,m.id) returning id into pid;
   update public.agent_fipe_model_year_candidates set decision='ACCEPT',reviewed_at=now()
    where id=c.id and decision='PENDING' and reviewed_by is null;
   if not found then raise exception 'STALE_FIPE_MY'; end if;

   result:=jsonb_build_object('mmvId',m.id,'canonicalId',yid,'findingId',fid,'modelYear',x.yr,'productId',pid,
     'humanDecision',false,'jobId',j.id,'runId',rid,'dependencyEvent',x.event_key,'candidateId',c.id,
     'aiCalls',0,'totalTokens',0,'estimatedCostUsd',0,'method','FIPE_EXACT_MY');
   update public.agent_runs set summary=result where id=rid;
   insert into public.agent_dependency_nodes(node_key,entity_kind,entity_ref,state)
    values(node,'MODEL_YEAR',m.id::text,'APPLIED') on conflict(node_key)
    do update set state='APPLIED',updated_at=now(),revision=agent_dependency_nodes.revision+1;
   insert into public.agent_dependency_events(event_key,node_key,event_type,payload)
    values('fipe-my:'||c.id,node,'CANONICAL_APPLIED',result);
   update public.agent_jobs set input=jsonb_set(input,'{automaticCanonicalReceipt}',result) where id=j.id;
   perform public.complete_agent_job(j.id,rid);
   return;
  exception when lock_not_available or deadlock_detected then continue;
  when integrity_constraint_violation then
   -- Preserve the event and continue polling unrelated work.
   raise warning 'FIPE_MY_CONSTRAINT candidate=% state=%',x.candidate,sqlstate;
  end;
 end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28k_fipe_years()
 RETURNS TABLE(candidate uuid, mid uuid, yr integer, brand text, event_key text, history_id bigint)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select c.id,m.id,c.model_year::int,m.brand,e.event_key,h.id
 from public.agent_fipe_model_year_candidates c
 join public.catalog_mmvs m on m.id=c.mmv_id and m.market='BR' and m.status='ACTIVE'
 join public.catalog_mmv_fipe_mappings a on a.mmv_id=c.mmv_id and a.fipe_code=c.fipe_code and a.status='CONFIRMED'
 join public.agent_fipe_valuation_history h on h.fipe_code=c.fipe_code and h.model_year=c.model_year
  and h.reference_year=c.reference_year and h.reference_month=c.reference_month
  and h.source_url=c.source_url and h.valuation_brl=c.valuation_brl and h.valuation_brl>0
 left join public.agent_dependency_nodes n on n.node_key='my:mmv:'||m.id
 left join lateral (
  select ev.event_key from public.agent_dependency_events ev
  where ev.node_key=n.node_key and ev.event_type='DEPENDENCY_READY'
    and ev.payload->>'mmvId'=m.id::text and ev.payload->>'fipeCode'=a.fipe_code
  order by ev.created_at desc,ev.id limit 1
 ) e on true
 where c.decision='PENDING' and c.reviewed_by is null and c.reviewed_at is null
 and (n.node_key is null or (n.state in ('READY','APPLIED') and e.event_key is not null))
 and public.qa_s28l_fipe_year_allowed(m.id,c.model_year)
 and c.model_year between 2001 and least(2100,c.reference_year+1) and c.reference_month between 1 and 12
 and h.source_url like 'https://%' and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
 and nullif(trim(m.official_version_label),'') is not null
 and upper(trim(h.fipe_model_label))=upper(trim(a.fipe_model_label))
 and (regexp_replace(upper(trim(a.fipe_model_label)),'[[:space:]]+',' ','g')=
     regexp_replace(upper(trim(m.model)||' '||trim(m.official_version_label)),'[[:space:]]+',' ','g') or
   (h.source_provider='parallelum-v2' and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2'||
      (public.qa_s28l_fipe_monitor(m.id)->>'path')||'/'||c.model_year||'-[0-9]+$')
    and a.fipe_code=public.qa_s28l_fipe_monitor(m.id)->>'code'))
 and not public.qa_s28g_niro_variant_conflict(m.id,a.fipe_code)
 and not exists(select from public.catalog_mmv_fipe_mappings other where other.status='CONFIRMED'
   and ((other.mmv_id=m.id and other.fipe_code<>a.fipe_code) or (other.fipe_code=a.fipe_code and other.mmv_id<>m.id)))
 and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year=c.model_year)
 and not exists(select from public.agent_findings f where f.finding_type='NEW_PRODUCT_YEAR'
   and coalesce(f.proposal->>'mmvId',f.subject->>'mmvId')=m.id::text
   and coalesce(f.proposal->>'modelYear',f.subject->>'modelYear')=c.model_year::text and f.requires_review)
 and public.qa_s28b_fipe_proposal(m.id)->>'reviewBlocked'='false'
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28l_fipe_monitor(mid uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('brand',m.brand,'code',a.fipe_code,'label',a.fipe_model_label,
  'path',min(substring(h.source_url from '(/cars/brands/[0-9]+/models/[0-9]+/years)/')),
  'latest',public.qa_s28l_catalog_max(m.id))
 from public.catalog_mmvs m join public.catalog_mmv_fipe_mappings a on a.mmv_id=m.id and a.status='CONFIRMED'
 join public.agent_fipe_valuation_history h on h.fipe_code=a.fipe_code
 join public.catalog_mmv_model_years y on y.mmv_id=m.id and y.model_year=h.model_year
 where m.id=mid and m.market='BR' and m.status='ACTIVE'
  and h.source_provider='parallelum-v2' and h.valuation_brl>0
  and h.source_url ~ ('^https://fipe[.]parallelum[.]com[.]br/api/v2/cars/brands/[0-9]+/models/[0-9]+/years/'||h.model_year||'-[0-9]+$')
  and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
  and public.qa_s28l_identity_key(h.fipe_model_label)=public.qa_s28l_identity_key(a.fipe_model_label)
  and not public.qa_s28g_niro_variant_conflict(m.id,a.fipe_code)
  and not exists(select from public.catalog_mmv_fipe_mappings other where other.status='CONFIRMED'
   and ((other.mmv_id=m.id and other.fipe_code<>a.fipe_code) or (other.fipe_code=a.fipe_code and other.mmv_id<>m.id)))
  and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id=m.id and c.decision in ('PENDING','DEFER'))
 group by m.id,m.brand,a.fipe_code,a.fipe_model_label
 having count(distinct split_part(h.source_url,'/years/',1))=1
$function$;

CREATE OR REPLACE FUNCTION public.claim_next_agent_job()
 RETURNS SETOF agent_jobs
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare replan_revision text; replan_stage text; replan_state text; replan_context text; checkpoint text; job_id uuid; p public.qa_execution_policy_revisions; review_job public.agent_jobs;
  m record; plan_stage text; scope jsonb; proposal jsonb; dispatch jsonb; connector record; monitor public.agent_jobs; handoff record;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') then
    perform public.qa_s28e_tick(p);
    if exists(select from public.qa_s28e_windows where agent='WATCHER' and scanned_at=now()) then
      perform public.watcher_enqueue_schedule_job('motor1-br-pilot',last_at)
        from (select distinct last_at from public.qa_s28e_windows where agent='WATCHER' and scanned_at=now()) slots;
    end if;
  end if;
  if (p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS')) and not public.qa_s28_fipe_batch_open(p)
    and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  perform public.qa_s28g_reconcile(p);
  -- A running job owns the single slot. Its completion wakes the next pass.
  if exists(select from public.agent_jobs where status='RUNNING') then return;end if;
  if exists(select from public.watcher_schedule_jobs where status='RUNNING') then return;end if;
  if not p.paused and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then
    perform public.qa_canonical_identity_tick(p);
    perform public.qa_legacy_mmv_tick(p);
    perform public.qa_canonical_cached_gaps(p);
    checkpoint:=public.qa_s28e_checkpoint(p);
    if exists(select from public.qa_s28e_windows where planner_checkpoint=checkpoint)
      and not exists(select from public.agent_jobs j where j.status='QUEUED' and public.qa_s28e_open(p,j))
      and not public.qa_legacy_mmv_dependencies_due(p) then return; end if;
    perform public.qa_s28k_dependencies(p);
    perform public.qa_s28h_hour(p);
  end if;
  -- Bound selection BEFORE evaluating complex fingerprints. Metadata is not an input revision.
  replan_revision:=public.qa_s28l_replan_revision(p);
  for review_job in
    select j.* from public.agent_jobs j
    where j.job_type in ('PRODUCT_YEAR','FIPE_DISCOVERY') and j.status='COMPLETED'
      and j.run_id is not null and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and j.input->>'mmvId' is not null
      and p.profiles#>>array['brandControls',upper(btrim(j.brand)),'enabled']='true'
      and j.input#>>'{s28Planner,replanInputRevision}' is distinct from replan_revision
      and coalesce((j.input#>>'{s28Planner,replanRetryAt}')::timestamptz,'-infinity'::timestamptz)<=now()
    order by coalesce((j.input#>>'{s28Planner,replanCheckedAt}')::timestamptz,j.created_at),j.id
    limit 1 for update of j skip locked
  loop
    begin
      checkpoint:=null;
      replan_stage:='REPLAN_FINGERPRINT';
      checkpoint:=public.qa_s28b_replan_fingerprint(review_job);
      if review_job.input#>>'{s28Planner,replanCheckpoint}' is distinct from checkpoint then
        replan_stage:='REPLAN_REASSESS';
        perform public.qa_s28b_reassess_completed_job(review_job.id);
      end if;
      update public.agent_jobs set input=jsonb_set(input,'{s28Planner}',
        ((input->'s28Planner') - 'reviewReplanError' - 'replanRetryAt') ||
        jsonb_build_object('replanCheckpoint',checkpoint,'replanInputRevision',replan_revision,
          'replanCheckedAt',now(),'replanHistory',coalesce(input#>'{s28Planner,replanHistory}','[]'::jsonb) ||
          case when input#>'{s28Planner,reviewReplanError}' is not null then
            jsonb_build_array((input#>'{s28Planner,reviewReplanError}')||jsonb_build_object('resolvedAt',now()))
            else '[]'::jsonb end)),updated_at=now() where id=review_job.id;
    exception when query_canceled or others then
      get stacked diagnostics replan_state=returned_sqlstate,replan_context=pg_exception_context;
      -- Keep the last successful checkpoint; failed work remains retryable and moves behind peers.
      update public.agent_jobs set input=jsonb_set(input,'{s28Planner}',
        (input->'s28Planner')||jsonb_build_object('replanCheckedAt',now(),'replanRetryAt',now()+interval '1 minute',
          'reviewReplanError',jsonb_build_object('code',replan_state,'stage',replan_stage,
            'checkpoint',checkpoint,'at',now()))),updated_at=now() where id=review_job.id;
      raise log 'QA_PLANNER_STAGE_FAILED sqlstate=% stage=% job=%',replan_state,replan_stage,review_job.id;
    end;
  end loop;
  -- Do not reuse the per-job fingerprint as the whole-planner checkpoint.
  checkpoint:=public.qa_s28e_checkpoint(p);
  -- Changes to the connector or the scheduled Brand refresh authorize an official read.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs where status='RUNNING') then
    if public.qa_s28_brand_policy_reason(p,'Ford','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and not exists(select from public.agent_jobs j where j.input->>'fordConfigurator'='true'
        and (j.status in ('QUEUED','RUNNING') or j.created_at>=coalesce((select w.last_at from public.qa_s28e_windows w
          where w.agent='BRAND_CONNECTOR' and w.brand='FORD' and w.scanned_at is not null),'-infinity'::timestamptz))) then
      select ar.id into handoff from public.agent_runs ar
        where ar.agent_type='BRAND_CONNECTOR' and ar.brand='Ford' and ar.market='BR' and ar.status='COMPLETED'
          and ar.input->>'classificationRevision' is null and exists(select from public.agent_findings f where f.run_id=ar.id
            and f.finding_type in ('NEW_BRAND_CONNECTOR','CONNECTOR_DRIFT','CONNECTOR_HEALTHY'))
        order by ar.completed_at desc limit 1;
      if found then
        insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
        values('BRAND_CONNECTOR','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
          'brandIdentitySourceRunId',handoff.id,'fordConfigurator',true,'s28Planner',jsonb_build_object(
          'origin','S28B_BRAND_PLANNER','priority','P1','policyRevision',p.version,
          'reason','FORD_CONFIGURATOR','maximumProviderCalls',0,'maximumUsd',0)));
      end if;
    end if;
    perform public.qa_s28e_ford_price(p);
    perform public.qa_s28e_verified_specs(p);
  end if;
  -- Official classified evidence uses the same queue, switches and Worker poll.
  -- No connector activation or per-URL human approval is required within an already approved official origin.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs a where a.status='RUNNING' or
      (a.status='QUEUED' and public.qa_s28_job_start_allowed(p,a) and (public.qa_s28e_open(p,a) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    select r.id,r.input->>'classificationFingerprint' as evidence,'MMV_DISCOVERY'::text as kind
      into handoff from public.agent_runs r
      where r.agent_type='BRAND_CONNECTOR' and r.status='COMPLETED' and r.brand='Ford' and r.market='BR'
        and r.input->>'classificationRevision'='FORD_LITERAL_IDENTITY_V1'
        and public.qa_s28_brand_policy_reason(p,r.brand,'MMV_DISCOVERY',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY')
        and not exists(select from public.agent_jobs prior where prior.job_type='MMV_DISCOVERY'
          and prior.input->>'provider'='classified-sources'
          and prior.input#>>'{s28Planner,evidenceVersion}'=r.input->>'classificationFingerprint')
      order by r.completed_at desc,r.id limit 1;
    if found then
      insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
      values('MMV_DISCOVERY','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
        'classifiedBrandRunId',handoff.id,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
          'reason','OFFICIAL_CLASSIFIED_BRAND_HANDOFF','evidenceVersion',handoff.evidence,
          'policyRevision',p.version,'priority','P1','maximumProviderCalls',0,'maximumUsd',0)));
    elsif public.qa_s28_brand_policy_reason(p,'Ford','BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
      and public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR') then
      select r.id into handoff from public.agent_runs r
      where r.agent_type='BRAND_CONNECTOR' and r.status='COMPLETED' and r.brand='Ford' and r.market='BR'
        and case when r.summary->>'productPagesVerified' ~ '^[0-9]{1,6}$' then (r.summary->>'productPagesVerified')::integer>0 else false end
        and r.input->>'classificationRevision' is null
        and not exists(select from public.agent_jobs prior where prior.job_type='BRAND_CONNECTOR'
          and prior.input->>'brandIdentitySourceRunId'=r.id::text and prior.input->>'provider'='classified-sources')
      order by r.completed_at desc,r.id limit 1;
      if found then
        insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
        values('BRAND_CONNECTOR','QUEUED','BR','Ford',p.actor_id,jsonb_build_object('provider','classified-sources',
          'brandIdentitySourceRunId',handoff.id,'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER',
            'reason','CLASSIFY_EXISTING_OFFICIAL_SOURCES','policyRevision',p.version,'priority','P1',
            'maximumProviderCalls',0,'maximumUsd',0)));
      end if;
    end if;
  end if;
  perform public.qa_legacy_mmv_dependencies(p);

  -- Incremental deterministic Brand work uses the existing SOURCE_MONITOR transport.
  if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
    and not exists(select from public.agent_jobs candidate_job where candidate_job.status='RUNNING' or (candidate_job.status='QUEUED' and public.qa_s28_job_start_allowed(p,candidate_job) and (public.qa_s28e_open(p,candidate_job) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false)))) then
    select t.brand,c.id,c.fingerprint into connector
      from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
      where c.status='ACTIVE' and t.market='BR'
        and exists(select from public.qa_s28e_windows w where w.agent='BRAND_CONNECTOR'
          and w.brand=upper(btrim(t.brand)) and now()<w.scanned_at+interval '1 hour' and w.scanned_at is not null
          and not exists(select from public.agent_jobs done where done.job_type='SOURCE_MONITOR'
            and upper(done.brand)=w.brand and done.created_at>=w.last_at))
        and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
        and not exists(select from public.agent_jobs j where j.job_type='SOURCE_MONITOR'
          and upper(btrim(j.brand))=upper(btrim(t.brand))
          and (j.status in ('RUNNING','QUEUED') or (j.created_at>now()-interval '6 hours'
            and j.input#>>'{s28Planner,evidenceVersion}'=c.fingerprint)))
      order by t.brand,c.id limit 1;
    if found then
      monitor:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
      update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
        'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER',
        'evidenceVersion',connector.fingerprint,'policyRevision',p.version,'attempts',1,'priority','P2',
        'connectorId',connector.id)) where id=monitor.id;
    end if;
  end if;

  perform public.qa_s28f_plan(p);
  if checkpoint is not null and not exists(select from public.agent_jobs where updated_at>=now()) then
    update public.qa_s28e_windows set planner_checkpoint=checkpoint where planner_checkpoint is distinct from checkpoint;
  end if;
  if not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' and not exists(select from public.agent_jobs where status='QUEUED')
  then return; end if;
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.profiles#>>'{priceBatch,status}'='OPEN' then
    perform public.qa_s28_advance_price_batch(p);
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN' then return; end if;
  end if;
  if public.qa_s28_fipe_batch_open(p) then
    if not public.qa_s28_fipe_batch_ready(p) or exists(select from public.agent_jobs where status='RUNNING')
    then return; end if;
    perform public.qa_s28_advance_fipe_batch(p);
    select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
    if not public.qa_s28_fipe_batch_ready(p) then return; end if;
  end if;
  select j.id into job_id from public.agent_jobs j
  where j.status='QUEUED' and public.qa_s28_job_start_allowed(p,j) and (public.qa_s28e_open(p,j) or public.qa_s28_fipe_batch_open(p) or coalesce(p.profiles#>>'{priceBatch,status}'='OPEN',false))
  order by case j.input#>>'{s28Planner,priority}' when 'P0' then 0 when 'P1' then 1 when 'P2' then 2 else 3 end,j.created_at,j.id for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.agent_jobs set status='RUNNING',claimed_at=now(),updated_at=now()
    where id=job_id and status='QUEUED' returning *;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_job_start_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when j.input->>'provider' in ('official-panel','fipe-reference','legacy-product-reconciliation') then coalesce(
   current_user=pg_get_userbyid((select proowner from pg_proc where oid='public.claim_next_agent_job()'::regprocedure))
   and j.market='BR' and ((j.input->>'provider'='official-panel' and j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'))
    or (j.input->>'provider'='legacy-product-reconciliation' and j.job_type in('MMV_DISCOVERY','PRODUCT_YEAR')
      and exists(select from public.products lp where lp.id::text=j.input->>'productId' and lp.is_active
       and lp.mmv_id is null and lp.brand=j.brand)
      and exists(select from public.qa_budget_policy where singleton and enabled)
      and exists(select from public.qa_s28e_windows w where w.agent='MMV_DISCOVERY'
       and w.brand=public.qa_s28f_key(j.brand) and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour'))
    or (j.input->>'provider'='fipe-reference' and j.job_type='PRODUCT_YEAR'
      and exists(select from public.qa_s28k_fipe_years() q where q.mid::text=j.input->>'mmvId' and q.brand=j.brand
       and q.candidate::text=j.input->>'candidateId' and q.yr::text=j.input->>'modelYear'
       and q.history_id::text=j.input->>'historyId')))
   and j.created_by=p.actor_id and j.input#>>'{s28Planner,policyRevision}'=p.version::text
   and j.input#>>'{s28Planner,maximumProviderCalls}'='0' and j.input#>>'{s28Planner,maximumUsd}'='0'
   and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and public.qa_s28e_open(p,j) and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
   and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
   and not exists(select from public.agent_jobs where status='RUNNING')
   and not exists(select from public.watcher_schedule_jobs where status='RUNNING'),false)
 when j.input->>'provider'='semantic-evidence' then public.qa_s28g_job_allowed(p,j)
 else public.qa_s28g_previous_job_start_allowed(p,j) end
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28b_can_start_fipe(p_job uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.agent_jobs j
    cross join lateral public.qa_s28b_fipe_proposal((j.input->>'mmvId')::uuid) evidence
    cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) p
    where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.status='RUNNING'
      and j.market='BR' and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER'
      and public.qa_s28_job_start_allowed(p,j)
      and ((p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused) or public.qa_s28_fipe_pilot_current(p) or public.qa_s28_fipe_batch_ready(p))
      and (not public.qa_s28_fipe_pilot_current(p) or public.qa_s28_fipe_batch_ready(p) or j.input#>>'{s28Planner,policyRevision}'=p.version::text)
      and evidence->>'brand'=j.brand
      and evidence->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}'
      and nullif(btrim(evidence#>>'{target,model}'),'') is not null
      and nullif(btrim(evidence#>>'{target,version}'),'') is not null
      and evidence->>'eligibility'='ELIGIBLE' and evidence->>'reviewBlocked'='false'
  );
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(p.profiles#>>array['agentSchedules',a,'autoRun']='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent=a and w.brand=public.qa_s28f_key(j.brand)
    and w.scanned_at is not null and now()<w.scanned_at+interval '1 hour')
 from (select case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end a) s
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28g_job_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(j.market='BR' and j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY')
 and j.input->>'provider'='semantic-evidence' and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
 and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 and public.qa_s28_agent_enabled(p.profiles,j.job_type) and public.qa_s28e_open(p,j)
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_spend_reservations where job_id=j.id)
 and not exists(select from public.agent_jobs x where x.status='RUNNING' and x.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING')
 and case when j.input#>>'{s28Planner,reason}'='FLIGHT_BRAND_HANDOFF' then
  j.job_type='MMV_DISCOVERY' and public.qa_s28j_parent(j.input->>'sourceBrandJobId',j.brand,j.input#>>'{s28Planner,evidenceVersion}') is not null
 else exists(select from public.agent_source_change_events e
 join public.agent_source_snapshots s on s.id=e.current_snapshot_id and s.market=e.market and s.brand=e.brand and s.source_url=e.source_url
 join public.brand_connector_targets t on upper(btrim(t.brand))=upper(btrim(e.brand)) and t.market=e.market and t.enabled
 join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
 where e.id::text=j.input->>'sourceEventId' and e.market=j.market and upper(btrim(e.brand))=upper(btrim(j.brand))
 and e.confirmation_status='CONFIRMED' and e.semantic_state='RELEVANT'
 and s.semantic_document->>'revision'='28G.1' and jsonb_array_length(s.semantic_document->'vehicles')>0
 and s.semantic_document->>'fingerprint'=j.input#>>'{s28Planner,evidenceVersion}'
 and exists(select from jsonb_array_elements(c.source_entries) entry where entry->>'url'=e.source_url)
 and case j.job_type when 'BRAND_CONNECTOR' then (e.handoff_job_id=j.id or (j.status='QUEUED' and e.handoff_job_id is null))
 else exists(select from public.agent_jobs parent join public.agent_runs r on r.id=parent.run_id
  where parent.id::text=j.input->>'sourceBrandJobId' and parent.id=e.handoff_job_id and parent.status='COMPLETED'
   and parent.job_type='BRAND_CONNECTOR' and parent.market=j.market and parent.brand=j.brand
   and parent.input->>'provider'='semantic-evidence' and r.status='COMPLETED'
   and r.input->>'evidenceVersion'=j.input#>>'{s28Planner,evidenceVersion}' and r.summary->>'aiCalls'='0') end) end,false)
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28g_reconcile(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare e record; parent record; existing public.agent_jobs; created public.agent_jobs; connector record; block text;
begin

 if not exists(select from public.agent_jobs where status='RUNNING') then
  for existing in select j.* from public.agent_jobs j where j.job_type='FIPE_DISCOVERY' and j.status='FAILED'
   and j.market='BR' and j.error->>'code'='AGENT_JOB_EXECUTION_FAILED' and j.run_id is null
   and j.input#>>'{s28Planner,origin}'='S28B_BRAND_PLANNER' and j.input#>>'{s28Planner,attempts}'='1'
   and not (j.input->'s28Planner' ? 'preflightRecovery')
   and not exists(select from public.agent_spend_reservations where job_id=j.id)
   and ((j.created_at between '2026-12-23 18:46:00+00' and '2026-12-23 18:47:20+00'
     and j.input#>>'{s28Planner,policyRevision}'=p.version::text
     and j.completed_at<=now()-interval '1 millisecond'*coalesce((p.profiles#>>'{brandPlanner,limitsByStage,FIPE_DISCOVERY,retryDelayMs}')::bigint,60000)
     and not exists(select from public.agent_jobs other where other.job_type=j.job_type
      and other.input->>'mmvId'=j.input->>'mmvId' and (other.status in ('QUEUED','RUNNING') or other.created_at>j.created_at)))
   or exists(select from public.agent_runs r join public.agent_jobs upstream on upstream.run_id=r.id
    where r.agent_type='MMV_DISCOVERY' and r.provider='semantic-evidence' and r.schema_version='28G.1'
     and r.status='COMPLETED' and upstream.status='COMPLETED' and upstream.market=j.market and upstream.brand=j.brand
     and r.summary->'matchedMmvs' ? (j.input->>'mmvId') and upstream.completed_at<=j.created_at
     and upstream.completed_at>now()-interval '1 hour'))
   and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id::text=j.input->>'mmvId' and c.created_at>=j.claimed_at)
   and not exists(select from public.agent_runs r where r.id=j.id or r.input->>'jobId'=j.id::text)
   order by j.created_at limit 1 loop
   if public.qa_s28_job_start_allowed(p,existing) and public.qa_s28e_open(p,existing)
    and existing.input#>>'{s28Planner,evidenceVersion}'=public.qa_s28b_fipe_proposal((existing.input->>'mmvId')::uuid)->>'evidenceVersion' then
    update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null,
     input=jsonb_set(input,'{s28Planner}',(input->'s28Planner')||jsonb_build_object('preflightRecovery',
      jsonb_build_object('at',now(),'code','READ_ONLY_GUARD_PERMISSION_42501','previousError',existing.error,
       'previousClaimedAt',existing.claimed_at,'previousCompletedAt',existing.completed_at,'providerStarted',false)))
     where id=existing.id;
   end if;
  end loop;
 end if;
 -- Resume interrupted deterministic work with the same input/job ID after policy allows it.

 if not exists(select from public.agent_jobs where status='RUNNING') then
  for existing in select * from public.agent_jobs where status='FAILED'
   and error->>'code' in ('SEMANTIC_INTERRUPTED','SOURCE_MONITOR_INTERRUPTED') order by created_at limit 20 loop
   if public.qa_s28_job_start_allowed(p,existing) and public.qa_s28e_open(p,existing) then
    update public.agent_jobs set status='QUEUED',claimed_at=null,completed_at=null,error=null where id=existing.id;
   end if;
  end loop;
 end if;
 -- One recovery read per connector revision for incomplete column captures.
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
    and (j.created_at>now()-interval '5 minutes' or j.input#>>'{s28Planner,columnRecovery}'=c.fingerprint)
    and (j.input#>>'{s28Planner,columnRecovery}' is distinct from c.fingerprint
      or j.status<>'COMPLETED' or j.completed_at>now()-interval '5 minutes'
      or exists(select from public.agent_jobs again where again.brand=t.brand
        and again.job_type='SOURCE_MONITOR' and again.input#>>'{s28Planner,columnConfirmation}'=c.fingerprint)))
   and exists(select from jsonb_array_elements(c.source_entries) entry
    cross join lateral (select * from public.agent_source_snapshots ss where ss.brand=t.brand and ss.market=t.market
      and ss.source_url=entry->>'url' order by observed_at desc,id desc limit 1) s
    cross join lateral jsonb_array_elements(s.semantic_document->'vehicles') v
    join public.products pr on upper(pr.model)=upper(v->>'model') and upper(pr.version)=upper(v->>'version')
    where entry->>'type'='MODEL_PAGE' and s.http_status=200 and pr.brand=t.brand and pr.is_active
     and pr.mmv_id is not null and v->>'locator' like 'price-heading:%' and (not (v ? 'rows') or (jsonb_array_length(v->'rows')>0
       and exists(select from public.agent_source_change_events ev where ev.current_snapshot_id=s.id and ev.confirmation_status='PENDING'
          and ev.detected_at<=now()-interval '5 minutes')
       and exists(select from public.agent_jobs initial where initial.brand=t.brand and initial.job_type='SOURCE_MONITOR'
         and initial.status='COMPLETED' and initial.input#>>'{s28Planner,columnRecovery}'=c.fingerprint
         and s.observed_at between initial.claimed_at and initial.completed_at)))
     and not exists(select from public.product_specs ps where ps.product_id=pr.id))
   order by t.brand limit 1 loop
    created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
    update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
     'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
     'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'columnRecovery',connector.fingerprint,
     'columnConfirmation',case when exists(select from public.agent_jobs first_read
       where first_read.brand=connector.brand and first_read.job_type='SOURCE_MONITOR'
       and first_read.input#>>'{s28Planner,columnRecovery}'=connector.fingerprint)
      then connector.fingerprint end))
    where id=created.id;
  end loop;
 end if;

 -- Materialize activation history ONCE per enabled connector, not once per historical job.
 if not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS') and p.actor_id is not null
 and not exists(select from public.agent_jobs where status='RUNNING') then
  for connector in
   with enabled as materialized (
    select t.brand,c.id,c.fingerprint,public.qa_s28g_enabled_since(t.brand) enabled_at
    from public.brand_connector_targets t join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
    where t.market='BR' and t.enabled
     and public.qa_s28_brand_policy_reason(p,t.brand,'BRAND_CONNECTOR',false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
     and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true'
   )
   select enabled.* from enabled where not exists(select from public.agent_jobs j
    where upper(btrim(j.brand))=upper(btrim(enabled.brand)) and j.job_type='SOURCE_MONITOR'
     and (j.status in('QUEUED','RUNNING') or j.created_at>=coalesce(enabled.enabled_at,'-infinity'::timestamptz)))
   order by enabled.brand limit 1
  loop
   created:=public.enqueue_source_monitor_job(connector.brand,p.actor_id);
   update public.agent_jobs set input=input||jsonb_build_object('s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','BRAND_SOURCE_MONITOR_ZERO_PROVIDER','evidenceVersion',connector.fingerprint,
    'policyRevision',p.version,'connectorId',connector.id,'priority','P2','attempts',1,'bootstrap',true)) where id=created.id;
  end loop;
 end if;
 for e in select ev.*,s.semantic_document from public.agent_source_change_events ev
  join public.agent_source_snapshots s on s.id=ev.current_snapshot_id
  where ev.confirmation_status='CONFIRMED' and ev.consumed_by_job_id is null
   and ev.handoff_status not in ('BASELINE','DISCARDED','EQUIVALENT')
   order by case ev.handoff_status when 'WAITING' then 0 when 'FORWARDED' then 1 else 2 end,ev.detected_at,ev.id limit 100
 loop
  if e.semantic_state='UNCLASSIFIED' then
   update public.agent_source_change_events set semantic_state=case when change_type='FIRST_OBSERVATION' then 'BASELINE' else 'UNKNOWN' end,
    semantic_reason=case when change_type='FIRST_OBSERVATION' then 'HISTORICAL_FIRST_OBSERVATION_BASELINE' else 'HISTORICAL_CONTENT_UNAVAILABLE' end where id=e.id;
   e.semantic_state:=case when e.change_type='FIRST_OBSERVATION' then 'BASELINE' else 'UNKNOWN' end;
  end if;
  block:=null;
  if e.semantic_state='BASELINE' then block:='BASELINE';
  elsif e.semantic_state='IRRELEVANT' then block:='DISCARDED';
  elsif e.semantic_state<>'RELEVANT' or e.semantic_document is null then block:='BLOCKED_EVIDENCE';
  elsif jsonb_array_length(e.semantic_document->'vehicles')=0 then block:='BLOCKED_IDENTITY_DEPENDENCY';
  elsif not exists(select from public.brand_connectors c join public.brand_connector_targets t on t.id=c.target_id
    where t.enabled and t.market=e.market and upper(btrim(t.brand))=upper(btrim(e.brand)) and c.status='ACTIVE'
     and exists(select from jsonb_array_elements(c.source_entries) source where source->>'url'=e.source_url)) then block:='BLOCKED_OFFICIAL_SOURCE';
  else
   block:=public.qa_s28_brand_policy_reason(p,e.brand,'BRAND_CONNECTOR',false);
   if block='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' and public.qa_s28_agent_enabled(p.profiles,'BRAND_CONNECTOR')
    and p.profiles#>>'{agentSchedules,BRAND_CONNECTOR,autoRun}'='true' and not p.paused and p.mode in ('SUPERVISED','AUTONOMOUS')
   then block:=null;else block:='BLOCKED_POLICY:'||coalesce(block,'AGENT_DISABLED');end if;
  end if;
  if block is not null then
   update public.agent_source_change_events set handoff_status=split_part(block,':',1),handoff_reason=block where id=e.id
    and (handoff_status,handoff_reason) is distinct from (split_part(block,':',1),block);
   continue;
  end if;
  select * into existing from public.agent_jobs j where j.job_type='BRAND_CONNECTOR'
   and j.market=e.market and upper(btrim(j.brand))=upper(btrim(e.brand)) and j.input->>'provider'='semantic-evidence'
   and j.input#>>'{s28Planner,evidenceVersion}'=e.semantic_document->>'fingerprint' order by j.created_at limit 1;
  if found then
   update public.agent_source_change_events set handoff_job_id=existing.id,
    handoff_status=case when existing.status='COMPLETED' then 'CONSUMED' when existing.status='FAILED' then 'BLOCKED_TECHNICAL' else 'FORWARDED' end,
    handoff_reason=case when existing.status='COMPLETED' then 'BRAND_EVIDENCE_VERIFIED' when existing.status='FAILED' then 'BRAND_JOB_FAILED' else 'BRAND_JOB_PENDING' end,
    consumed_by_job_id=case when existing.status='COMPLETED' and existing.run_id is not null then existing.id else null end where id=e.id
    and (handoff_job_id,handoff_status,consumed_by_job_id) is distinct from (existing.id,
      case when existing.status='COMPLETED' then 'CONSUMED' when existing.status='FAILED' then 'BLOCKED_TECHNICAL' else 'FORWARDED' end,
      case when existing.status='COMPLETED' and existing.run_id is not null then existing.id else null end);
   continue;
  end if;
  if exists(select from public.agent_jobs j where j.status in ('QUEUED','RUNNING') and j.job_type='BRAND_CONNECTOR' and upper(btrim(j.brand))=upper(btrim(e.brand))) then continue;end if;
  if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input) values('BRAND_CONNECTOR','QUEUED',e.market,e.brand,p.actor_id,
   jsonb_build_object('provider','semantic-evidence','sourceEventId',e.id,'s28Planner',jsonb_build_object(
    'origin','S28B_BRAND_PLANNER','reason','SOURCE_SEMANTIC_HANDOFF','evidenceVersion',e.semantic_document->>'fingerprint',
    'policyRevision',p.version,'priority','P2','maximumProviderCalls',0,'maximumUsd',0))) returning * into created;
  update public.agent_source_change_events set handoff_job_id=created.id,handoff_status='FORWARDED',handoff_reason='BRAND_JOB_PENDING' where id=e.id;
 end loop;
 -- A Brand receipt is consumed by MMV only after successful deterministic verification.
 for parent in select j.* from public.agent_jobs j where j.job_type='BRAND_CONNECTOR' and j.status='COMPLETED'
  and j.run_id is not null and (j.input->>'provider'='semantic-evidence'
  or (j.input->>'provider'='flight-paid' and public.qa_s28j_parent(j.id::text,j.brand,j.input->>'hash') is not null))
  and not exists(select from public.agent_jobs next where next.job_type='MMV_DISCOVERY'
   and next.input->>'sourceBrandJobId'=j.id::text) order by j.completed_at limit 20 loop
  if public.qa_s28_brand_policy_reason(p,parent.brand,'MMV_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   or not public.qa_s28_agent_enabled(p.profiles,'MMV_DISCOVERY') or p.profiles#>>'{agentSchedules,MMV_DISCOVERY,autoRun}' is distinct from 'true'
   or p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') then continue;end if;
  if exists(select from public.agent_jobs j where j.job_type='MMV_DISCOVERY' and upper(btrim(j.brand))=upper(btrim(parent.brand)) and j.status in ('QUEUED','RUNNING')) then continue;end if;
  if exists(select from public.agent_jobs where status='RUNNING') or exists(select from public.watcher_schedule_jobs where status='RUNNING') then continue;end if;
  insert into public.agent_jobs(job_type,status,market,brand,created_by,input) values('MMV_DISCOVERY','QUEUED',parent.market,parent.brand,p.actor_id,
   jsonb_build_object('provider','semantic-evidence','sourceEventId',parent.input->>'sourceEventId','sourceBrandJobId',parent.id,
    's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','reason',case when parent.input->>'provider'='flight-paid' then 'FLIGHT_BRAND_HANDOFF' else 'VERIFIED_SEMANTIC_BRAND_HANDOFF' end,
     'evidenceVersion',case when parent.input->>'provider'='flight-paid' then parent.input->>'hash' else parent.input#>>'{s28Planner,evidenceVersion}' end,'policyRevision',p.version,'priority','P1','maximumProviderCalls',0,'maximumUsd',0)));
 end loop;
perform public.qa_s28j_expand(p); end $function$;

drop function public.qa_request_fipe_with_reference(bigint,text,uuid,text);
drop function public.qa_request_watcher_version_sources(uuid,jsonb,uuid);
drop function public.qa_request_fipe_investigation(bigint,text,uuid);
drop function public.qa_read_fipe_investigation(uuid,uuid);
drop function public.qa_operator_fipe_allowed(public.qa_execution_policy_revisions,public.agent_jobs);
drop function public.qa_watcher_version_handoff(public.qa_execution_policy_revisions);
drop function public.qa_official_version_source_allowed(jsonb,text);
commit;
