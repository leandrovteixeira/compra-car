-- Actual QA bodies captured read-only. Disposable isolation only.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.qa_read_fipe_investigation(p_job uuid, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare receipt jsonb;
begin
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active')
 then raise exception 'FIPE_ADMIN_REQUIRED';end if;
 select jsonb_build_object('status',j.status,'outcome',r.summary->>'outcome','reason',r.summary->>'reason') into receipt
 from public.agent_jobs j left join public.agent_runs r on r.id=j.run_id
 where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.input->>'provider'='operator-fipe';
 if receipt is null then raise exception 'FIPE_REQUEST_MISSING';end if;
 return receipt;
end $function$
;

CREATE OR REPLACE FUNCTION public.qa_request_fipe_investigation(p_product bigint, p_code text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare m public.catalog_mmvs;p public.qa_execution_policy_revisions;j public.agent_jobs;code text;
begin
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active')
 then raise exception 'FIPE_ADMIN_REQUIRED';end if;
 if p_code is null or length(p_code)>32 or btrim(p_code)!~'^[0-9]{5,6}-[0-9]$'
 then raise exception 'FIPE_CODE_INVALID';end if;
 code:=lpad(split_part(btrim(p_code),'-',1),6,'0')||'-'||split_part(btrim(p_code),'-',2);
 select c.* into strict m from public.products product join public.catalog_mmvs c on c.id=product.mmv_id
 where product.id=p_product and product.is_active and c.market='BR' and c.status='ACTIVE';
 perform pg_advisory_xact_lock(hashtextextended('qa-fipe-investigation:'||m.id::text,0));
 select * into j from public.agent_jobs where job_type='FIPE_DISCOVERY' and input->>'mmvId'=m.id::text
 and status in('QUEUED','RUNNING') order by created_at limit 1;
 if found then
  if j.input#>>'{fipeInvestigation,code}' is distinct from code then raise exception 'FIPE_TARGET_BUSY';end if;
  return jsonb_build_object('jobId',j.id,'status',j.status,'deduplicated',true);
 end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 -- Obtain the same budget row before the existing NOWAIT job trigger. A busy
 -- ledger remains a bounded refusal, never a concurrency/budget bypass.
 perform set_config('lock_timeout','2s',true);
 perform 1 from public.qa_budget_policy where singleton for update;
 insert into public.agent_jobs(job_type,status,market,brand,created_by,input)
 values('FIPE_DISCOVERY','QUEUED','BR',m.brand,p_actor,jsonb_build_object('provider','operator-fipe',
  'mmvId',m.id,'allowMyFallback',false,'fipeInvestigation',jsonb_build_object('originalCode',p_code,'code',code,
   'requestedAt',now(),'operatorId',p_actor),
  's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','policyRevision',p.version,
   'priority','P1','reason','OPERATOR_ASSISTED_FIPE_DISCOVERY','maximumProviderCalls',0,'maximumUsd',0,
   'target',jsonb_build_object('mmvId',m.id,'model',m.model,'version',m.official_version_label),
   'evidenceVersion',md5(jsonb_build_array(m.id,code,now())::text)))) returning * into j;
 return jsonb_build_object('jobId',j.id,'status',j.status,'deduplicated',false);
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_request_fipe_with_reference(p_product bigint, p_code text, p_actor uuid, p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare receipt jsonb;ref jsonb;mid uuid;candidate record;
begin
 if p_reference is null or length(btrim(p_reference)) not between 1 and 2000 then raise exception 'FIPE_REFERENCE_INVALID';end if;
 receipt:=public.qa_request_fipe_investigation(p_product,p_code,p_actor);
 ref:=jsonb_build_object('text',btrim(p_reference),'operatorId',p_actor,'providedAt',now(),'sourceKind','OPERATOR_OFFICIAL_REFERENCE','verifiedByWorker',false);
 update public.agent_jobs set input=jsonb_set(input,'{fipeInvestigation}',(input->'fipeInvestigation')||
  jsonb_build_object('operatorOfficialReferences',coalesce(input#>'{fipeInvestigation,operatorOfficialReferences}','[]'::jsonb)||jsonb_build_array(ref)))
 where id=(receipt->>'jobId')::uuid returning (input->>'mmvId')::uuid into mid;
 for candidate in select c.id,f.id finding_id from public.agent_fipe_mapping_candidates c
  left join public.agent_findings f on f.subject->>'candidateId'=c.id::text and f.finding_type='FIPE_MAPPING_CANDIDATE'
  where c.mmv_id=mid and c.fipe_code=lpad(split_part(btrim(p_code),'-',1),6,'0')||'-'||split_part(btrim(p_code),'-',2)
 loop
  update public.agent_fipe_mapping_candidates set evidence=evidence||jsonb_build_object('operatorOfficialReferences',
   coalesce(evidence->'operatorOfficialReferences','[]'::jsonb)||jsonb_build_array(ref)) where id=candidate.id;
  if candidate.finding_id is not null and not exists(select from public.agent_evidence where finding_id=candidate.finding_id
   and metadata->>'sourceKind'='OPERATOR_OFFICIAL_REFERENCE' and excerpt=btrim(p_reference)) then
   insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,title,excerpt,evidence_fingerprint,metadata,captured_at)
   values(gen_random_uuid(),candidate.finding_id,'FIPE','https://veiculos.fipe.org.br/','veiculos.fipe.org.br',
    'Referência oficial informada pelo operador; sem verificação automática',btrim(p_reference),
    md5(jsonb_build_array(candidate.finding_id,p_actor,btrim(p_reference))::text),ref,now());
  end if;
 end loop;
 return receipt||jsonb_build_object('operatorReferenceAttached',true);
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_request_watcher_version_sources(p_revision uuid, p_urls jsonb, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if; -- PLANNER_AUTHORITY_V1 entry fence

declare p public.qa_execution_policy_revisions;j public.agent_jobs;v_brand text;v_model text;scope text;urls jsonb;
begin
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active') then raise exception 'WATCHER_ADMIN_REQUIRED';end if;
 if jsonb_typeof(p_urls) is distinct from 'array' or jsonb_array_length(p_urls) not between 1 and 2 then raise exception 'WATCHER_SOURCES_INVALID';end if;
 select e->>'brand',e->>'model' into strict v_brand,v_model from public.watcher_ai_revision_jobs w cross join lateral jsonb_array_elements(w.events) e
 where w.revision_id=p_revision and w.state='COMPLETED' and e->>'category'='NEW_VERSION' and e->>'market'='BR'
 order by e->>'brand',e->>'model' limit 1;
 select jsonb_agg(value order by value) into urls from (select distinct value from jsonb_array_elements_text(p_urls)) u;
 if exists(select from jsonb_array_elements_text(urls) u where not exists(select from public.brand_connectors c
  join public.brand_connector_targets t on t.id=c.target_id where c.status='ACTIVE' and t.enabled and t.market='BR'
  and public.qa_s28f_key(t.brand)=public.qa_s28f_key(v_brand) and public.qa_official_version_source_allowed(c.source_entries,u)))
 then raise exception 'WATCHER_OFFICIAL_SOURCE_REQUIRED';end if;
 scope:=md5(jsonb_build_array(p_revision,v_brand,urls)::text);
 perform pg_advisory_xact_lock(hashtextextended('watcher-official-source:'||scope,0));
 select * into j from public.agent_jobs where input->>'watcherSourceKey'=scope order by created_at limit 1;
 if found then return jsonb_build_object('jobId',j.id,'status',j.status,'deduplicated',true);end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 perform set_config('lock_timeout','2s',true);perform 1 from public.qa_budget_policy where singleton for update;
 j:=public.enqueue_source_monitor_job(v_brand,p_actor);
 update public.agent_jobs set input=input||jsonb_build_object('sourceMonitorUrls',urls,'watcherRevisionId',p_revision,
  'watcherSourceKey',scope,'watcherVersionLead',jsonb_build_object('model',v_model,'officialSourceOperator',p_actor),
  's28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','priority','P1','policyRevision',p.version,
   'reason','WATCHER_NEW_OFFICIAL_SOURCE_EVIDENCE','maximumProviderCalls',0,'maximumUsd',0)) where id=j.id;
 return jsonb_build_object('jobId',j.id,'status','QUEUED','deduplicated',false);
end ;
end;$function$
;

CREATE OR REPLACE FUNCTION public.qa_official_version_source_allowed(entries jsonb, url text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select coalesce(exists(select from jsonb_array_elements(entries) entry where entry->>'url'=url or
  (entry->>'type'='MEDIA_CENTER' and entry->>'url' like 'https://%'
   and starts_with(url,rtrim(entry->>'url','/')||'/news/')
   and substring(url from length(rtrim(entry->>'url','/'))+1)~'^/news/[a-zA-Z0-9_/-]+$')),false)
$function$
;

CREATE OR REPLACE FUNCTION public.qa_operator_fipe_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when public.qa_runtime_job_lane(j)='NORMAL' then public.qa_runtime_normal_qa_operator_fipe_allowed(public.qa_runtime_planning_policy(p),j)
 else public.qa_runtime_prev_qa_operator_fipe_allowed(p,j) end
$function$
;

set check_function_bodies=on;
