-- Canonical recovery from already persisted, exact-hash results. No extraction/provider resend.
-- Do not grant UPDATE on finance tables or add SECURITY DEFINER to the writer.
DO $patch$
DECLARE definition text; old_fragment text; new_fragment text;
BEGIN
 SELECT replace(pg_get_functiondef('public.qa_s28b_reconcile_spec_document(uuid)'::regprocedure), E'\r\n', E'\n') INTO definition;
 old_fragment:=$old$ PERFORM 1 FROM public.qa_budget_policy WHERE singleton FOR UPDATE;$old$;
 new_fragment:=$new$ -- Admission/financial serialization belongs to the existing dispatcher; this transaction only records received results.$new$;
 IF position(old_fragment in definition)=0 THEN RAISE EXCEPTION 'SPEC_RASTER_RECOVERY_BASE_CHANGED: qa_s28b_reconcile_spec_document';END IF;
 EXECUTE replace(definition,old_fragment,new_fragment);
 SELECT replace(pg_get_functiondef('public.qa_s28b_read_spec_source_job(uuid)'::regprocedure), E'\r\n', E'\n') INTO definition;
 old_fragment:=$old$'extractionRevision',(j.input#>>'{frozenSpec,wire}')::jsonb->>'extractionRevision',$old$;
 new_fragment:=$new$'extractionRevision',(j.input#>>'{frozenSpec,wire}')::jsonb->>'extractionRevision',
  'persistedRasterRunId',(SELECT ar.id FROM public.agent_runs ar WHERE ar.id=j.id AND ar.status='COMPLETED' AND ar.run_mode='OFFICIAL_RASTER_SPEC_DOCUMENT'),$new$;
 IF position(old_fragment in definition)=0 THEN RAISE EXCEPTION 'SPEC_RASTER_RECOVERY_BASE_CHANGED: qa_s28b_read_spec_source_job';END IF;
 EXECUTE replace(definition,old_fragment,new_fragment);
 SELECT replace(pg_get_functiondef('public.qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)'::regprocedure), E'\r\n', E'\n') INTO definition;
 old_fragment:=$old$when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.id is not null then 'ALREADY_ATTEMPTED'$old$;
 new_fragment:=$new$when job.status='COMPLETED' then 'ALREADY_COMPLETED'
        when job.status='FAILED' AND (frozen_entry->>'wire')::jsonb->>'extractionRevision'='JEEP_RASTER_V1'
          AND NOT EXISTS(SELECT FROM public.agent_spend_reservations sr WHERE sr.job_id=job.id)
          AND EXISTS(SELECT FROM public.agent_runs ar WHERE ar.id=job.id AND ar.status='COMPLETED'
            AND ar.run_mode='OFFICIAL_RASTER_SPEC_DOCUMENT'
            AND ar.summary->>'claimsHash'=(frozen_entry->>'wire')::jsonb->>'rasterClaimsHash'
            AND ar.summary->'rasterClaims'=public.qa_s28b_jeep_raster_manifest((scope#>>'{target,productId}')::integer)->'claims'
            AND ar.input->>'pdfSha256'=(frozen_entry->>'wire')::jsonb->>'pdfSha256')
          THEN 'RECOVER_PERSISTED_RESULT'
        when job.id is not null then 'ALREADY_ATTEMPTED'$new$;
 IF position(old_fragment in definition)=0 THEN RAISE EXCEPTION 'SPEC_RASTER_RECOVERY_BASE_CHANGED: qa_s28b_materialize_work';END IF;
 EXECUTE replace(definition,old_fragment,new_fragment);
 SELECT replace(pg_get_functiondef('public.qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)'::regprocedure), E'\r\n', E'\n') INTO definition;
 old_fragment:=$old$if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,'target',scope->'target',$old$;
 new_fragment:=$new$if result='RECOVER_PERSISTED_RESULT' then
        UPDATE public.agent_jobs SET status='QUEUED',run_id=job.id,claimed_at=null,completed_at=null,error=null,updated_at=now(),
          input=input||jsonb_build_object('s28Planner',(input->'s28Planner')||jsonb_build_object(
            'policyRevision',p.version,'batchApproval',p.profiles#>>'{fipePilot,approval}','evidenceVersion',scope->>'evidenceVersion',
            'canonicalRecovery',true,'priorFailures',coalesce(input#>'{s28Planner,priorFailures}','[]'::jsonb)||
              jsonb_build_array(jsonb_build_object('error',job.error,'completedAt',job.completed_at,'runId',job.id,
                'diagnosis','SQLSTATE_42501_REDUNDANT_FINANCIAL_ROW_LOCK'))))
          WHERE id=job.id AND status='FAILED' RETURNING id INTO job_id;
      end if;
      if result='MATERIALIZED' then
        metadata:=jsonb_build_object('origin','S28B_BRAND_PLANNER','scopeKey',proposal_key,'target',scope->'target',$new$;
 IF position(old_fragment in definition)=0 THEN RAISE EXCEPTION 'SPEC_RASTER_RECOVERY_BASE_CHANGED: qa_s28b_materialize_work';END IF;
 EXECUTE replace(definition,old_fragment,new_fragment);
END $patch$;
