-- AUTOMATED SQL REGRESSION ONLY. Fixtures and ledger copies are rolled back.
create temp table resolved_before as select public.qa_review_archive_snapshot() snapshot;
create function pg_temp.clone_gap(p_patch jsonb default '{}',p_new_evidence boolean default false) returns uuid language plpgsql as $$
declare fid uuid:=gen_random_uuid();v jsonb;r record;
begin
 select to_jsonb(f) into v from public.agent_findings f where id='43003708-0fac-45e5-8402-6c43d9d916aa';
 v:=v||p_patch||jsonb_build_object('id',fid,'fingerprint',md5(fid::text));
 insert into public.agent_findings select (jsonb_populate_record(null::public.agent_findings,v)).*;
 insert into public.qa_review_assessment_contexts select (jsonb_populate_record(null::public.qa_review_assessment_contexts,to_jsonb(c)||jsonb_build_object('finding_id',fid,'canonical_resolved',true))).*
 from public.qa_review_assessment_contexts c where finding_id='43003708-0fac-45e5-8402-6c43d9d916aa'
 on conflict(finding_id) do update set canonical_resolved=true;
 for r in select * from public.agent_evidence where finding_id='43003708-0fac-45e5-8402-6c43d9d916aa' loop
  insert into public.agent_evidence select (jsonb_populate_record(null::public.agent_evidence,to_jsonb(r)||jsonb_build_object('id',gen_random_uuid(),'finding_id',fid,
   'evidence_fingerprint',case when p_new_evidence then md5(fid::text)||md5(r.id::text) else r.evidence_fingerprint end))).*;
 end loop;
 return fid;
end $$;

create function pg_temp.copy_decision(p_action text) returns uuid language plpgsql as $$
declare fid uuid;cid uuid:=gen_random_uuid();eid uuid:=gen_random_uuid();did uuid:=gen_random_uuid();fp text;fixture_receipt jsonb;
begin
 fid:=pg_temp.clone_gap(jsonb_build_object('created_at',clock_timestamp()));
 select fingerprint into fp from public.agent_findings where id=fid;
 select d.receipt||jsonb_build_object('decisionId',did,'findingId',fid,'action',p_action,'mmvId',case when p_action='REJECT' then null else d.mmv_id end)
 into fixture_receipt from public.qa_mmv_resolution_decisions d where id='18e9a8e5-1d5e-4f60-b6ce-01af7e438ac9';
 insert into public.agent_review_cases select (jsonb_populate_record(null::public.agent_review_cases,to_jsonb(c)||jsonb_build_object(
  'id',cid,'scope_key','CONTROLLED-ROLLBACK:'||fid,'source_ref',fid::text,'source_snapshot_fingerprint',fp,'status','WAITING','revision',1))).*
 from public.agent_review_cases c where id='1ddcef6e-715b-4e11-a24d-80faf1441e49';
 insert into public.agent_decision_events select (jsonb_populate_record(null::public.agent_decision_events,to_jsonb(e)||jsonb_build_object(
  'id',eid,'case_id',cid,'snapshot_fingerprint',fp,'prior_case_revision',1,'idempotency_key',did::text,
  'action',case when p_action='REJECT' then 'REJECT' else 'APPROVE' end,'resulting_status',case when p_action='REJECT' then 'REJECTED' else 'APPROVED' end,
  'canonical_target_ref',case when p_action='REJECT' then null else e.canonical_target_ref end,'effect_receipt',fixture_receipt))).*
 from public.agent_decision_events e where id='36205a6e-74fe-471b-b82a-6a29b756eac0';
 update public.agent_review_cases set status=case when p_action='REJECT' then 'REJECTED' else 'APPROVED' end,revision=2 where id=cid;
 insert into public.qa_mmv_resolution_decisions select (jsonb_populate_record(null::public.qa_mmv_resolution_decisions,to_jsonb(d)||jsonb_build_object(
  'id',did,'idempotency_key',gen_random_uuid(),'finding_id',fid,'finding_fingerprint',fp,'case_id',cid,'event_id',eid,'action',p_action,
  'created_at',clock_timestamp(),'mmv_id',case when p_action='REJECT' then null else d.mmv_id end,'receipt',fixture_receipt))).*
 from public.qa_mmv_resolution_decisions d where id='18e9a8e5-1d5e-4f60-b6ce-01af7e438ac9';
 return fid;
end $$;

do $test$
declare fid uuid;row jsonb;before_snapshot jsonb;after_snapshot jsonb;n int;
begin
 if public.qa_mmv_legacy_obligation_resolution('43003708-0fac-45e5-8402-6c43d9d916aa')->>'status'<>'APPROVED'
  or public.qa_review_state('FINDING','43003708-0fac-45e5-8402-6c43d9d916aa')->>'state'<>'RESOLVED'
  then raise exception 'OLD_OBLIGATION_STILL_PENDING';end if;
 if exists(select from public.qa_operational_review_findings where id in('43003708-0fac-45e5-8402-6c43d9d916aa','2e84e5ba-c07e-4828-a422-4ab0f20cfcbd') and operational_state='ACTIVE')
  then raise exception 'ACTIVE_VIEW_LEAK';end if;
 select count(*) into n from public.qa_mmv_operational_resolutions(array['43003708-0fac-45e5-8402-6c43d9d916aa','2e84e5ba-c07e-4828-a422-4ab0f20cfcbd']::uuid[]) where status='APPROVED';
 if n<>2 then raise exception 'BOTH_FINDINGS_NOT_RESOLVED';end if;
 fid:=pg_temp.clone_gap();
 if public.qa_mmv_legacy_obligation_resolution(fid)->>'status'<>'APPROVED' then raise exception 'EQUIVALENT_COPY_NOT_RESOLVED';end if;
 fid:=pg_temp.clone_gap(jsonb_build_object('created_at',clock_timestamp()));
 if public.qa_mmv_legacy_obligation_resolution(fid) is not null or public.qa_review_state('FINDING',fid)->>'state'<>'ACTIVE'
  then raise exception 'NEWER_CONFLICT_HIDDEN';end if;
 fid:=pg_temp.clone_gap('{}',true);
 if public.qa_mmv_legacy_obligation_resolution(fid) is not null or public.qa_review_state('FINDING',fid)->>'state'<>'ACTIVE'
  then raise exception 'NEW_EVIDENCE_HIDDEN';end if;
 select to_jsonb(f.subject)||'{"productId":"100"}'::jsonb into row from public.agent_findings f where id='43003708-0fac-45e5-8402-6c43d9d916aa';
 fid:=pg_temp.clone_gap(jsonb_build_object('subject',row,'subject_key','legacy-product:100'));
 if public.qa_mmv_legacy_obligation_resolution(fid) is not null then raise exception 'OTHER_PRODUCT_RESOLVED';end if;
 fid:=pg_temp.clone_gap('{"finding_type":"NEW_VERSION"}');
 if public.qa_mmv_legacy_obligation_resolution(fid) is not null then raise exception 'INDEPENDENT_OBLIGATION_RESOLVED';end if;
 fid:=pg_temp.clone_gap('{"payload":{"reasonCode":"LEGACY_PRODUCT_IDENTITY_GAP","structuredCandidate":{"officialVersionLabel":"DIFFERENT"}}}');
 if public.qa_mmv_legacy_obligation_resolution(fid) is not null then raise exception 'MATERIAL_CONTEXT_RESOLVED';end if;
 fid:=pg_temp.copy_decision('CREATE');
 if not exists(select from public.qa_mmv_operational_resolutions(array[fid]) where status='APPROVED') then raise exception 'CREATE_STATUS_WRONG';end if;
 fid:=pg_temp.copy_decision('REJECT');
 if not exists(select from public.qa_mmv_operational_resolutions(array[fid]) where status='REJECTED') then raise exception 'REJECT_STATUS_WRONG';end if;
 if public.qa_review_state('FINDING','5e39b5e3-2564-4113-be94-308e571f1c0d')->>'state'<>'ARCHIVED' then raise exception 'ARCHIVE_AFFECTED';end if;
 select snapshot into before_snapshot from pg_temp.resolved_before;after_snapshot:=public.qa_review_archive_snapshot();
 if exists(select from jsonb_each(before_snapshot) b where b.key in('products','product_specs','product_public_prices','catalog_mmvs','catalog_mmv_model_years','catalog_mmv_fipe_mappings','qa_execution_policy_revisions','agent_ai_usage_events','agent_spend_reservations') and b.value is distinct from after_snapshot->b.key)
  then raise exception 'PROTECTED_DATA_CHANGED';end if;
 if has_function_privilege('anon','public.qa_mmv_operational_resolutions(uuid[])','execute') or has_function_privilege('authenticated','public.qa_mmv_legacy_obligation_resolution(uuid)','execute')
  then raise exception 'ACL_LEAK';end if;
end $test$;
select jsonb_build_object('kind','AUTOMATED_ROLLBACK_REGRESSION','result','PASS','committed',false,'noProductOrMmvWrites',true,
 'cases',jsonb_build_array('BEV_AND_BEV58','NEWER_CONFLICT','NEW_EVIDENCE','OTHER_PRODUCT','INDEPENDENT_OBLIGATION','CREATE_STATUS','REJECT_STATUS','ARCHIVE_PRESERVED','PROTECTED_DATA_UNCHANGED')) regression;
rollback;
