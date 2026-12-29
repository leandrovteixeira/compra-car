-- QA only. Discoveries remain immutable; admission to human work is a separate contract.
create table public.qa_review_readiness (
 entity_kind text not null check(entity_kind in('FINDING','CASE','FIPE')),entity_id uuid not null,
 status text not null,reason text not null,contract jsonb not null,input_hash text not null,
 revision integer not null default 1,checked_at timestamptz not null default now(),
 recovery_job_id uuid references public.agent_jobs(id),
 primary key(entity_kind,entity_id)
);
create table public.qa_review_readiness_events (
 id bigint generated always as identity primary key,entity_kind text not null,entity_id uuid not null,
 revision integer not null,input_hash text not null,contract jsonb not null,created_at timestamptz not null default now()
);
alter table public.qa_review_readiness enable row level security;
alter table public.qa_review_readiness_events enable row level security;
revoke all on public.qa_review_readiness,public.qa_review_readiness_events from public,anon,authenticated;
grant select,insert,update on public.qa_review_readiness to service_role;
grant select,insert on public.qa_review_readiness_events to service_role;
grant usage,select on sequence public.qa_review_readiness_events_id_seq to service_role;

create function public.qa_review_verified_spec(fid uuid)
returns boolean language plpgsql stable set search_path='' as $spec$
declare f public.agent_findings;r public.agent_runs;pr public.products;panel jsonb;
begin
 select * into f from public.agent_findings where id=fid;
 select * into r from public.agent_runs where id=f.run_id;
 select * into pr from public.products where id::text=f.subject->>'productId';
 if r.agent_type is distinct from 'SPEC_INTELLIGENCE' or r.status is distinct from 'COMPLETED'
  or not coalesce(pr.is_active,false) or pr.mmv_id is null or pr.model_year::text is distinct from f.subject->>'modelYear'
  or public.qa_s28f_key(pr.brand) is distinct from public.qa_s28f_key(r.brand)
  or f.proposal->>'reviewOnly' is distinct from 'true' or f.proposal->>'kind' not in('binary','numeric')
  or nullif(btrim(f.proposal->>'sourceLabel'),'') is null then return false;end if;
 panel:=public.qa_runtime_spec_panel(pr);
 return coalesce(panel is not null and public.qa_commercial_url_allowed(pr.brand,panel->>'source_url')
  and position(lower(f.proposal->>'sourceLabel') in lower(panel#>>'{v,excerpt}'))>0
  and exists(select from public.agent_evidence e where e.finding_id=f.id and e.source_url=panel->>'source_url'
   and position(lower(f.proposal->>'sourceLabel') in lower(e.excerpt))>0),false);
end $spec$;
create function public.qa_review_actionability(kind text,ref uuid)
returns jsonb language plpgsql stable set search_path='' as $gate$
#variable_conflict use_column
declare f public.agent_findings;r public.agent_runs;c public.agent_review_cases;fc public.agent_fipe_mapping_candidates;
 pr public.products;v public.agent_spec_source_validities;d public.agent_spec_documents;m public.catalog_mmvs;
 proof jsonb;status text:='INVESTIGATING';reason text:='UNSUPPORTED_REVIEW_CONTRACT';actions jsonb:='[]';
 agent text;brand text;mid text;yr text;has_evidence boolean:=false;
begin
 if kind='CASE' then
  select * into c from public.agent_review_cases where id=ref;
  if c.id is null then reason:='NOT_FOUND';
  elsif c.status in('APPROVED','REJECTED') then status:='DECIDED';reason:='DECISION_RETAINED';
  elsif exists(select from public.agent_findings where id::text=c.source_ref) then
   select id into ref from public.agent_findings where id::text=c.source_ref;
   return public.qa_review_actionability('FINDING',ref);
  elsif c.case_kind='SPEC_SOURCE_VALIDITY' then
   agent:='SPEC_INTELLIGENCE';
   select * into v from public.agent_spec_source_validities where source_review_case_id=c.id;
   select * into d from public.agent_spec_documents where id=v.source_document_id;
   select * into r from public.agent_runs where id=v.source_run_id;
   select * into pr from public.products where id::text=r.input->>'targetProductId';
   brand:=v.brand;
   if v.status='PENDING' and r.status='COMPLETED' and pr.is_active and pr.mmv_id=v.mmv_id
    and pr.brand=v.brand and pr.model=v.model and pr.version=v.version_label
    and pr.model_year between v.valid_from_my and v.checked_through_my
    and d.source_authority='MANUFACTURER' and d.content_sha256=v.source_scope_sha256
    and c.source_snapshot_fingerprint=d.content_sha256 and r.input->>'pdfSha256'=d.content_sha256
    and (v.section_scope='EQUIPMENT_5_COL' or r.input->>'pdfUrl'=d.source_url)
    and public.qa_commercial_url_allowed(v.brand,d.source_url)
    and exists(select from public.catalog_mmvs where id=v.mmv_id and status='ACTIVE' and market='BR')
    and exists(select from public.catalog_mmv_model_years where mmv_id=v.mmv_id and model_year=pr.model_year and status='ACTIVE')
   then status:='READY';reason:='VERIFIED_SPEC_DOCUMENT';actions:='["ACCEPT","REJECT"]';
   else reason:='SPEC_DOCUMENT_APPLICABILITY_REQUIRED';end if;
  end if;
 elsif kind='FIPE' then
  agent:='FIPE_DISCOVERY';
  select * into fc from public.agent_fipe_mapping_candidates where id=ref;
  select * into m from public.catalog_mmvs where id=fc.mmv_id;brand:=m.brand;
  if fc.id is null then reason:='NOT_FOUND';
  elsif fc.decision in('ACCEPT','REJECT') then status:='DECIDED';reason:='DECISION_RETAINED';
  elsif m.status='ACTIVE' and fc.fipe_code ~ '^[0-9]{6}-[0-9]$' and length(coalesce(fc.fipe_model_label,''))>2
   and fc.source_url ~ '^https://' and fc.evidence is not null and fc.evidence<>'{}'::jsonb
   and exists(select from public.agent_dependency_nodes where node_key='fipe-candidate:'||fc.id and state in('READY','APPLIED'))
   and not public.qa_runtime_fipe_conflict(fc.mmv_id,fc.fipe_code)
  then status:='HUMAN';reason:='FIPE_CORRESPONDENCE_REVIEW';actions:='["ACCEPT","REJECT"]';
  else reason:='FIPE_IDENTITY_OR_DEPENDENCY_EVIDENCE_REQUIRED';end if;
 elsif kind='FINDING' then
  select * into f from public.agent_findings where id=ref;
  select * into r from public.agent_runs where id=f.run_id;agent:=r.agent_type;brand:=coalesce(f.subject->>'brand',r.brand);
  mid:=coalesce(f.subject->>'mmvId',f.proposal->>'mmvId');yr:=coalesce(f.subject->>'modelYear',f.proposal->>'modelYear');
  select exists(select from public.agent_evidence e where e.finding_id=f.id and length(coalesce(e.excerpt,''))>10
   and e.source_url ~ '^https://' and length(coalesce(e.evidence_fingerprint,''))>=16) into has_evidence;
  if f.id is null then reason:='NOT_FOUND';
  elsif exists(select from public.agent_reviews where finding_id=f.id and decision in('ACCEPT','REJECT'))
   or exists(select from public.agent_review_cases where source_ref=f.id::text and status in('APPROVED','REJECTED'))
  then status:='DECIDED';reason:='DECISION_RETAINED';
  elsif r.status is distinct from 'COMPLETED' then reason:='INVESTIGATION_NOT_COMPLETE';
  elsif r.agent_type='FIPE_DISCOVERY' then
   reason:=case when exists(select from public.agent_fipe_mapping_candidates c
    where c.id::text=coalesce(f.proposal->>'candidateId',f.subject->>'candidateId'))
    then 'FIPE_CANDIDATE_OWNS_REVIEW' else 'FIPE_CANDIDATE_EVIDENCE_REQUIRED' end;
  elsif r.agent_type='PRICE_INTELLIGENCE' then
   if f.finding_type not in('NEW_PRICE','PRICE_CHANGE') then reason:='COMMERCIAL_IDENTITY_EVIDENCE_REQUIRED';
   else
    proof:=public.qa_price_review_contract(f.id);
    select * into pr from public.products where id::text=f.subject->>'productId';
    if proof->>'verified'='true' and proof->>'validNow'='true' and f.proposal->>'currencyCode'='BRL'
     and proof->>'observedAmount'=f.proposal->>'amount' and pr.is_active and pr.mmv_id::text=mid
     and pr.model_year::text=yr and (f.subject->>'mmvIdentity' is null or f.subject->>'mmvIdentity'=mid)
     and (f.payload->>'observedAmount' is null or (f.payload->>'observedAmount')::numeric=(f.proposal->>'amount')::numeric)
     and (f.payload->'ambiguityReasons' is null or f.payload->'ambiguityReasons'='[]'::jsonb)
     and (proof#>>'{period,myApplicabilityVerified}'='true' or exists(select from public.catalog_mmv_model_years
      where mmv_id=pr.mmv_id and model_year=pr.model_year and status='ACTIVE'))
     and exists(select from public.catalog_mmvs where id=pr.mmv_id and status='ACTIVE' and market='BR')
     and not exists(select from public.vw_current_product_public_prices where product_id=pr.id and amount=(f.proposal->>'amount')::numeric)
    then status:='READY';reason:='VERIFIED_COMMERCIAL_PRICE';actions:='["ACCEPT","REJECT"]';
    elsif proof#>>'{period,applicability,canConfirm}'='true'
     and jsonb_array_length(coalesce(proof#>'{period,applicability,choices}','[]'))>0
    then status:='HUMAN';reason:='PRICE_MY_CONFIRMATION';actions:='["CONFIRM_MY","REJECT"]';
    else reason:=coalesce(proof->>'reason','COMMERCIAL_EVIDENCE_REQUIRED');end if;
   end if;
  elsif r.agent_type in('PRODUCT_YEAR','MODEL_YEAR') then
   if r.agent_type='PRODUCT_YEAR' and f.finding_type='NEW_PRODUCT_YEAR'
    and f.proposal->>'action'='STAGE_PRODUCT_YEAR' and yr ~ '^20[0-9]{2}$'
    and f.subject->>'modelYear'=f.proposal->>'modelYear' and has_evidence
    and exists(select from public.agent_evidence e where e.finding_id=f.id and e.excerpt ~ ('(^|[^0-9])'||yr||'([^0-9]|$)')
     and (public.qa_commercial_url_allowed(brand,e.source_url) or (e.source_type='FIPE'
      and public.qa_s28l_fipe_year_allowed(mid::uuid,yr::int))))
    and exists(select from public.catalog_mmvs where id::text=mid and status='ACTIVE' and market='BR')
    and not exists(select from public.agent_findings newer join public.agent_runs nr on nr.id=newer.run_id
     where newer.subject_key is not distinct from f.subject_key and newer.created_at>f.created_at
      and nr.agent_type='PRODUCT_YEAR' and nr.status='COMPLETED')
   then status:='READY';reason:='SCOPED_MODEL_YEAR_PROPOSAL';actions:='["ACCEPT","REJECT"]';
   else reason:='LITERAL_MODEL_YEAR_OR_IDENTITY_REQUIRED';end if;
  elsif r.agent_type in('MMV_DISCOVERY','BRAND_CONNECTOR') and f.finding_type in('NEW_MODEL','NEW_VERSION','AMBIGUOUS_MMV') then
   if has_evidence and nullif(btrim(f.subject->>'model'),'') is not null
    and (f.subject->>'productId' is null or exists(select from public.products where id::text=f.subject->>'productId' and is_active and mmv_id is null))
    and coalesce(f.payload->>'reasonCode','')<>'GENERATION_CHANGE_REVIEW'
   then status:='HUMAN';reason:='COMMERCIAL_IDENTITY_OPTIONS';actions:='["RESOLVE_MMV","REJECT"]';
   else reason:='COMMERCIAL_IDENTITY_EVIDENCE_REQUIRED';end if;
  elsif r.agent_type='SPEC_INTELLIGENCE' then
   -- Pilot value contracts are intentionally not broadened to other targets.
   if f.finding_type='UNMATCHED_SPEC' and (lower(r.brand)='ford' or public.qa_review_verified_spec(f.id)) and has_evidence
    and f.payload->>'reasonCode' in('SPEC_NEW','SPEC_AMBIGUOUS') and f.proposal->>'reviewOnly'='true'
    and f.proposal->>'action' in('SPEC_NEW','SPEC_AMBIGUOUS') and f.proposal->>'kind' in('binary','numeric')
    and length(coalesce(f.proposal->>'sourceLabel','')) between 1 and 300
    and exists(select from public.specs where is_active and type=f.proposal->>'kind')
   then status:='HUMAN';reason:='VERIFIED_SPEC_DICTIONARY_OPTIONS';actions:='["CANONICALIZE_SPEC","REJECT"]';
   else reason:='SCOPED_SPEC_EVIDENCE_OR_SUPPORTED_DECISION_REQUIRED';end if;
  end if;
 else raise exception 'INVALID_REVIEW_ENTITY_KIND';end if;
 return jsonb_build_object('revision','ACTIONABLE_REVIEW_V1','status',status,'reason',reason,'actions',actions,
  'agent',agent,'brand',brand,'recovery',case when status='INVESTIGATING' then 'NEW_VERIFIED_SOURCE_OR_CANONICAL_EVIDENCE_THEN_EXISTING_PLANNER' end);
exception when invalid_text_representation or numeric_value_out_of_range then
 return jsonb_build_object('revision','ACTIONABLE_REVIEW_V1','status','INVESTIGATING','reason','MALFORMED_REVIEW_EVIDENCE','actions','[]'::jsonb,
  'agent',agent,'brand',brand,'recovery','VALIDATED_REEXTRACTION');
end $gate$;

create function public.qa_actionable_review_state(kind text,ref uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $state$
declare baseline jsonb;gate jsonb;begin
 baseline:=public.qa_review_state(kind,ref);
 if baseline->>'state'<>'ACTIVE' then return baseline;end if;
 gate:=public.qa_review_actionability(kind,ref);
 return baseline||jsonb_build_object('state',case gate->>'status' when 'INVESTIGATING' then 'INVESTIGATING'
  when 'DECIDED' then 'RESOLVED' else 'ACTIVE' end,'reason',gate->>'reason','actionability',gate);
end $state$;

create function public.qa_review_readiness_tick(p public.qa_execution_policy_revisions)
returns jsonb language plpgsql set search_path='' as $tick$
declare item record;g jsonb;h text;rev integer;changed integer:=0;checked integer:=0;begin
 for item in select q.* from (
  select 'FINDING'::text kind,f.id from public.agent_findings f where f.requires_review
   and public.qa_review_active('FINDING',f.id)
  union all select 'FIPE',c.id from public.agent_fipe_mapping_candidates c where c.decision in('PENDING','DEFER') and public.qa_review_active('FIPE',c.id)
  union all select 'CASE',c.id from public.agent_review_cases c where c.status in('WAITING','POSTPONED')
   and c.case_kind='SPEC_SOURCE_VALIDITY' and public.qa_review_active('CASE',c.id)
 )q left join public.qa_review_readiness s on s.entity_kind=q.kind and s.entity_id=q.id
 order by s.checked_at nulls first,q.kind,q.id limit 4
 loop
  g:=public.qa_review_actionability(item.kind,item.id);h:=md5(g::text||coalesce(case when item.kind='FINDING' then
   (select md5(jsonb_build_array(f.fingerprint,f.subject,f.proposal,public.qa_review_evidence(f),public.qa_review_context(f))::text) from public.agent_findings f where f.id=item.id) end,''));
  if not exists(select from public.qa_review_readiness where entity_kind=item.kind and entity_id=item.id and input_hash=h) then
   insert into public.qa_review_readiness(entity_kind,entity_id,status,reason,contract,input_hash)
    values(item.kind,item.id,g->>'status',g->>'reason',g,h)
    on conflict(entity_kind,entity_id) do update set status=excluded.status,reason=excluded.reason,contract=excluded.contract,
     input_hash=excluded.input_hash,revision=qa_review_readiness.revision+1,checked_at=now() returning revision into rev;
   insert into public.qa_review_readiness_events(entity_kind,entity_id,revision,input_hash,contract) values(item.kind,item.id,rev,h,g);
   changed:=changed+1;
  else update public.qa_review_readiness set checked_at=now() where entity_kind=item.kind and entity_id=item.id;end if;
  checked:=checked+1;
 end loop;
 return jsonb_build_object('checked',checked,'changed',changed,'providerCalls',0,'costUsd',0);
end $tick$;

-- Preserve the deployed definitions and reject concurrent drift.
do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_runtime_normal_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure))<>'6029203ee19bbd229fef077ae3af26f1' then raise exception 'ACTIONABLE_PARALLEL_CHANGE:qa_runtime_normal_qa_s28_paid_plan';end if;
 select pg_get_functiondef('public.qa_runtime_normal_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_runtime_normal_qa_s28_paid_plan(','FUNCTION public.qa_actionable_prev_source_plan(');
end $save$;
do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_s28g_reconcile(qa_execution_policy_revisions)'::regprocedure))<>'a96b762d3dbe23a519c6c55ca7247263' then raise exception 'ACTIONABLE_PARALLEL_CHANGE:qa_s28g_reconcile';end if;
 select pg_get_functiondef('public.qa_s28g_reconcile(qa_execution_policy_revisions)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_s28g_reconcile(','FUNCTION public.qa_actionable_prev_reconcile(');
end $save$;
do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_commercial_source_context(uuid,timestamp with time zone)'::regprocedure))<>'ef4c2beed5cd838aad7c0bdc5dd2ff5e' then raise exception 'ACTIONABLE_PARALLEL_CHANGE:qa_commercial_source_context';end if;
 select pg_get_functiondef('public.qa_commercial_source_context(uuid,timestamp with time zone)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.qa_commercial_source_context(','FUNCTION public.qa_actionable_prev_source_context(');
end $save$;
do $view_guard$ begin if pg_get_viewdef('public.qa_operational_fipe_candidates'::regclass) is distinct from $original_view$ SELECT c.id,
    c.mmv_id,
    c.fipe_code,
    c.fipe_model_label,
    c.provider,
    c.source_url,
    c.match_confidence,
    c.evidence,
    c.decision,
    c.reviewed_by,
    c.reviewed_at,
    c.created_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_fipe_mapping_candidates c
     CROSS JOIN LATERAL ( SELECT qa_review_state('FIPE'::text, c.id) AS v) s);$original_view$ then raise exception 'ACTIONABLE_PARALLEL_VIEW_CHANGE:qa_operational_fipe_candidates';end if;end $view_guard$;
create view public.qa_actionable_prev_fipe_candidates as  SELECT c.id,
    c.mmv_id,
    c.fipe_code,
    c.fipe_model_label,
    c.provider,
    c.source_url,
    c.match_confidence,
    c.evidence,
    c.decision,
    c.reviewed_by,
    c.reviewed_at,
    c.created_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_fipe_mapping_candidates c
     CROSS JOIN LATERAL ( SELECT qa_review_state('FIPE'::text, c.id) AS v) s);
revoke all on public.qa_actionable_prev_fipe_candidates from public,anon,authenticated;
create or replace view public.qa_operational_fipe_candidates as  SELECT c.id,
    c.mmv_id,
    c.fipe_code,
    c.fipe_model_label,
    c.provider,
    c.source_url,
    c.match_confidence,
    c.evidence,
    c.decision,
    c.reviewed_by,
    c.reviewed_at,
    c.created_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_fipe_mapping_candidates c
     CROSS JOIN LATERAL ( SELECT qa_actionable_review_state('FIPE'::text, c.id) AS v) s);
do $view_guard$ begin if pg_get_viewdef('public.qa_operational_review_cases'::regclass) is distinct from $original_view$ SELECT c.id,
    c.scope_key,
    c.case_kind,
    c.source_kind,
    c.source_ref,
    c.source_snapshot_fingerprint,
    c.source_observed_at,
    c.status,
    c.revision,
    c.created_at,
    c.updated_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_review_cases c
     CROSS JOIN LATERAL ( SELECT qa_review_state('CASE'::text, c.id) AS v) s);$original_view$ then raise exception 'ACTIONABLE_PARALLEL_VIEW_CHANGE:qa_operational_review_cases';end if;end $view_guard$;
create view public.qa_actionable_prev_review_cases as  SELECT c.id,
    c.scope_key,
    c.case_kind,
    c.source_kind,
    c.source_ref,
    c.source_snapshot_fingerprint,
    c.source_observed_at,
    c.status,
    c.revision,
    c.created_at,
    c.updated_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_review_cases c
     CROSS JOIN LATERAL ( SELECT qa_review_state('CASE'::text, c.id) AS v) s);
revoke all on public.qa_actionable_prev_review_cases from public,anon,authenticated;
create or replace view public.qa_operational_review_cases as  SELECT c.id,
    c.scope_key,
    c.case_kind,
    c.source_kind,
    c.source_ref,
    c.source_snapshot_fingerprint,
    c.source_observed_at,
    c.status,
    c.revision,
    c.created_at,
    c.updated_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_review_cases c
     CROSS JOIN LATERAL ( SELECT qa_actionable_review_state('CASE'::text, c.id) AS v) s);
do $view_guard$ begin if pg_get_viewdef('public.qa_operational_review_findings'::regclass) is distinct from $original_view$ SELECT f.id,
    f.run_id,
    f.finding_type,
    f.fingerprint,
    f.subject_key,
    f.title,
    f.summary,
    f.confidence,
    f.requires_review,
    f.subject,
    f.proposal,
    f.payload,
    f.created_at,
    f.updated_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_findings f
     CROSS JOIN LATERAL ( SELECT qa_review_state('FINDING'::text, f.id) AS v) s);$original_view$ then raise exception 'ACTIONABLE_PARALLEL_VIEW_CHANGE:qa_operational_review_findings';end if;end $view_guard$;
create view public.qa_actionable_prev_review_findings as  SELECT f.id,
    f.run_id,
    f.finding_type,
    f.fingerprint,
    f.subject_key,
    f.title,
    f.summary,
    f.confidence,
    f.requires_review,
    f.subject,
    f.proposal,
    f.payload,
    f.created_at,
    f.updated_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_findings f
     CROSS JOIN LATERAL ( SELECT qa_review_state('FINDING'::text, f.id) AS v) s);
revoke all on public.qa_actionable_prev_review_findings from public,anon,authenticated;
create or replace view public.qa_operational_review_findings as  SELECT f.id,
    f.run_id,
    f.finding_type,
    f.fingerprint,
    f.subject_key,
    f.title,
    f.summary,
    f.confidence,
    f.requires_review,
    f.subject,
    f.proposal,
    f.payload,
    f.created_at,
    f.updated_at,
    (s.v ->> 'state'::text) AS operational_state,
    (s.v ->> 'reason'::text) AS operational_reason
   FROM (agent_findings f
     CROSS JOIN LATERAL ( SELECT qa_actionable_review_state('FINDING'::text, f.id) AS v) s);
CREATE OR REPLACE FUNCTION public.qa_runtime_normal_qa_s28_paid_plan(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b text;j public.agent_jobs;fingerprint text;begin
 update public.agent_jobs set status='CANCELLED',completed_at=now(),updated_at=now(),error='{"code":"STALE_COMMERCIAL_POLICY"}'
  where status='QUEUED' and input->>'provider'='commercial-source' and input->>'revision' is distinct from p.version::text;
 if p.paused or p.mode<>'SUPERVISED' or public.qa_runtime_queue_busy(p) then return;end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 if p.version<>(select max(version) from public.qa_execution_policy_revisions)
  or public.qa_runtime_queue_busy(p) then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' order by key loop
  if public.qa_s28_brand_policy_reason(p,b,'PRICE_INTELLIGENCE',false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  fingerprint:=md5(jsonb_build_array('COMMERCIAL_SOURCE_V1',b,
  exists(select from public.qa_review_readiness where status='INVESTIGATING' and public.qa_s28f_key(contract->>'brand')=b and reason<>'FIPE_CANDIDATE_OWNS_REVIEW' and public.qa_review_active(entity_kind,entity_id)),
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
      and prior.input->>'reviewStorageRevision'='EXCERPT_1000_V1' and (prior.created_at>now()-interval '1 hour' or not public.qa_runtime_source_retry_allowed(prior))))) then continue;end if;
  j.id:=gen_random_uuid();j.job_type:='SOURCE_MONITOR';j.market:='BR';j.brand:=b;j.created_by:=p.actor_id;
  j.input:=jsonb_build_object('provider','commercial-source','revision',p.version,'maximumProviderCalls',0,'maximumUsd',0,
    'evidenceVersion',fingerprint,'reviewStorageRevision','EXCERPT_1000_V1','retryOfJob',
    (select prior.id from public.agent_jobs prior where prior.brand=b and prior.input->>'provider'='commercial-source'
      and prior.status='FAILED' and prior.input->>'evidenceVersion'=fingerprint order by prior.created_at desc limit 1),'origin','PRICE_ADAPTIVE_SOURCE_RECOVERY');
  if not public.qa_commercial_source_allowed(p,j) then continue;end if;
  insert into public.agent_jobs(id,job_type,market,brand,created_by,input)
  values(j.id,j.job_type,j.market,j.brand,j.created_by,j.input);
  update public.qa_review_readiness set recovery_job_id=j.id where status='INVESTIGATING'
   and public.qa_s28f_key(contract->>'brand')=b and public.qa_review_active(entity_kind,entity_id);
  return;
 end loop;
 perform public.qa_commercial_previous_qa_s28_paid_plan(p);
end $function$
;
create or replace function public.qa_s28g_reconcile(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $reconcile$
begin
 perform public.qa_review_readiness_tick(p);
 perform public.qa_actionable_prev_reconcile(p);
end $reconcile$;

create or replace function public.qa_commercial_source_context(p_job uuid,p_claimed timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $sources$
declare result jsonb;b text;extra jsonb;begin
 result:=public.qa_actionable_prev_source_context(p_job,p_claimed);b:=result->>'brand';
 select coalesce(jsonb_agg(jsonb_build_object('url',url,'category','MODEL_PAGE') order by priority,recent desc,url),'[]') into extra from(
  select e.source_url url,min(case when f.finding_type in('NEW_PRICE','PRICE_CHANGE') then 0 else 1 end) priority,max(f.created_at) recent from public.qa_review_readiness s
  join public.agent_findings f on s.entity_kind='FINDING' and f.id=s.entity_id
  join public.agent_evidence e on e.finding_id=f.id
  where s.status='INVESTIGATING' and public.qa_s28f_key(s.contract->>'brand')=public.qa_s28f_key(b)
   and public.qa_commercial_url_allowed(b,e.source_url)
  group by e.source_url order by priority,recent desc,e.source_url limit 4
 ) targets;
 -- Prioritize unresolved sources without losing original official index seeds.
 result:=jsonb_set(result,'{seeds}',coalesce((select jsonb_agg(x order by first_seen) from(
  select distinct on(v->>'url') v x,n first_seen from jsonb_array_elements(extra||(result->'seeds')) with ordinality a(v,n)
  order by v->>'url',n)q),'[]'));
 return result;
end $sources$;

create view public.qa_review_investigations with(security_invoker=true) as
 with eligible_findings as materialized (
  select f.*,r.agent_type,r.brand run_brand from public.agent_findings f join public.agent_runs r on r.id=f.run_id
  where f.requires_review and public.qa_review_active('FINDING',f.id)
 ), gated_findings as materialized (
  select f.*,coalesce(s.contract,public.qa_review_actionability('FINDING',f.id)) gate from eligible_findings f
  left join public.qa_review_readiness s on s.entity_kind='FINDING' and s.entity_id=f.id
 ), eligible_fipe as materialized (
  select fc.*,m.brand,m.model,m.official_version_label from public.agent_fipe_mapping_candidates fc
  join public.catalog_mmvs m on m.id=fc.mmv_id where public.qa_review_active('FIPE',fc.id)
 ), gated_fipe as materialized (
  select fc.*,coalesce(s.contract,public.qa_review_actionability('FIPE',fc.id)) gate from eligible_fipe fc
  left join public.qa_review_readiness s on s.entity_kind='FIPE' and s.entity_id=fc.id
 ), eligible_cases as materialized (
  select c.id,c.created_at,v.brand,v.model,v.version_label,v.source_run_id
  from public.agent_review_cases c join public.agent_spec_source_validities v on v.source_review_case_id=c.id
  where c.case_kind='SPEC_SOURCE_VALIDITY' and public.qa_review_active('CASE',c.id)
 ), gated_cases as materialized (
  select c.*,coalesce(s.contract,public.qa_review_actionability('CASE',c.id)) gate from eligible_cases c
  left join public.qa_review_readiness s on s.entity_kind='CASE' and s.entity_id=c.id
 )
 select f.id entity_id,'FINDING'::text entity_kind,f.agent_type agent,coalesce(f.subject->>'brand',f.run_brand) brand,
  f.subject->>'model' model,coalesce(f.subject->>'officialVersionLabel',f.subject->>'version','') version,
  f.title,coalesce(j.run_id,f.run_id) run_id,f.created_at observed_at,f.gate->>'reason' reason,f.gate->>'recovery' recovery,
  s.revision,s.checked_at
 from gated_findings f left join public.qa_review_readiness s on s.entity_kind='FINDING' and s.entity_id=f.id
 left join public.agent_jobs j on j.id=s.recovery_job_id
 where f.gate->>'status'='INVESTIGATING' and f.gate->>'reason'<>'FIPE_CANDIDATE_OWNS_REVIEW'
 union all
 select fc.id,'FIPE','FIPE_DISCOVERY',fc.brand,fc.model,fc.official_version_label,'Correspondência FIPE',null::uuid,
  fc.created_at,fc.gate->>'reason',fc.gate->>'recovery',s.revision,s.checked_at
 from gated_fipe fc left join public.qa_review_readiness s on s.entity_kind='FIPE' and s.entity_id=fc.id
 where fc.gate->>'status'='INVESTIGATING'
 union all
 select c.id,'CASE','SPEC_INTELLIGENCE',c.brand,c.model,c.version_label,'Aplicabilidade de documento',c.source_run_id,
  c.created_at,c.gate->>'reason',c.gate->>'recovery',s.revision,s.checked_at
 from gated_cases c left join public.qa_review_readiness s on s.entity_kind='CASE' and s.entity_id=c.id
 where c.gate->>'status'='INVESTIGATING';
revoke all on public.qa_review_investigations from public,anon,authenticated;
grant select on public.qa_review_investigations to service_role;

create view public.qa_review_completed_decisions with(security_invoker=true) as
 select v.id,f.id finding_id,f.run_id,r.agent_type agent,coalesce(f.subject->>'brand',r.brand) brand,
  f.subject->>'model' model,coalesce(f.subject->>'officialVersionLabel',f.subject->>'version','') version,
  f.title,v.decision,v.created_at decided_at
 from public.agent_reviews v join public.agent_findings f on f.id=v.finding_id join public.agent_runs r on r.id=f.run_id
 where v.decision in('ACCEPT','REJECT')
 union all
 select d.id,f.id,f.run_id,r.agent_type,coalesce(f.subject->>'brand',r.brand),f.subject->>'model',
  coalesce(f.subject->>'officialVersionLabel',f.subject->>'version',''),f.title,
  case when d.action='DISMISS' then 'REJECT' else 'ACCEPT' end,d.created_at
 from public.qa_mmv_resolution_decisions d join public.agent_findings f on f.id=d.finding_id join public.agent_runs r on r.id=f.run_id
 union all
 select fc.id,(select f.id from public.agent_findings f where f.proposal->>'candidateId'=fc.id::text order by f.created_at desc limit 1),
  null::uuid,'FIPE_DISCOVERY',m.brand,m.model,m.official_version_label,fc.fipe_model_label,fc.decision,fc.reviewed_at
 from public.agent_fipe_mapping_candidates fc join public.catalog_mmvs m on m.id=fc.mmv_id
 where fc.decision in('ACCEPT','REJECT') and fc.reviewed_at is not null
 union all
 select e.id,f.id,coalesce(f.run_id,v.source_run_id),coalesce(r.agent_type,'SPEC_INTELLIGENCE'),
  coalesce(f.subject->>'brand',v.brand,r.brand),coalesce(f.subject->>'model',v.model),
  coalesce(f.subject->>'officialVersionLabel',f.subject->>'version',v.version_label),
  coalesce(f.title,'Aplicabilidade de documento'),case when e.resulting_status='APPROVED' then 'ACCEPT' else 'REJECT' end,e.created_at
 from public.agent_decision_events e join public.agent_review_cases c on c.id=e.case_id
 left join public.agent_findings f on f.id::text=c.source_ref
 left join public.agent_spec_source_validities v on v.source_review_case_id=c.id
 left join public.agent_runs r on r.id=coalesce(f.run_id,v.source_run_id)
 where e.resulting_status in('APPROVED','REJECTED');
revoke all on public.qa_review_completed_decisions from public,anon,authenticated;
grant select on public.qa_review_completed_decisions to service_role;

create function public.qa_review_actionability_batch(items jsonb)
returns jsonb language sql stable set search_path='' as $batch$
 select coalesce(jsonb_agg(jsonb_build_object('kind',i->>'kind','id',i->>'id',
  'contract',public.qa_review_actionability(i->>'kind',(i->>'id')::uuid))),'[]')
 from (select v i from jsonb_array_elements(items) v limit 100)t
$batch$;

do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.s27_canonicalize_spec_finding(uuid,text,bigint,uuid)'::regprocedure))<>'f0f8f20cc62630f69038c0a11846c92d' then raise exception 'ACTIONABLE_PARALLEL_CHANGE:s27_canonicalize_spec_finding';end if;
 select pg_get_functiondef('public.s27_canonicalize_spec_finding(uuid,text,bigint,uuid)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.s27_canonicalize_spec_finding(','FUNCTION public.qa_actionable_prev_spec_alias(');
end $save$;
CREATE OR REPLACE FUNCTION public.s27_canonicalize_spec_finding(p_finding uuid, p_fingerprint text, p_target_spec bigint, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare f public.agent_findings; r public.agent_runs; target public.specs;
 v_case public.agent_review_cases; v_event uuid;
 v_label text;v_key text;v_category text;v_existing bigint;
begin
 if p_actor is null or p_finding is null or p_fingerprint is null or p_target_spec is null
 then raise exception 'SPEC_REVIEW_INVALID_ARGUMENTS';end if;
 select * into f from public.agent_findings where id=p_finding;
 if not found or f.fingerprint is distinct from p_fingerprint or
    f.finding_type<>'UNMATCHED_SPEC' or
    f.payload->>'reasonCode' not in ('SPEC_NEW','SPEC_AMBIGUOUS') or
    f.proposal->>'action' not in ('SPEC_NEW','SPEC_AMBIGUOUS') or
    f.proposal->>'reviewOnly'<>'true'
 then raise exception 'SPEC_REVIEW_STALE_FINDING';end if;
 select * into r from public.agent_runs where id=f.run_id;
 if not found or r.agent_type<>'SPEC_INTELLIGENCE' or r.status<>'COMPLETED'
    or r.market<>'BR' or (lower(r.brand)<>'ford' and not public.qa_review_verified_spec(f.id))
 then raise exception 'SPEC_REVIEW_UNVERIFIED_RUN';end if;
 select * into target from public.specs where id=p_target_spec and is_active=true;
 if not found or target.type not in ('numeric','binary')
    or target.type is distinct from f.proposal->>'kind'
 then raise exception 'SPEC_REVIEW_TYPE_MISMATCH';end if;
 v_label:=nullif(btrim(f.proposal->>'sourceLabel'),'');
 if v_label is null or length(v_label)>300 then
   raise exception 'SPEC_REVIEW_LABEL_INVALID';end if;
 v_key:=pg_catalog.regexp_replace(pg_catalog.lower(v_label),'[[:space:]]+',' ','g');
 v_category:=coalesce(nullif(btrim(target.spec_set),''),'GENERAL');
 select a.target_spec_id into v_existing from public.spec_field_aliases a
  where a.locale='pt-BR' and a.source_context_key=public.qa_s28f_key(r.brand)
   and a.value_type=target.type and a.alias_key=v_key and a.status='CONFIRMED'
  limit 1;
 if v_existing is not null then
   if v_existing=p_target_spec then
     return pg_catalog.jsonb_build_object('status','ALREADY_MAPPED','specCode',target.code);
   else raise exception 'SPEC_REVIEW_ALIAS_CONFLICT';end if;
 end if;
 insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,
   source_snapshot_fingerprint,source_observed_at,status)
 values('s27:spec:'||f.id::text,f.payload->>'reasonCode',
   'AGENT_PLATFORM',f.id::text,f.fingerprint,f.created_at,'WAITING')
 on conflict(scope_key) do nothing;
 select * into v_case from public.agent_review_cases
  where scope_key='s27:spec:'||f.id::text for update;
 if v_case.status<>'WAITING' or v_case.source_snapshot_fingerprint<>f.fingerprint then
   raise exception 'SPEC_REVIEW_CASE_NOT_WAITING';end if;
 insert into public.agent_decision_events(
   case_id,prior_case_revision,snapshot_fingerprint,action,resulting_status,
   actor_id,idempotency_key,canonical_kind,canonical_target_ref,effect_receipt,note
 ) values(
   v_case.id,v_case.revision,f.fingerprint,'MERGE','APPROVED',p_actor,
   's27:spec-alias:'||f.id::text,'SPEC_FIELD',p_target_spec::text,
   pg_catalog.jsonb_build_object('findingId',f.id,'targetSpecCode',target.code,'sourceLabel',v_label),
   'Alias aprovado manualmente na fila Specs de QA'
 ) returning id into v_event;
 insert into public.spec_field_aliases(
   locale,category_key,source_context_key,value_type,alias,alias_key,
   target_spec_id,target_scale_family_id,decision_event_id,source_reference,status
 ) values(
   'pt-BR',v_category,public.qa_s28f_key(r.brand),target.type,v_label,v_key,
   target.id,null,v_event,coalesce(f.payload->>'sourceUrl',f.id::text),'CONFIRMED'
 );
 update public.agent_review_cases set status='APPROVED',revision=revision+1,updated_at=now()
   where id=v_case.id;
 insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
 values(f.id,'ACCEPT','Alias canônico vinculado: '||target.code,p_actor);
 return pg_catalog.jsonb_build_object('status','APPROVED','specCode',target.code,'alias',v_label);
end;$function$
;
do $save$ declare d text;begin
 if md5(pg_get_functiondef('public.s27_decide_spec_finding(uuid,text,text,uuid)'::regprocedure))<>'141b449b5946e3a3164b66451cb3a02c' then raise exception 'ACTIONABLE_PARALLEL_CHANGE:s27_decide_spec_finding';end if;
 select pg_get_functiondef('public.s27_decide_spec_finding(uuid,text,text,uuid)'::regprocedure) into d;
 execute replace(d,'FUNCTION public.s27_decide_spec_finding(','FUNCTION public.qa_actionable_prev_spec_decision(');
end $save$;
CREATE OR REPLACE FUNCTION public.s27_decide_spec_finding(p_finding uuid, p_fingerprint text, p_decision text, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare f public.agent_findings;r public.agent_runs;v_prev text;
begin
 if p_actor is null or p_decision not in ('REJECT','DEFER') then
  raise exception 'SPEC_DECISION_INVALID';end if;
 select * into f from public.agent_findings where id=p_finding;
 if not found or f.fingerprint is distinct from p_fingerprint or
    f.finding_type<>'UNMATCHED_SPEC' or
    f.payload->>'reasonCode' not in ('SPEC_NEW','SPEC_AMBIGUOUS')
 then raise exception 'SPEC_DECISION_STALE';end if;
 select * into r from public.agent_runs where id=f.run_id;
 if not found or r.agent_type<>'SPEC_INTELLIGENCE' or r.status<>'COMPLETED' or
    (lower(r.brand)<>'ford' and not public.qa_review_verified_spec(f.id)) or r.market<>'BR'
 then raise exception 'SPEC_DECISION_RUN_INVALID';end if;
 select decision into v_prev from public.agent_reviews
  where finding_id=f.id order by created_at desc,id desc limit 1;
 if v_prev='ACCEPT' then raise exception 'SPEC_ALREADY_CANONICALIZED';end if;
 if v_prev is distinct from p_decision then
  insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
   values(f.id,p_decision,'Decisão supervisionada no finding de especificação',p_actor);
 end if;
 return pg_catalog.jsonb_build_object('status',p_decision);
end;$function$
;
do $acl$ declare item record;begin
 for item in select oid::regprocedure sig from pg_proc where pronamespace='public'::regnamespace
  and (proname like 'qa_actionable_%' or proname in('qa_review_actionability','qa_review_readiness_tick','qa_review_actionability_batch','qa_review_verified_spec'))
 loop
  execute format('revoke all on function %s from public,anon,authenticated',item.sig);
  execute format('grant execute on function %s to service_role',item.sig);
 end loop;
end $acl$;





-- Backfill only the readiness journal. No jobs, decisions, canonical changes or provider calls.
do $backfill$ declare p public.qa_execution_policy_revisions;i integer;begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 for i in 1..16 loop perform public.qa_review_readiness_tick(p);end loop;
end $backfill$;
