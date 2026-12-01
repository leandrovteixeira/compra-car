-- S27E automated handoff from an immutable, verified finding to QA worker.
-- This trigger does not approve specs or apply values; it only queues the
-- service-role-only transactional verifier. Duplicates are refused.
CREATE UNIQUE INDEX IF NOT EXISTS agent_jobs_s27e_alias_inflight_unique
 ON public.agent_jobs ((input->>'specApprovedAliasFindingId'))
 WHERE job_type='SPEC_INTELLIGENCE'
   AND status IN ('QUEUED','RUNNING')
   AND input ? 'specApprovedAliasFindingId';

CREATE OR REPLACE FUNCTION public.s27e_enqueue_approved_alias_finding()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 IF NEW.finding_type='SPEC_ALIAS_AUTO_APPLY'
    AND NEW.proposal->>'sourceQuality'='CORROBORATED'
    AND NEW.payload->>'sourceQualityGate'='S27D_FORD_V1'
    AND NEW.subject->>'brand'='Ford'
    AND NEW.subject->>'productId' IS NOT NULL
    AND NEW.payload->>'sourceFusionRunId' IS NOT NULL
 THEN
   INSERT INTO public.agent_jobs(job_type,status,market,brand,input)
   VALUES('SPEC_INTELLIGENCE','QUEUED','BR','Ford',
     pg_catalog.jsonb_build_object('specApprovedAliasFindingId',NEW.id,
       'reason','APPROVED_SCOPED_ALIAS_VERIFIED_SOURCE'))
   ON CONFLICT DO NOTHING;
 END IF;
 RETURN NEW;
END;
$fn$;
DROP TRIGGER IF EXISTS s27e_approved_alias_enqueue ON public.agent_findings;
CREATE TRIGGER s27e_approved_alias_enqueue
 AFTER INSERT ON public.agent_findings
 FOR EACH ROW EXECUTE FUNCTION public.s27e_enqueue_approved_alias_finding();

REVOKE ALL ON FUNCTION public.s27e_enqueue_approved_alias_finding()
 FROM PUBLIC,anon,authenticated;
