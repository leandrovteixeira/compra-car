-- Retain the existing financial path when the local source cannot fill a field.
create function public.qa_s28h_fallback(p public.qa_execution_policy_revisions,pr public.products,stage text)
returns jsonb language plpgsql set search_path='' as $$
declare fp jsonb; scope jsonb; decision jsonb; k text; reason text; t jsonb;
begin
 fp:=public.qa_s28b_fipe_proposal(pr.mmv_id);
 t:=fp->'target'||jsonb_build_object('productId',pr.id::text,'modelYear',pr.model_year);
 scope:=public.qa_s28b_stage_proposal(stage,fp->>'brand',t,null);
 if scope is null or scope->>'eligibility' is distinct from 'true' then
  return jsonb_build_object('state',case when scope->>'reason'='DEPENDENCY_OR_REVIEW_BLOCKED'
    then 'AWAITING_REVIEW' else 'AWAITING_SOURCE' end,'reason',coalesce(scope->>'reason','INCOMPLETE_IDENTITY'));
 end if;
 reason:=public.qa_s28_brand_policy_reason(p,pr.brand,stage,true);
 if reason is distinct from 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 then return jsonb_build_object('state','BLOCKED_POLICY','reason',reason);end if;
 if not exists(select from public.qa_budget_policy where singleton and enabled)
    or coalesce((p.profiles#>>array['brandPlanner','limitsByStage',stage,'maximumExposureUsd'])::numeric,0)<=0
 then return jsonb_build_object('state','BLOCKED_BUDGET','reason',scope->>'reason');end if;
 k:=encode(sha256(convert_to(jsonb_build_array(stage,t,scope->>'evidenceVersion')::text,'UTF8')),'hex');
 decision:=public.qa_s28b_materialize_work(p.version,jsonb_build_array(jsonb_build_object(
   'agent',stage,'market','BR','brand',upper(fp->>'brand'),'target',t,'state','READY',
   'priority',coalesce(p.profiles#>>array['brandPlanner','priorityByStage',stage],'P3'),
   'reason','HOURLY_CATALOG_GAP','evidenceVersion',scope->>'evidenceVersion',
   'dependsOnJobIds','[]'::jsonb,'dependsOnPlanKeys','[]'::jsonb,'idempotencyKey',k)),p.actor_id,false);
 return jsonb_build_object('state',coalesce(decision#>>'{outcomes,0,outcome}','ADMISSION_REQUIRED'),
    'job',decision#>>'{outcomes,0,jobId}');
end $$;
revoke all on function public.qa_s28h_fallback(public.qa_execution_policy_revisions,public.products,text)
 from public,anon,authenticated,service_role;

-- Hourly disposition per upstream scope. Dispatch still uses the existing materializer.
create function public.qa_s28h_destination(p public.qa_execution_policy_revisions, mid uuid, yr integer, pid bigint)
returns text language plpgsql stable set search_path='' as $$
declare fp jsonb; stage text; reason text; prior public.agent_jobs;
begin
 fp:=public.qa_s28b_fipe_proposal(mid);
 if nullif(trim(fp#>>'{target,version}'),'') is null then return 'AWAITING_MMV_IDENTITY';end if;
 if fp->>'reviewBlocked'='true' then return 'AWAITING_REVIEW';end if;
 stage:=case when not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=mid and status='CONFIRMED')
  then 'FIPE_DISCOVERY' else 'PRODUCT_YEAR' end;
 if stage='PRODUCT_YEAR' and yr is not null then
  return case when pid is null then 'AWAITING_PRODUCT_IDENTITY' else 'CHECK_PRODUCT' end;
 end if;
 reason:=public.qa_s28_brand_policy_reason(p,fp->>'brand',stage,false);
 if reason is distinct from 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then return reason;end if;
 if stage='PRODUCT_YEAR' then fp:=public.qa_s28b_stage_proposal(stage,fp->>'brand',fp->'target',null);end if;
 select * into prior from public.agent_jobs where job_type=stage and input->>'mmvId'=mid::text
   and input#>>'{s28Planner,evidenceVersion}'=fp->>'evidenceVersion' order by created_at desc limit 1;
 if prior.status in ('QUEUED','RUNNING') then return 'WAIT_ACTIVE_JOB';end if;
 if prior.status='COMPLETED' then return 'AWAITING_SOURCE';end if;
 if prior.status='FAILED' then
   if coalesce((prior.input#>>'{s28Planner,attempts}')::int,1)>=coalesce((p.profiles#>>array['brandPlanner','limitsByStage',stage,'maxAttempts'])::int,1)
   then return 'WAIT_CHANGED_EVIDENCE';end if;
   if prior.completed_at+interval '1 millisecond'*(p.profiles#>>array['brandPlanner','limitsByStage',stage,'retryDelayMs'])::int>now()
    then return 'BACKOFF';end if;
 end if;
 return case when fp->>'eligibility' in ('ELIGIBLE','true') then 'BRAND_PLANNER'
   else coalesce(fp->>'reason',fp->>'eligibility','AWAITING_SOURCE') end;
end $$;
revoke all on function public.qa_s28h_destination(public.qa_execution_policy_revisions,uuid,integer,bigint)
 from public,anon,authenticated,service_role;

do $patch$
declare def text; anchor text;
begin
 def:=pg_get_functiondef('public.qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure);
 anchor:=$old$case when prod.id is not null then 'CHECK_PRODUCT' when public.qa_s28b_fipe_proposal(m.id)->>'reviewBlocked'='true' then 'AWAITING_REVIEW' when y.model_year is not null then 'AWAITING_PRODUCT_IDENTITY' else 'BRAND_PLANNER' end$old$;
 if position(anchor in def)=0 then raise exception 'CHAIN_SHAPE_CHANGED';end if;
 execute replace(def,anchor,'public.qa_s28h_destination(p,m.id,y.model_year,prod.id)');
 def:=pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure);
 anchor:=$old$return jsonb_build_object('state','AWAITING_SOURCE','specs',spec_count,'reason','NO_UNIQUE_CURRENT_PANEL');$old$;
 if position(anchor in def)=0 then raise exception 'PANEL_SHAPE_CHANGED';end if;
 def:=replace(def,anchor,$new$return public.qa_s28h_fallback(p,pr,stage)||jsonb_build_object('specs',spec_count,'local','NO_UNIQUE_CURRENT_PANEL');$new$);
 execute def;
end $patch$;
