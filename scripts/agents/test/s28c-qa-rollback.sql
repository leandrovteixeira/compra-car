-- QA only. Exercise the real RPCs as the Worker role; all revisions are rolled back.
-- No review decisions, provider calls or canonical writes.
begin;
set local role service_role;
do $$
declare p public.qa_execution_policy_revisions; before_revision bigint; v bigint; actor uuid;
  reserve_hash text; j public.agent_jobs; mr record; receipt jsonb;
begin
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled)
    or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED'))
    then raise exception 'QA_IDLE_BASELINE_REQUIRED'; end if;
  before_revision:=p.version;actor:=p.actor_id;
  select md5(jsonb_agg(to_jsonb(r) order by r.id)::text) into reserve_hash from public.agent_spend_reservations r;
  v:=public.qa_s28_edit_brand_control(p.version,actor,'Jeep',true,'WATCH',array['FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE']);
  v:=public.qa_s28_edit_flight_policy(v,actor,'S28C rollback-only proof','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
  select * into strict p from public.qa_execution_policy_revisions where version=v;
  if public.qa_s28_brand_policy_reason(p,'Jeep','FIPE_DISCOVERY',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then raise exception 'deterministic policy'; end if;
  if public.qa_s28_brand_policy_reason(p,'Jeep','SPEC_INTELLIGENCE',true)<>'WATCH_DETERMINISTIC_ONLY' then raise exception 'paid watch'; end if;
  if public.qa_s28_brand_policy_reason(p,'Ford','FIPE_DISCOVERY',false)<>'BRAND_DISABLED' then raise exception 'independent brand'; end if;
  select * into j from public.agent_jobs where job_type='FIPE_DISCOVERY' order by completed_at desc nulls last limit 1;
  if j.id is null then raise exception 'existing fipe receipt required'; end if;
  p.paused:=true;
  if public.qa_s28_job_start_allowed(p,j) then raise exception 'pause admitted job'; end if;
  p.paused:=false;p.mode:='SHADOW';
  if public.qa_s28_job_start_allowed(p,j) then raise exception 'shadow admitted job'; end if;
  for mr in select pr.id as product_id,pr.model_year,m.id as mmv_id,m.brand,m.model,m.official_version_label from public.products pr join public.catalog_mmvs m on m.id=pr.mmv_id where pr.id in (1240,1241) loop
    receipt:=public.qa_s28b_stage_proposal('SPEC_INTELLIGENCE',mr.brand,jsonb_build_object('mmvId',mr.mmv_id,'model',mr.model,'version',mr.official_version_label,'modelYear',mr.model_year,'productId',mr.product_id::text),null);
    if receipt is null or receipt->>'eligibility' is distinct from 'true' then raise exception 'Independent official Spec dependency regression: %',mr.product_id; end if;
  end loop;
  if reserve_hash is distinct from (select md5(jsonb_agg(to_jsonb(r) order by r.id)::text) from public.agent_spend_reservations r) then raise exception 'reserves changed'; end if;
  if exists(select from public.qa_budget_policy where enabled) then raise exception 'provider gate opened'; end if;
  if exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then raise exception 'job materialized'; end if;
end $$;
rollback;
