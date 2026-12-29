-- Generic Spec investigation. Verified identity/year and review remain independent.
create table public.qa_runtime_target_state (
 stage text not null,product_id bigint not null references public.products(id),
 state text not null,reason text not null,recovery text not null,details jsonb not null default '{}',
 job_id uuid references public.agent_jobs(id),checked_at timestamptz not null default now(),
 primary key(stage,product_id)
);
alter table public.qa_runtime_target_state enable row level security;
revoke all on public.qa_runtime_target_state from public,anon,authenticated;
grant select,insert,update on public.qa_runtime_target_state to service_role;

create function public.qa_runtime_spec_panel(pr public.products)
returns jsonb language sql stable set search_path='' as $$
 with latest as materialized (
  select distinct on(s.source_url) s.* from public.agent_source_snapshots s
  where s.market='BR' and public.qa_s28f_key(s.brand)=public.qa_s28f_key(pr.brand)
   and s.semantic_document#>>'{commercial,revision}' is distinct from 'COMMERCIAL_SOURCE_V1'
  order by s.source_url,s.observed_at desc,s.id desc limit 16
 ), matches as (
  select s.id,s.source_url,s.content_sha256,s.observed_at,v
  from latest s cross join lateral jsonb_array_elements(s.semantic_document->'vehicles') v
  where public.qa_commercial_url_allowed(pr.brand,s.source_url)
   and s.http_status=200 and s.content_sha256 ~ '^[a-f0-9]{64}$' and s.observed_at>now()-interval '7 days' and s.observed_at<=now()
   and public.qa_s28f_key(v->>'model')=public.qa_s28f_key(pr.model)
   and public.qa_s28f_key(v->>'version')=public.qa_s28f_key(pr.version)
   and v->>'modelYear'=pr.model_year::text
 ) select to_jsonb(m) from matches m order by observed_at desc,id desc limit 1
$$;

create function public.qa_runtime_spec_target(p public.qa_execution_policy_revisions,pr public.products)
returns jsonb language plpgsql stable set search_path='' as $$
declare reason text;scope jsonb;panel jsonb;state public.qa_runtime_target_state;begin
 reason:=public.qa_s28_brand_policy_reason(p,pr.brand,'SPEC_INTELLIGENCE',false);
 if reason<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then
  return jsonb_build_object('state',reason,'reason',reason,'recovery','AUTHORIZED_POLICY_CHANGE');end if;
 if pr.mmv_id is null or not exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
  where m.id=pr.mmv_id and m.status='ACTIVE' and m.market='BR' and y.status='ACTIVE' and y.model_year=pr.model_year
   and public.qa_s28f_key(m.brand)=public.qa_s28f_key(pr.brand) and m.model=pr.model and m.official_version_label=pr.version)
 then return '{"state":"IDENTITY_OR_MY_REQUIRED","reason":"IDENTITY_OR_MY_REQUIRED","recovery":"CANONICAL_MMV_AND_MY_CONFIRMATION"}';end if;
 if not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=pr.mmv_id and status='CONFIRMED'
  and not public.qa_s28g_niro_variant_conflict(mmv_id,fipe_code))
  and not exists(select from public.catalog_mmv_model_years y join public.agent_findings f on f.id=y.source_finding_id
   join public.agent_runs r on r.id=f.run_id join public.agent_reviews rv on rv.finding_id=f.id and rv.decision='ACCEPT'
   where y.mmv_id=pr.mmv_id and y.model_year=pr.model_year and y.status='ACTIVE'
    and r.agent_type='PRODUCT_YEAR' and f.finding_type='NEW_PRODUCT_YEAR'
    and f.proposal->>'mmvId'=pr.mmv_id::text and f.proposal->>'modelYear'=pr.model_year::text
    and exists(select from public.agent_evidence ae where ae.finding_id=f.id and public.qa_commercial_url_allowed(pr.brand,ae.source_url))
    and not exists(select from public.agent_reviews newer where newer.finding_id=f.id and (newer.created_at,newer.id)>(rv.created_at,rv.id))) then
  return '{"state":"FIPE_REQUIRED","reason":"FIPE_REQUIRED","recovery":"CONFIRMED_MAPPING_OR_OFFICIAL_MY_EVIDENCE"}';end if;
 scope:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',pr.brand,jsonb_build_object('mmvId',pr.mmv_id,
  'productId',pr.id::text,'model',pr.model,'version',pr.version,'modelYear',pr.model_year),null);
 if scope->>'reason'='DEPENDENCY_OR_REVIEW_BLOCKED' then
  return '{"state":"AWAITING_REVIEW","reason":"SCOPED_IDENTITY_OR_SPEC_REVIEW","recovery":"HUMAN_REVIEW_OR_NEW_EVIDENCE"}';end if;
 panel:=public.qa_runtime_spec_panel(pr);
 if panel is null then return '{"state":"AWAITING_SOURCE","reason":"NO_VERIFIED_TRIM_MY_SNAPSHOT","recovery":"NEW_OFFICIAL_SOURCE_OR_SCHEDULED_SOURCE_REFRESH"}';end if;
 select * into state from public.qa_runtime_target_state where stage='SPEC_INTELLIGENCE' and product_id=pr.id;
 if state.details->>'inputVersion'=public.qa_runtime_spec_input(pr,panel) then return state.details||jsonb_build_object('state',state.state,'reason',state.reason,'recovery',state.recovery,'cached',true);end if;
 return jsonb_build_object('state','READY_SOURCE_INVESTIGATION','reason','VERIFIED_TRIM_MY_SOURCE','recovery','AUTOMATIC_WORKER_INVESTIGATION','panel',panel);
end $$;

create function public.qa_runtime_spec_input(pr public.products,panel jsonb)
returns text language sql stable set search_path='' as $$
 select md5(jsonb_build_array(pr.id,pr.mmv_id,pr.model_year,pr.version,panel->>'content_sha256',
  (select md5(string_agg(to_jsonb(ps)::text,',' order by ps.equipment_id)) from public.product_specs ps where ps.product_id=pr.id),
  (select max(rv.created_at) from public.agent_reviews rv join public.agent_findings f on f.id=rv.finding_id
    join public.agent_runs r on r.id=f.run_id where r.agent_type='SPEC_INTELLIGENCE' and f.subject->>'productId'=pr.id::text))::text)
$$;

create function public.qa_runtime_spec_context(p_job uuid,p_claimed timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;rid uuid;begin
 perform public.qa_runtime_assert_claim(p_job,p_claimed);
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed and status='RUNNING' for update;
 if j.job_type<>'SPEC_INTELLIGENCE' or j.input->>'provider'<>'runtime-spec-source' then raise exception 'SPEC_RUNTIME_SCOPE_INVALID';end if;
 rid:=(j.input->>'runtimeSpecRunId')::uuid;
 if rid is null then
  rid:=gen_random_uuid();
  insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,input,summary,created_by)
  values(rid,'SPEC_INTELLIGENCE','RUNNING','BR',j.brand,'verified-source','SUPERVISED_SOURCE_INVESTIGATION','RUNTIME_SPEC_V1',
   clock_timestamp(),j.input||jsonb_build_object('jobId',j.id),'{}',j.created_by);
  update public.agent_jobs set input=input||jsonb_build_object('runtimeSpecRunId',rid) where id=j.id;
 end if;
 return jsonb_build_object('runId',rid,'brand',j.brand);
end $$;

create function public.qa_runtime_spec_finish(p_job uuid,p_claimed timestamptz,p_run uuid,p_receipt jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;p public.qa_execution_policy_revisions;pr public.products;panel jsonb;assessment jsonb;
 h record;fid uuid;fp text;existing uuid;findings int:=0;targets int:=0;report jsonb:='{}';outcome jsonb;reason text;decided boolean;pending_review boolean;
 progress jsonb;processed jsonb;step int;remaining int;done boolean;
begin
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed for update;
 select summary into outcome from public.agent_runs where id=p_run and status='COMPLETED' and input->>'jobId'=j.id::text;
 if found then return outcome;end if;
 if j.status<>'RUNNING' or j.input->>'provider'<>'runtime-spec-source' or j.input->>'runtimeSpecRunId'<>p_run::text
  or p_receipt->>'providerCalls'<>'0' or p_receipt->>'costUsd'<>'0' or length(p_receipt::text)>100000
 then raise exception 'SPEC_RUNTIME_RECEIPT_INVALID';end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select summary into progress from public.agent_runs where id=p_run and input->>'jobId'=j.id::text;
 processed:=coalesce(progress->'runtimeProcessedIds','[]');step:=coalesce((progress->>'runtimeStep')::int,0)+1;
 -- Target selection is bounded before source parsing or dictionary reconciliation.
 for pr in select x.* from public.products x left join public.qa_runtime_target_state s
   on s.stage='SPEC_INTELLIGENCE' and s.product_id=x.id
  where x.is_active and public.qa_s28f_key(x.brand)=public.qa_s28f_key(j.brand)
   and not (processed ? x.id::text)
   and exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
    where m.id=x.mmv_id and m.status='ACTIVE' and y.status='ACTIVE' and y.model_year=x.model_year)
  order by s.checked_at nulls first,x.id limit 4
 loop
  targets:=targets+1;assessment:=public.qa_runtime_spec_target(p,pr);panel:=assessment->'panel';
  if assessment->>'cached' is distinct from 'true' and assessment->>'state' in ('READY_SOURCE_INVESTIGATION') and panel is not null then
   reason:='NO_VERIFIED_EXTRACTABLE_FIELDS';pending_review:=false;
   for h in select s.id spec_id,s.type,s.unit,x.* from public.qa_s28h_specs(panel#>>'{v,excerpt}') x
    join public.specs s on s.code=x.code and s.is_active
    where (s.type='numeric')=(x.amount is not null) limit 30 loop
    if exists(select from public.product_specs ps where ps.product_id=pr.id and ps.equipment_id=h.spec_id
      and (ps.value,ps.is_present) is not distinct from (h.amount,h.present)) then
     reason:='NO_ADDITIONAL_CONFIRMED_FIELDS';continue;end if;
    fp:=encode(sha256(convert_to(jsonb_build_array('RUNTIME_SPEC_V1',pr.id,pr.mmv_id,pr.model_year,panel->>'content_sha256',h.code,h.amount,h.present)::text,'UTF8')),'hex');
    select id into existing from public.agent_findings where fingerprint=fp order by created_at limit 1;
    decided:=existing is not null and (not public.qa_review_active('FINDING',existing)
      or exists(select from public.agent_reviews where finding_id=existing and decision in ('ACCEPT','REJECT')));
    if existing is null then
     fid:=gen_random_uuid();
     insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,requires_review,subject,proposal,payload)
     values(fid,p_run,'UNMATCHED_SPEC',fp,pr.id::text,left(concat_ws(' ',pr.brand,pr.model,pr.version,h.code),220),true,
      jsonb_build_object('productId',pr.id,'brand',pr.brand,'model',pr.model,'officialVersionLabel',pr.version,'mmvId',pr.mmv_id,'modelYear',pr.model_year),
      jsonb_build_object('action','SPEC_AMBIGUOUS','kind',h.type,'sourceLabel',h.proof,'rawLabel',h.proof,'rawValue',coalesce(h.amount::text,h.present::text),
       'reviewOnly',true,'candidateCodes',jsonb_build_array(h.code)),
      jsonb_build_object('reasonCode',case when h.contradictory then 'CONTRADICTORY_SOURCE' else 'VERIFIED_SOURCE_CANDIDATE' end,
       'sourceUrl',panel->>'source_url','sourceSnapshotId',panel->>'id','sourceLocator',panel#>>'{v,locator}','automaticPublication',false));
     insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
     values(gen_random_uuid(),fid,'MANUFACTURER',panel->>'source_url',left(h.proof,1000),fp,
      jsonb_build_object('snapshot',panel->>'id','locator',panel#>>'{v,locator}','contentSha256',panel->>'content_sha256','runId',p_run),
      (panel->>'observed_at')::timestamptz);findings:=findings+1;
    end if;
    pending_review:=pending_review or not decided;
    reason:=case when pending_review then 'SCOPED_SPEC_REVIEW_REQUIRED' else 'REVIEW_ALREADY_DECIDED' end;
   end loop;
   if pending_review then reason:='SCOPED_SPEC_REVIEW_REQUIRED';end if;
   assessment:=jsonb_build_object('state',case reason when 'SCOPED_SPEC_REVIEW_REQUIRED' then 'AWAITING_REVIEW' when 'REVIEW_ALREADY_DECIDED' then 'WAIT_CHANGED_EVIDENCE'
     when 'NO_ADDITIONAL_CONFIRMED_FIELDS' then reason else 'EXTRACTION_INCOMPLETE' end,
    'reason',reason,'recovery',case reason when 'SCOPED_SPEC_REVIEW_REQUIRED' then 'HUMAN_REVIEW_OR_NEW_EVIDENCE' else 'NEW_SOURCE_OR_VERIFIED_EXTRACTION_CAPABILITY' end);
  end if;
  if assessment->>'state'='AWAITING_SOURCE' and coalesce((p_receipt#>>'{sources,checked}')::int,0)>0
    and p_receipt#>>'{sources,unavailable}'=p_receipt#>>'{sources,checked}' then
   assessment:=assessment||'{"state":"SOURCE_UNAVAILABLE","reason":"OFFICIAL_SOURCES_UNAVAILABLE","recovery":"BOUNDED_SOURCE_RETRY_OR_NEW_SOURCE"}'::jsonb;
  end if;
  insert into public.qa_runtime_target_state(stage,product_id,state,reason,recovery,details,job_id)
  values('SPEC_INTELLIGENCE',pr.id,assessment->>'state',assessment->>'reason',assessment->>'recovery',
   (assessment-'panel')||jsonb_build_object('snapshotHash',coalesce(panel->>'content_sha256',assessment->>'snapshotHash'),
    'snapshotId',coalesce(panel->>'id',assessment->>'snapshotId'),'runId',p_run,
    'inputVersion',coalesce(assessment->>'inputVersion',public.qa_runtime_spec_input(pr,panel))),j.id)
  on conflict(stage,product_id) do update set state=excluded.state,reason=excluded.reason,recovery=excluded.recovery,
   details=excluded.details,job_id=excluded.job_id,checked_at=clock_timestamp();
  report:=report||jsonb_build_object(pr.id::text,assessment-'panel');
  processed:=processed||to_jsonb(pr.id::text);
 end loop;
 select count(*) into remaining from public.products x where x.is_active and public.qa_s28f_key(x.brand)=public.qa_s28f_key(j.brand)
  and not (processed ? x.id::text) and exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
   where m.id=x.mmv_id and m.status='ACTIVE' and y.status='ACTIVE' and y.model_year=x.model_year);
 done:=remaining=0 or step>=8;
 outcome:=p_receipt||jsonb_build_object('targets',targets+coalesce((progress->>'targets')::int,0),
  'findings',findings+coalesce((progress->>'findings')::int,0),'products',coalesce(progress->'products','{}')||report,
  'done',done,'pendingTargets',remaining,'partial',remaining>0,'runtimeProcessedIds',processed,'runtimeStep',step,'reviewOnly',true,'published',false,
  'state',case when targets+coalesce((progress->>'targets')::int,0)=0 then 'BLOCKED_DEPENDENCY'
    when findings+coalesce((progress->>'findings')::int,0)>0 then 'AWAITING_REVIEW' else 'SOURCE_OUTCOME_RECORDED' end,
  'recovery',case when targets+coalesce((progress->>'targets')::int,0)=0 then 'CANONICAL_MMV_MY_AND_FIPE_OR_OFFICIAL_MY_EVIDENCE'
    else 'PER_TARGET_RECOVERY_OR_ELIGIBLE_SCHEDULED_REFRESH' end,
  'financial',jsonb_build_object('decision','ZERO_PROVIDER_NO_RESERVATION_REQUIRED','actualUsd',0,'policyRevision',p.version));
 update public.agent_runs set status=case when done then 'COMPLETED' else 'RUNNING' end,
  completed_at=case when done then clock_timestamp() end,summary=summary||outcome where id=p_run and input->>'jobId'=j.id::text;
 return (select r.summary from public.agent_runs r where r.id=p_run);
end $$;

create function public.qa_runtime_spec_checkpoint(p_job uuid,p_claimed timestamptz,p_run uuid,p_receipt jsonb,p_failed boolean)
returns void language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs;begin
 select * into strict j from public.agent_jobs where id=p_job and claimed_at=p_claimed and status='RUNNING';
 if j.input->>'provider'<>'runtime-spec-source' or j.input->>'runtimeSpecRunId'<>p_run::text or length(p_receipt::text)>20000
 then raise exception 'SPEC_RUNTIME_CHECKPOINT_INVALID';end if;
 if p_failed then
  if p_receipt->>'version'<>'RUNTIME_FAILURE_V1' then raise exception 'SPEC_RUNTIME_FAILURE_INVALID';end if;
  update public.agent_runs set status='FAILED',completed_at=clock_timestamp(),error=p_receipt,
   summary=summary||jsonb_build_object('failure',p_receipt,'providerCalls',0,'costUsd',0,'published',false)
   where id=p_run and input->>'jobId'=j.id::text and status='RUNNING';
 else
  if not public.qa_commercial_url_allowed(j.brand,p_receipt->>'sourceUrl') then raise exception 'SPEC_RUNTIME_SOURCE_INVALID';end if;
  update public.agent_runs set summary=summary||jsonb_build_object('sourceReceipts',
    coalesce(summary->'sourceReceipts','[]')||jsonb_build_array(p_receipt))
   where id=p_run and input->>'jobId'=j.id::text and status='RUNNING';
 end if;
end $$;

create function public.qa_runtime_spec_plan(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare b text;j public.agent_jobs;k text;begin
 if p.paused or p.mode<>'SUPERVISED' or public.qa_runtime_queue_busy(p)
  or not public.qa_runtime_worker_ready('RUNTIME_SPEC_V1')
  or not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  k:=md5(jsonb_build_array('RUNTIME_SPEC_V1',b,
   (select jsonb_agg(jsonb_build_array(id,mmv_id,model_year,version) order by id) from public.products where is_active and public.qa_s28f_key(brand)=b),
   (select jsonb_agg(jsonb_build_array(y.mmv_id,y.model_year,y.status) order by y.mmv_id,y.model_year) from public.catalog_mmv_model_years y join public.catalog_mmvs m on m.id=y.mmv_id where public.qa_s28f_key(m.brand)=b),
   (select jsonb_agg(jsonb_build_array(f.mmv_id,f.fipe_code,f.status) order by f.mmv_id,f.fipe_code) from public.catalog_mmv_fipe_mappings f join public.catalog_mmvs m on m.id=f.mmv_id where public.qa_s28f_key(m.brand)=b),
   (select max(rv.created_at) from public.agent_reviews rv join public.agent_findings f on f.id=rv.finding_id join public.agent_runs r on r.id=f.run_id where r.agent_type='SPEC_INTELLIGENCE' and public.qa_s28f_key(r.brand)=b),
   (select md5(string_agg(to_jsonb(ps)::text,',' order by ps.product_id,ps.equipment_id)) from public.product_specs ps join public.products pr on pr.id=ps.product_id where public.qa_s28f_key(pr.brand)=b),
   (select jsonb_agg(jsonb_build_array(source_url,content_sha256,semantic_document->>'fingerprint') order by source_url) from (
    select distinct on(source_url) source_url,content_sha256,semantic_document from public.agent_source_snapshots
    where market='BR' and public.qa_s28f_key(brand)=b and semantic_document#>>'{commercial,revision}' is distinct from 'COMMERCIAL_SOURCE_V1'
    order by source_url,observed_at desc limit 16) s))::text);
  if exists(select from public.agent_jobs a where a.input->>'provider'='runtime-spec-source' and a.brand=b
   and (a.status in ('QUEUED','RUNNING') or (a.status='COMPLETED' and a.input->>'evidenceVersion'=k and a.created_at>now()-interval '6 hours')
    or (a.status='FAILED' and a.input->>'evidenceVersion'=k and (a.created_at>now()-interval '1 hour'
      or (select count(*) from public.agent_jobs prev where prev.brand=b and prev.input->>'provider'='runtime-spec-source'
       and prev.input->>'evidenceVersion'=k and prev.status='FAILED')>=3)))) then continue;end if;
  j.id:=gen_random_uuid();j.job_type:='SPEC_INTELLIGENCE';j.status:='QUEUED';j.market:='BR';j.brand:=b;j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','runtime-spec-source','revision',p.version,'evidenceVersion',k,'maximumUsd',0,'maximumProviderCalls',0);
  if public.qa_runtime_job_contract(p,j)->>'allowed'='true' then
   insert into public.agent_jobs(id,job_type,market,brand,status,input,created_by) values(j.id,j.job_type,j.market,j.brand,j.status,j.input,j.created_by);return;
  end if;
 end loop;
end $$;

-- Spec and Price have separate source applicability; preserve the current Price implementation.
do $$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_s28h_gap(qa_execution_policy_revisions,products,text,jsonb,jsonb)'::regprocedure))<>'08fd5cb582290a284dc971b83af07cb5' then raise exception 'RUNTIME_PARALLEL_CHANGE:qa_s28h_gap';end if;
 select pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28h_gap(','FUNCTION public.qa_runtime_prev_qa_s28h_gap(');
end $$;
create or replace function public.qa_s28h_gap(p public.qa_execution_policy_revisions,pr public.products,stage text,panel jsonb,previous jsonb)
returns jsonb language plpgsql set search_path='' as $$ begin
 if stage='SPEC_INTELLIGENCE' then return public.qa_runtime_spec_target(p,pr)-'panel';end if;
 return public.qa_runtime_prev_qa_s28h_gap(p,pr,stage,panel,previous);
end $$;
do $$ declare d text;begin
 select pg_get_functiondef('public.claim_next_agent_job()'::regprocedure) into d;
 if strpos(d,'  if exists(select from public.watcher_schedule_jobs where status=''RUNNING'') then return;end if;')=0 then raise exception 'RUNTIME_SPEC_CLAIM_DRIFT';end if;
 execute replace(d,'  if exists(select from public.watcher_schedule_jobs where status=''RUNNING'') then return;end if;',
 '  if exists(select from public.watcher_schedule_jobs where status=''RUNNING'') then return;end if;'||chr(10)||'  perform public.qa_runtime_spec_plan(p); return query select * from public.qa_runtime_claim_ready(p); if found then return;end if;');
end $$;
do $$ declare n record;begin
 for n in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_runtime_%' loop
  execute format('revoke all on function %s from public,anon,authenticated',n.sig);
  execute format('grant execute on function %s to service_role',n.sig);
 end loop;
end $$;
