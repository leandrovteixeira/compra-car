-- QA only. Redeploy prior Web/Worker first. Retain every decision and readiness event.
begin;
set local lock_timeout='3s';
do $restore_receipt$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_price_my_hash(uuid)'::regprocedure))<>'a85bfc8a07b43c9fe2d0d2a22dbd5339' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:qa_price_my_hash';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_price_my_hash';
 execute replace(d,'FUNCTION public.qa_actionable_prev_price_my_hash(','FUNCTION public.qa_price_my_hash(');
 if md5(pg_get_functiondef('public.qa_price_my_hash(uuid)'::regprocedure))<>'bee340a28fc83d8deaeb8b4eb18ad049' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:qa_price_my_hash';end if;
end $restore_receipt$;

do $restore_receipt$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_price_my_work(uuid,integer)'::regprocedure))<>'19dfc597f299d88dd322b8d8b2a23a1a' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:qa_price_my_work';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_price_my_work';
 execute replace(d,'FUNCTION public.qa_actionable_prev_price_my_work(','FUNCTION public.qa_price_my_work(');
 if md5(pg_get_functiondef('public.qa_price_my_work(uuid,integer)'::regprocedure))<>'e98218170089b60650e01804318d4e24' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:qa_price_my_work';end if;
end $restore_receipt$;

do $restore$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_commercial_source_context(uuid,timestamp with time zone)'::regprocedure))<>'fd5ef39f256cd9c7b87e5d9b56ad3095' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:qa_commercial_source_context';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_source_context';
 execute replace(d,'FUNCTION public.qa_actionable_prev_source_context(','FUNCTION public.qa_commercial_source_context(');
 if md5(pg_get_functiondef('public.qa_commercial_source_context(uuid,timestamp with time zone)'::regprocedure))<>'ef4c2beed5cd838aad7c0bdc5dd2ff5e' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:qa_commercial_source_context';end if;
end $restore$;
do $restore$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_runtime_normal_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure))<>'ab710e2f329c2003b379bcc974833917' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:qa_runtime_normal_qa_s28_paid_plan';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_source_plan';
 execute replace(d,'FUNCTION public.qa_actionable_prev_source_plan(','FUNCTION public.qa_runtime_normal_qa_s28_paid_plan(');
 if md5(pg_get_functiondef('public.qa_runtime_normal_qa_s28_paid_plan(qa_execution_policy_revisions)'::regprocedure))<>'6029203ee19bbd229fef077ae3af26f1' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:qa_runtime_normal_qa_s28_paid_plan';end if;
end $restore$;
do $restore$ declare d text;begin
 if md5(pg_get_functiondef('public.qa_s28g_reconcile(qa_execution_policy_revisions)'::regprocedure))<>'a05992137b0b117c356fc6f38c2a08f9' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:qa_s28g_reconcile';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_reconcile';
 execute replace(d,'FUNCTION public.qa_actionable_prev_reconcile(','FUNCTION public.qa_s28g_reconcile(');
 if md5(pg_get_functiondef('public.qa_s28g_reconcile(qa_execution_policy_revisions)'::regprocedure))<>'a96b762d3dbe23a519c6c55ca7247263' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:qa_s28g_reconcile';end if;
end $restore$;
do $restore$ declare d text;begin
 if md5(pg_get_functiondef('public.s27_canonicalize_spec_finding(uuid,text,bigint,uuid)'::regprocedure))<>'33a8410e5bc8ce8636f61e8e44cbd14f' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:s27_canonicalize_spec_finding';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_spec_alias';
 execute replace(d,'FUNCTION public.qa_actionable_prev_spec_alias(','FUNCTION public.s27_canonicalize_spec_finding(');
 if md5(pg_get_functiondef('public.s27_canonicalize_spec_finding(uuid,text,bigint,uuid)'::regprocedure))<>'f0f8f20cc62630f69038c0a11846c92d' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:s27_canonicalize_spec_finding';end if;
end $restore$;
do $restore$ declare d text;begin
 if md5(pg_get_functiondef('public.s27_decide_spec_finding(uuid,text,text,uuid)'::regprocedure))<>'010060d0ec78e433b1bcd74fb194f3bf' then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_CHANGE:s27_decide_spec_finding';end if;
 select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_actionable_prev_spec_decision';
 execute replace(d,'FUNCTION public.qa_actionable_prev_spec_decision(','FUNCTION public.s27_decide_spec_finding(');
 if md5(pg_get_functiondef('public.s27_decide_spec_finding(uuid,text,text,uuid)'::regprocedure))<>'141b449b5946e3a3164b66451cb3a02c' then raise exception 'ACTIONABLE_ROLLBACK_MISMATCH:s27_decide_spec_finding';end if;
end $restore$;
do $view$ begin if pg_get_viewdef('public.qa_operational_fipe_candidates'::regclass) is distinct from $applied_view$ SELECT c.id,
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
     CROSS JOIN LATERAL ( SELECT qa_actionable_review_state('FIPE'::text, c.id) AS v) s);$applied_view$ then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_VIEW_CHANGE:qa_operational_fipe_candidates';end if;end $view$;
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
     CROSS JOIN LATERAL ( SELECT qa_review_state('FIPE'::text, c.id) AS v) s);
do $view$ begin if pg_get_viewdef('public.qa_operational_review_cases'::regclass) is distinct from $applied_view$ SELECT c.id,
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
     CROSS JOIN LATERAL ( SELECT qa_actionable_review_state('CASE'::text, c.id) AS v) s);$applied_view$ then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_VIEW_CHANGE:qa_operational_review_cases';end if;end $view$;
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
     CROSS JOIN LATERAL ( SELECT qa_review_state('CASE'::text, c.id) AS v) s);
do $view$ begin if pg_get_viewdef('public.qa_operational_review_findings'::regclass) is distinct from $applied_view$ SELECT f.id,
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
     CROSS JOIN LATERAL ( SELECT qa_actionable_review_state('FINDING'::text, f.id) AS v) s);$applied_view$ then raise exception 'ACTIONABLE_ROLLBACK_PARALLEL_VIEW_CHANGE:qa_operational_review_findings';end if;end $view$;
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
     CROSS JOIN LATERAL ( SELECT qa_review_state('FINDING'::text, f.id) AS v) s);
-- Do not delete readiness/events or undo human decisions, catalog, budgets or history.
commit;
