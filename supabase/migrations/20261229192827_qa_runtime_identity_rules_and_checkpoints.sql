-- Preserve an existing conflict guard as audited data, not manufacturer logic.

-- Metadata alone cannot lock normal policy editing. A live scoped permit/exposure can.
create function public.qa_runtime_legacy_policy_lock(p public.qa_execution_policy_revisions)
returns boolean language sql stable set search_path='' as $m$
 select exists(select from public.agent_jobs j where public.qa_runtime_job_lane(j)='LEGACY_COMPATIBILITY'
  and (j.status='RUNNING' or (j.status='QUEUED' and public.qa_runtime_job_contract(p,j)->>'allowed'='true')))
 or exists(select from public.agent_spend_reservations r join public.agent_jobs j on j.id=r.job_id
  where r.status in ('PENDING','UNKNOWN') and
   (j.input->>'priceBatchApproval'=p.profiles#>>'{priceBatch,approval}'
    or j.input#>>'{s28Planner,batchApproval}'=p.profiles#>>'{fipePilot,approval}'))
$m$;
do $m$ declare d text;begin
 d:=pg_get_functiondef('public.qa_s28_save_finance_policy(bigint,uuid,text,jsonb)'::regprocedure);
 if md5(d)<>'d5b715281cd27b6d74c77c76fa75feef' then raise exception 'RUNTIME_FINANCE_POLICY_CONCURRENT_CHANGE';end if;
 execute replace(d,'FUNCTION public.qa_s28_save_finance_policy(','FUNCTION public.qa_runtime_prev_qa_s28_save_finance_policy(');
 d:=replace(d,'  if config#>>''{priceBatch,status}''=''OPEN'' or public.qa_s28_fipe_batch_open(current_policy) then','  if (config#>>''{priceBatch,status}''=''OPEN'' or public.qa_s28_fipe_batch_open(current_policy)) and public.qa_runtime_legacy_policy_lock(current_policy) then');
 execute d;
end $m$;

-- A normal materialization never inherits an unrelated pilot from global metadata.
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)'::regprocedure);if md5(d)<>'ae4761bb96f6a0cb2dcf64c879bc18ae' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28b_materialize_work';end if;
 execute replace(d,'FUNCTION public.qa_s28b_materialize_work(','FUNCTION public.qa_runtime_prev_qa_s28b_materialize_work(');
 if strpos(d,'  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;')=0 then raise exception 'RUNTIME_MATERIALIZE_DRIFT';end if;
 d:=replace(d,'  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;',
 '  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;'||chr(10)||'  p:=public.qa_runtime_planning_policy(p);');
 execute d;end $m$;
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_s28_advance_fipe_batch(qa_execution_policy_revisions)'::regprocedure);if md5(d)<>'849cbb7d9e4aa4399a631b56b628974f' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28_advance_fipe_batch';end if;
 execute replace(d,'FUNCTION public.qa_s28_advance_fipe_batch(','FUNCTION public.qa_runtime_prev_qa_s28_advance_fipe_batch(');
 d:=replace(d,'public.qa_s28b_materialize_work(', 'public.qa_runtime_prev_qa_s28b_materialize_work(');
 d:=replace(d,'public.qa_s28b_materialize_fipe(', 'public.qa_runtime_prev_qa_s28b_materialize_work(');
 execute d;end $m$;
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_s28b_fipe_proposal(uuid)'::regprocedure);if md5(d)<>'b871377e1787d29b92aecb726b1da788' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_s28b_fipe_proposal';end if;
 execute replace(d,'FUNCTION public.qa_s28b_fipe_proposal(','FUNCTION public.qa_runtime_prev_qa_s28b_fipe_proposal(');
 d:=replace(d,' and m.brand=''Volkswagen''','');
 d:=replace(d,'mp.fipe_code=''018100-5''','mp.fipe_code<>alt.fipe_code');
 execute d;end $m$;
do $m$ declare d text;begin d:=pg_get_functiondef('public.qa_price_prev_qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure);if md5(d)<>'324d90510608175ccc1e3d9869e5d8e0' then raise exception 'RUNTIME_CONCURRENT_CHANGE_qa_price_prev_qa_s28b_stage_proposal';end if;
 execute replace(d,'FUNCTION public.qa_price_prev_qa_s28b_stage_proposal(','FUNCTION public.qa_runtime_prev_qa_price_prev_qa_s28b_stage_proposal(');
 d:=replace(d,' and m.brand=''Volkswagen''','');
 d:=replace(d,'mp.fipe_code=''018100-5''','mp.fipe_code<>alt.fipe_code');
 execute d;end $m$;
do $m$ declare n record;begin for n in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_runtime_%' loop execute format('revoke all on function %s from public,anon,authenticated',n.sig);execute format('grant execute on function %s to service_role',n.sig);end loop;end $m$;
create table public.qa_runtime_identity_exclusions (
 mmv_id uuid not null references public.catalog_mmvs(id),fipe_code text not null,
 reason text not null,evidence jsonb not null,created_at timestamptz not null default now(),primary key(mmv_id,fipe_code)
);
alter table public.qa_runtime_identity_exclusions enable row level security;
revoke all on public.qa_runtime_identity_exclusions from public,anon,authenticated;
grant select on public.qa_runtime_identity_exclusions to service_role;
insert into public.qa_runtime_identity_exclusions(mmv_id,fipe_code,reason,evidence)
select distinct m.id,c.fipe_code,'MIGRATED_EXISTING_CONFIRMED_VARIANT_CONFLICT',
 jsonb_build_object('sourceFunction','qa_s28g_niro_variant_conflict','originalDefinitionHash',
  md5(pg_get_functiondef('public.qa_s28g_niro_variant_conflict(uuid,text)'::regprocedure)),'automaticDecision',false)
from public.catalog_mmvs m cross join (
 select fipe_code from public.catalog_mmv_fipe_mappings union select fipe_code from public.agent_fipe_mapping_candidates
) c where public.qa_s28g_niro_variant_conflict(m.id,c.fipe_code);
do $$ declare d text;begin
 select pg_get_functiondef('public.qa_s28g_niro_variant_conflict(uuid,text)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28g_niro_variant_conflict(','FUNCTION public.qa_runtime_prev_qa_s28g_niro_variant_conflict(');
end $$;
create function public.qa_runtime_fipe_conflict(mid uuid,code text)
returns boolean language sql stable set search_path='' as $$
 select exists(select from public.qa_runtime_identity_exclusions where mmv_id=mid and fipe_code=code)
$$;
create or replace function public.qa_s28g_niro_variant_conflict(mid uuid,code text)
returns boolean language sql stable set search_path='' as $$select public.qa_runtime_fipe_conflict(mid,code)$$;

create function public.qa_runtime_brand_input(p public.qa_execution_policy_revisions,b text)
returns text language sql stable set search_path='' as $$
 select md5(jsonb_build_array('RUNTIME_CHECKPOINT_V1',p.version,
  (select jsonb_agg(jsonb_build_array(id,mmv_id,model_year,version,updated_at) order by id)
    from public.products where is_active and public.qa_s28f_key(brand)=b),
  (select max(rv.created_at) from public.agent_reviews rv join public.agent_findings f on f.id=rv.finding_id
    join public.agent_runs r on r.id=f.run_id where public.qa_s28f_key(r.brand)=b),
  (select jsonb_agg(jsonb_build_array(source_url,content_sha256,semantic_document->>'fingerprint') order by source_url)
    from (select distinct on(source_url) source_url,content_sha256,semantic_document from public.agent_source_snapshots
    where market='BR' and public.qa_s28f_key(brand)=b and semantic_document#>>'{commercial,revision}' is distinct from 'COMMERCIAL_SOURCE_V1'
    order by source_url,observed_at desc limit 16) q))::text)
$$;

-- A cached negative outcome is not an unlimited retry license.
create function public.qa_runtime_source_retry_allowed(j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select not exists(select from public.agent_spend_reservations r where r.job_id=j.id and r.status in ('PENDING','UNKNOWN'))
  and not exists(select from public.qa_openai_send_decisions d where d.job_id=j.id and d.result='ALLOWED')
  and (select count(*) from public.agent_jobs old where old.status='FAILED' and old.brand=j.brand
   and old.input->>'provider'=j.input->>'provider' and old.input->>'evidenceVersion'=j.input->>'evidenceVersion')<3
$$;

create function public.qa_runtime_recover_stale()
returns integer language plpgsql set search_path='' as $$
declare j public.agent_jobs;n int:=0;begin
 for j in select a.* from public.agent_jobs a where a.status='RUNNING' and a.claimed_at<now()-interval '10 minutes'
  and a.input->>'provider' in ('runtime-spec-source','commercial-source')
  and not exists(select from public.agent_spend_reservations r where r.job_id=a.id)
  order by a.claimed_at limit 1 for update skip locked loop
  update public.agent_runs set status='FAILED',completed_at=now(),error='{"code":"RUNTIME_ZERO_PROVIDER_INTERRUPTED"}',
   summary=summary||'{"failureClass":"TIMEOUT","recovery":"BOUNDED_RETRY_OR_CHANGED_EVIDENCE","providerCalls":0,"costUsd":0}'::jsonb
   where id::text in (j.input->>'runtimeSpecRunId',j.input->>'commercialRunId') and status='RUNNING';
  update public.agent_jobs set status='FAILED',completed_at=now(),updated_at=now(),
   error='{"code":"RUNTIME_ZERO_PROVIDER_INTERRUPTED","failureClass":"TIMEOUT","recovery":"BOUNDED_RETRY_OR_CHANGED_EVIDENCE"}' where id=j.id;
  n:=n+1;
 end loop;return n;
end $$;
do $$ declare d text;begin
 select pg_get_functiondef('public.qa_s28_flight_poll()'::regprocedure) into d;
 if strpos(d,' return query select * from public.claim_next_agent_job();')=0 then raise exception 'RUNTIME_RECOVERY_POLL_DRIFT';end if;
 execute replace(d,' return query select * from public.claim_next_agent_job();',
  ' perform public.qa_runtime_recover_stale();'||chr(10)||' return query select * from public.claim_next_agent_job();');
end $$;

-- The hourly projection retains all previous products while advancing a bounded cursor.
do $$ declare d text;old text;new text;begin
 select pg_get_functiondef('public.qa_runtime_normal_qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure) into d;
 old:='  if (previous->>''hour'')::timestamptz>=slot and (b<>''KIA'' or previous->>''schema''=''28I.2'')';
 new:='  if previous->>''runtimeInputVersion'' is distinct from public.qa_runtime_brand_input(p,b) then
    previous:=coalesce(previous,''{}''::jsonb)||''{"productCursor":0,"partial":true}''::jsonb;end if;
  if previous->>''partial'' is distinct from ''true'' and (previous->>''hour'')::timestamptz>=slot';
 if strpos(d,old)=0 then raise exception 'RUNTIME_HOUR_CHECKPOINT_DRIFT';end if;d:=replace(d,old,new);
 d:=replace(d,'''schema'',''28I.2''','''schema'',''RUNTIME_ENRICHMENT_V1''');
 d:=replace(d,'''products'',''{}''::jsonb','''runtimeInputVersion'',public.qa_runtime_brand_input(p,b),''products'',coalesce(previous->''products'',''{}''::jsonb)');
 old:='   for pr in select * from public.products where is_active and public.qa_s28f_key(brand)=b order by id loop';
 new:='   for pr in select * from public.products where is_active and public.qa_s28f_key(brand)=b
    and id>coalesce((previous->>''productCursor'')::bigint,0) order by id limit 1 loop';
 if strpos(d,old)=0 then raise exception 'RUNTIME_HOUR_LIMIT_DRIFT';end if;d:=replace(d,old,new);
 d:=replace(d,'    report:=jsonb_set(report,array[''products'',pr.id::text],result);',
  '    report:=jsonb_set(report,array[''products'',pr.id::text],result)||jsonb_build_object(''productCursor'',pr.id);');
 old:='   update public.qa_s28e_windows set enrichment=report where brand=b and agent=anchor;';
 new:='   report:=report||jsonb_build_object(''partial'',exists(select from public.products x where x.is_active
    and public.qa_s28f_key(x.brand)=b and x.id>coalesce((report->>''productCursor'')::bigint,0)));
   if report->>''partial''=''false'' then report:=report||''{"productCursor":0}''::jsonb;end if;
   update public.qa_s28e_windows set enrichment=report where brand=b and agent=anchor;';
 if strpos(d,old)=0 then raise exception 'RUNTIME_HOUR_REPORT_DRIFT';end if;execute replace(d,old,new);
end $$;
do $$ declare d text;begin
 select pg_get_functiondef('public.qa_runtime_normal_qa_s28_paid_plan(public.qa_execution_policy_revisions)'::regprocedure) into d;
 d:=replace(d,'prior.created_at>now()-interval ''1 hour'')))',
  '(prior.created_at>now()-interval ''1 hour'' or not public.qa_runtime_source_retry_allowed(prior)))))');
 execute d;
end $$;

do $$ declare n record;begin
 for n in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace and proname like 'qa_runtime_%' loop
  execute format('revoke all on function %s from public,anon,authenticated',n.sig);
  execute format('grant execute on function %s to service_role',n.sig);
 end loop;
end $$;
