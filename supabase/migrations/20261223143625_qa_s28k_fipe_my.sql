-- QA only. Consume existing readiness receipts under the worker's claim lock.
create function public.qa_s28k_fipe_years()
returns table(candidate uuid, mid uuid, yr int, brand text, event_key text, history_id bigint)
language sql stable set search_path='' as $$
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
 and c.model_year between 2001 and c.reference_year+1 and c.reference_month between 1 and 12
 and h.source_url like 'https://%' and public.qa_s28f_key(h.manufacturer_label)=public.qa_s28f_key(m.brand)
 and nullif(trim(m.official_version_label),'') is not null
 and upper(trim(h.fipe_model_label))=upper(trim(a.fipe_model_label))
 and regexp_replace(upper(trim(a.fipe_model_label)),'[[:space:]]+',' ','g')=
     regexp_replace(upper(trim(m.model)||' '||trim(m.official_version_label)),'[[:space:]]+',' ','g')
 and not public.qa_s28g_niro_variant_conflict(m.id,a.fipe_code)
 and not exists(select from public.catalog_mmv_fipe_mappings other where other.status='CONFIRMED'
   and ((other.mmv_id=m.id and other.fipe_code<>a.fipe_code) or (other.fipe_code=a.fipe_code and other.mmv_id<>m.id)))
 and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year=c.model_year)
 and not exists(select from public.agent_findings f where f.finding_type='NEW_PRODUCT_YEAR'
   and coalesce(f.proposal->>'mmvId',f.subject->>'mmvId')=m.id::text
   and coalesce(f.proposal->>'modelYear',f.subject->>'modelYear')=c.model_year::text and f.requires_review)
 and public.qa_s28b_fipe_proposal(m.id)->>'reviewBlocked'='false'
$$;
revoke all on function public.qa_s28k_fipe_years() from public,anon,authenticated,service_role;

create function public.qa_s28k_dependencies(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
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
   -- Never merge a differently scoped product or infer a production year.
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
end $$;
revoke all on function public.qa_s28k_dependencies(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
begin
 if strpos(src,$old$j.input->>'provider'='official-panel'$old$)=0 then raise exception 'DRIFT qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)';end if;
 src:=replace(src,$old$j.input->>'provider'='official-panel'$old$,$new$j.input->>'provider' in ('official-panel','fipe-reference')$new$);
 if strpos(src,$old$j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')$old$)=0 then raise exception 'DRIFT qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)';end if;
 src:=replace(src,$old$j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')$old$,$new$((j.input->>'provider'='official-panel' and j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'))
    or (j.input->>'provider'='fipe-reference' and j.job_type='PRODUCT_YEAR'
      and exists(select from public.qa_s28k_fipe_years() q where q.mid::text=j.input->>'mmvId' and q.brand=j.brand
       and q.candidate::text=j.input->>'candidateId' and q.yr::text=j.input->>'modelYear'
       and q.history_id::text=j.input->>'historyId')))$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
begin
 if strpos(src,$old$perform public.qa_s28h_hour(p);$old$)=0 then raise exception 'DRIFT claim_next_agent_job()';end if;
 src:=replace(src,$old$perform public.qa_s28h_hour(p);$old$,$new$perform public.qa_s28k_dependencies(p);
    perform public.qa_s28h_hour(p);$new$);
 execute src;
end $patch$;
-- FIPE approval without a usable year is also a receipt for official reuse.
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure);
begin
 if strpos(src,$old$    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));$old$)=0 then raise exception 'DRIFT qa_s28b_stage_proposal(text,text,jsonb,uuid)';end if;
 src:=replace(src,$old$    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));$old$,$new$    if canonical->>'eligibility'='FIPE_MAPPING_PENDING' and exists(
      select from public.catalog_mmv_fipe_mappings a where a.mmv_id=mmv and a.status='CONFIRMED'
       and not public.qa_s28g_niro_variant_conflict(mmv,a.fipe_code)
       and not exists(select from public.agent_fipe_mapping_candidates c where c.mmv_id=mmv and c.decision in ('PENDING','DEFER'))
    ) then
      canonical:=jsonb_set(canonical,'{eligibility}','"ELIGIBLE"');
    end if;
    if receipt is null and canonical->>'eligibility'='ELIGIBLE'
      and not exists(select from public.agent_jobs old where old.job_type='PRODUCT_YEAR' and old.status='COMPLETED'
       and old.input->>'mmvId'=mmv::text and old.input->>'provider'='reused-evidence'
       and old.completed_at>=(select max(created_at) from public.agent_dependency_events
         where node_key='my:mmv:'||mmv and event_type='DEPENDENCY_READY'))
    then
      select jsonb_build_array(ev.event_key,a.fipe_code) into receipt
      from public.agent_dependency_events ev join public.catalog_mmv_fipe_mappings a
       on a.mmv_id=mmv and a.status='CONFIRMED' and a.fipe_code=ev.payload->>'fipeCode'
      join public.agent_dependency_nodes n on n.node_key=ev.node_key and n.state='READY'
      where ev.event_type='DEPENDENCY_READY' and ev.node_key='my:mmv:'||mmv
       and ev.payload->>'mmvId'=mmv::text
       and not exists(select from public.agent_fipe_valuation_history h where h.fipe_code=a.fipe_code and h.model_year between 2001 and 2100)
      order by ev.created_at desc,ev.id limit 1;
    end if;
    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28e_checkpoint(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$select md5(jsonb_build_array(p.version,$old$)=0 then raise exception 'DRIFT qa_s28e_checkpoint(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$select md5(jsonb_build_array(p.version,$old$,$new$select md5(jsonb_build_array(p.version,
  (select max(created_at) from public.agent_dependency_events where event_type='DEPENDENCY_READY'),$new$);
 execute src;
end $patch$;
