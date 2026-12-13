-- Only these two QA MMVs: pending value/alias reviews do not block independent document extraction.
-- Identity/MY/applicability checks, switches, batch admission and financial guards remain intact.
DO $patch$
DECLARE definition text; old_fragment text; new_fragment text;
BEGIN
 SELECT replace(pg_get_functiondef('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure), E'\r\n', E'\n') INTO definition;
 old_fragment:=$old$where f.requires_review and ar.agent_type=p_agent and ($old$;
 new_fragment:=$new$where f.requires_review and ar.agent_type=p_agent
    and NOT (p_agent='SPEC_INTELLIGENCE' and product in (1240,1241) and f.finding_type='UNMATCHED_SPEC')
    and ($new$;
 IF position(old_fragment in definition)=0 THEN RAISE EXCEPTION 'SPEC_RASTER_REVIEW_ISOLATION_BASE_CHANGED';END IF;
 EXECUTE replace(definition,old_fragment,new_fragment);
END $patch$;
