-- A queued recovery occupies the same single shared slot as a materialized job.
DO $patch$
DECLARE definition text;
BEGIN
 SELECT replace(pg_get_functiondef('public.qa_s28_advance_fipe_batch(public.qa_execution_policy_revisions)'::regprocedure), E'\r\n', E'\n') INTO definition;
 IF position($old$if outcome='MATERIALIZED' then return; end if;$old$ in definition)=0 THEN RAISE EXCEPTION 'RASTER_RECOVERY_SERIAL_BASE_CHANGED';END IF;
 EXECUTE replace(definition,$old$if outcome='MATERIALIZED' then return; end if;$old$,$new$if outcome in ('MATERIALIZED','RECOVER_PERSISTED_RESULT') then return; end if;$new$);
END $patch$;
