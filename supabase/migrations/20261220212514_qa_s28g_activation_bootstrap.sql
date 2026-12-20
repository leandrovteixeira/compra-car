-- A historical monitor before the current UX OFF -> ON transition is not a current bootstrap.
create function public.qa_s28g_enabled_since(p_brand text) returns timestamptz
language sql stable set search_path='' as $$
 select created_at from (
  select created_at,profiles#>>array['brandControls',upper(btrim(p_brand)),'enabled'] enabled,
   lag(profiles#>>array['brandControls',upper(btrim(p_brand)),'enabled']) over(order by version) prior
  from public.qa_execution_policy_revisions
 ) revisions where enabled='true' and prior is distinct from 'true' order by created_at desc limit 1
$$;
revoke all on function public.qa_s28g_enabled_since(text) from public,anon,authenticated,service_role;
do $$ declare original text;modified text;begin
 original:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
 modified:=replace(original,
  'and not exists(select from public.agent_jobs j where upper(btrim(j.brand))=upper(btrim(t.brand)) and j.job_type=''SOURCE_MONITOR'')',
  'and not exists(select from public.agent_jobs j where upper(btrim(j.brand))=upper(btrim(t.brand)) and j.job_type=''SOURCE_MONITOR'' and (j.status in (''QUEUED'',''RUNNING'') or j.created_at>=coalesce(public.qa_s28g_enabled_since(t.brand),''-infinity''::timestamptz)))');
 if modified=original then raise exception 'BOOTSTRAP_DEFINITION_CHANGED';end if;execute modified;
end $$;
notify pgrst,'reload schema';
