-- QA only. Reuse Agent Jobs, the Planner claim lock and zero-cost FIPE controls.
do $$ begin
 if not exists(select from public.qa_execution_policy_revisions where version=696)
 then raise exception 'QA_FLIGHT_696_REQUIRED';end if;
end $$;

create function public.qa_request_fipe_investigation(p_product bigint,p_code text,p_actor uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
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
end $$;

create function public.qa_operator_fipe_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select coalesce(j.market='BR' and j.job_type='FIPE_DISCOVERY' and j.input->>'provider'='operator-fipe'
 and j.input#>>'{fipeInvestigation,code}'~'^[0-9]{6}-[0-9]$'
 and j.input#>>'{fipeInvestigation,operatorId}'=j.created_by::text
 and exists(select from public.profiles where id=j.created_by and role='admin' and status='active')
 and exists(select from public.catalog_mmvs where id::text=j.input->>'mmvId' and market='BR' and brand=j.brand and status='ACTIVE')
 and p.mode in('SUPERVISED','AUTONOMOUS') and not p.paused
 and public.qa_s28_agent_enabled(p.profiles,j.job_type)
 and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 and p.profiles#>'{brandPlanner,enabledStages}' ? 'FIPE_DISCOVERY'
 and p.profiles#>>'{brandPlanner,limitsByStage,FIPE_DISCOVERY,maximumExposureUsd}'='0'
 and exists(select from public.qa_budget_policy where singleton and enabled)
 and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
 and not exists(select from public.agent_spend_reservations where job_id=j.id)
 and not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
 and not exists(select from public.watcher_schedule_jobs where status='RUNNING'),false)
$$;

-- Extend existing guards only for the bounded, operator-originated FIPE job.
do $$ declare src text;anchor text;begin
 src:=pg_get_functiondef('public.qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 anchor:='select case when';
 if strpos(src,anchor)=0 then raise exception 'FIPE_START_GUARD_DRIFT';end if;
 execute replace(src,anchor,'select case when j.input->>''provider''=''operator-fipe'' then public.qa_operator_fipe_allowed(p,j) when');
 src:=pg_get_functiondef('public.qa_s28e_open(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 anchor:='select coalesce(';
 if strpos(src,anchor)=0 then raise exception 'FIPE_WINDOW_GUARD_DRIFT';end if;
 execute replace(src,anchor,'select (j.input->>''provider''=''operator-fipe'' and public.qa_operator_fipe_allowed(p,j)) or coalesce(');
 src:=pg_get_functiondef('public.qa_s28b_can_start_fipe(uuid)'::regprocedure);
 anchor:='select exists (';
 if strpos(src,anchor)=0 then raise exception 'FIPE_PREFLIGHT_DRIFT';end if;
 execute replace(src,anchor,$patch$select exists(select from public.agent_jobs manual
 cross join (select * from public.qa_execution_policy_revisions order by version desc limit 1) pol
 where manual.id=p_job and manual.status='RUNNING' and public.qa_operator_fipe_allowed(pol,manual)) or exists ($patch$);
end $$;

create function public.qa_read_fipe_investigation(p_job uuid,p_actor uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare receipt jsonb;
begin
 if not exists(select from public.profiles where id=p_actor and role='admin' and status='active')
 then raise exception 'FIPE_ADMIN_REQUIRED';end if;
 select jsonb_build_object('status',j.status,'outcome',r.summary->>'outcome','reason',r.summary->>'reason') into receipt
 from public.agent_jobs j left join public.agent_runs r on r.id=j.run_id
 where j.id=p_job and j.job_type='FIPE_DISCOVERY' and j.input->>'provider'='operator-fipe';
 if receipt is null then raise exception 'FIPE_REQUEST_MISSING';end if;
 return receipt;
end $$;
revoke all on function public.qa_request_fipe_investigation(bigint,text,uuid),
 public.qa_operator_fipe_allowed(public.qa_execution_policy_revisions,public.agent_jobs),
 public.qa_read_fipe_investigation(uuid,uuid) from public,anon,authenticated;
grant execute on function public.qa_request_fipe_investigation(bigint,text,uuid),
 public.qa_operator_fipe_allowed(public.qa_execution_policy_revisions,public.agent_jobs),
 public.qa_read_fipe_investigation(uuid,uuid) to service_role;
notify pgrst,'reload schema';
