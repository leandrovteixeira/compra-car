-- The existing active-job uniqueness index permits one FIPE job per brand.
-- Recover one frozen preflight attempt per serialized poll, then let claim own the slot.
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
 modified:=replace(original,'order by j.created_at limit 2 loop','order by j.created_at limit 1 loop');
 if modified=original then raise exception 'RECOVERY_LIMIT_DEFINITION_CHANGED';end if;execute modified;
end $$;
