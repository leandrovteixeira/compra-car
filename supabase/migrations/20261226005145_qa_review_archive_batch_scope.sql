CREATE OR REPLACE FUNCTION public.qa_archive_review_queue(p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.qa_review_archive_batches;f public.agent_findings;c public.agent_review_cases;fc public.agent_fipe_mapping_candidates;
 ctx jsonb;dec text;classification text;snapshot jsonb;after_state jsonb;v_counts jsonb;case_applied boolean;
begin
 if length(trim(p_idempotency_key))<10 then raise exception 'ARCHIVE_IDEMPOTENCY_KEY_REQUIRED';end if;
 perform pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
 select * into b from public.qa_review_archive_batches where idempotency_key=p_idempotency_key;
 if found then return jsonb_build_object('batchId',b.id,'archivedAt',b.archived_at,'policyRevision',b.policy_revision,'status',b.status,'idempotent',true,'counts',b.counts);end if;
 lock table public.agent_findings,public.agent_reviews,public.agent_review_cases,public.agent_mmv_identity_reviews,
  public.agent_evidence,public.agent_fipe_mapping_candidates in share mode nowait;
 snapshot:=public.qa_review_archive_snapshot();
 insert into public.qa_review_archive_batches(idempotency_key,reason,policy_revision,before_snapshot)
 values(p_idempotency_key,'QA_PILOT_BASELINE_RESET',(select max(version) from public.qa_execution_policy_revisions),snapshot) returning * into b;
 for f in select * from public.agent_findings order by id loop
  ctx:=public.qa_review_context(f);
  select decision into dec from public.agent_reviews where finding_id=f.id order by created_at desc,id desc limit 1;
  classification:=case
   when exists(select from public.catalog_mmvs where source_finding_id=f.id or last_confirmed_finding_id=f.id)
    or exists(select from public.catalog_mmv_model_years where source_finding_id=f.id or last_confirmed_finding_id=f.id)
    or exists(select from public.brand_connectors where source_finding_id=f.id)
    or exists(select from public.agent_review_cases review_case join public.agent_decision_events d on d.case_id=review_case.id where review_case.source_ref=f.id::text and d.resulting_status='APPROVED' and d.canonical_target_ref is not null)
    then 'APPLIED'
   when dec='ACCEPT' then 'APPROVED' when dec='REJECT' then 'REJECTED'
   when f.payload->>'reasonCode' ~ '(RETROACTIVE|SUPERSEDED|OBSOLETE)' then 'OBSOLETE'
   when not f.requires_review then 'HISTORICAL' else 'PENDING' end;
  insert into public.qa_review_archive_entries(batch_id,entity_kind,entity_id,finding_id,operational_state,classification,original_decision,exclusion_reason,
   original_checksum,fingerprint,condition_key,evidence_fingerprints,proposal_fingerprint,canonical_fingerprint,canonical_resolved,run_id,job_id)
  values(b.id,'FINDING',f.id,f.id,case when f.requires_review then 'ARCHIVED' else 'EXCLUDED' end,classification,dec,
   case when not f.requires_review then 'INFORMATIONAL_NO_OPERATOR_WORK' end,md5(to_jsonb(f)::text),f.fingerprint,public.qa_review_condition(f),public.qa_review_evidence(f),
   md5(public.qa_review_stable_json(f.proposal)::text),ctx->>'fingerprint',(ctx->>'resolved')::boolean,f.run_id,(select id from public.agent_jobs where run_id=f.run_id order by created_at desc limit 1));
 end loop;
 for c in select * from public.agent_review_cases order by id loop
  case_applied:=exists(select from public.agent_decision_events d where d.case_id=c.id and d.resulting_status='APPROVED' and d.canonical_target_ref is not null);
  insert into public.qa_review_archive_entries(batch_id,entity_kind,entity_id,case_id,operational_state,classification,original_decision,original_checksum,fingerprint,condition_key,canonical_fingerprint,canonical_resolved)
  values(b.id,'CASE',c.id,c.id,'ARCHIVED',case when case_applied then 'APPLIED' when c.status='APPROVED' then 'APPROVED' when c.status='REJECTED' then 'REJECTED' else 'PENDING' end,c.status,
   md5(to_jsonb(c)::text),c.source_snapshot_fingerprint,md5(jsonb_build_array(c.case_kind,c.source_kind,c.source_ref)::text),c.source_snapshot_fingerprint,case_applied);
 end loop;
 for fc in select * from public.agent_fipe_mapping_candidates order by id loop
  insert into public.qa_review_archive_entries(batch_id,entity_kind,entity_id,fipe_candidate_id,operational_state,classification,original_decision,exclusion_reason,original_checksum,fingerprint,condition_key,canonical_fingerprint,canonical_resolved)
  values(b.id,'FIPE',fc.id,fc.id,case when fc.decision='PENDING' then 'ARCHIVED' else 'EXCLUDED' end,
   case fc.decision when 'ACCEPT' then 'APPROVED' when 'REJECT' then 'REJECTED' else 'PENDING' end,fc.decision,
   case when fc.decision<>'PENDING' then 'FIPE_DECISION_ALREADY_CLOSED' end,md5(to_jsonb(fc)::text),
   md5(public.qa_review_stable_json(jsonb_build_array(fc.fipe_code,fc.fipe_model_label,fc.source_url,fc.evidence))::text),
   md5(jsonb_build_array(fc.mmv_id,fc.fipe_code)::text),md5(jsonb_build_array(fc.mmv_id,fc.fipe_code)::text),fc.decision='ACCEPT');
 end loop;
 after_state:=public.qa_review_archive_snapshot();
 if snapshot is distinct from after_state then raise exception 'ARCHIVE_INTEGRITY_CHANGED';end if;
 select jsonb_object_agg(k,n) into v_counts from(select entity_kind||':'||operational_state k,count(*)n from public.qa_review_archive_entries where batch_id=b.id group by 1)s;
 update public.qa_review_archive_batches set after_snapshot=after_state,counts=v_counts where id=b.id;
 return jsonb_build_object('batchId',b.id,'archivedAt',b.archived_at,'policyRevision',b.policy_revision,'status','APPLIED','idempotent',false,'counts',v_counts,'integrityEqual',true);
end $function$
