-- Factual review projection is independent of operational planning authority.
-- Preserve the existing bounded domain validator; never call a V1 job producer from V2.
set local lock_timeout='2s';set local statement_timeout='8s';
do $shared$ declare d text;fence text;begin
 d:=pg_get_functiondef('public.qa_review_readiness_tick(public.qa_execution_policy_revisions)'::regprocedure);
 fence:='if public.qa_planner_assert_v1() is null then raise exception ''PLANNER_AUTHORITY_UNAVAILABLE'';end if; -- PLANNER_AUTHORITY_V1 entry fence';
 if position(fence in d)=0 or position('limit 4' in lower(d))=0
  or position('insert into public.agent_jobs' in lower(d))>0 or position('perform public.qa_s28' in lower(d))>0
 then raise exception 'M44_FACTUAL_REVIEW_PROJECTION_DRIFT';end if;
 d:=replace(d,'FUNCTION public.qa_review_readiness_tick(','FUNCTION bootsy_planner_v2.refresh_review_projection(');
 execute replace(d,fence,'perform bootsy_planner_v2.assert_metadata();');
end $shared$;
revoke all on function bootsy_planner_v2.refresh_review_projection(public.qa_execution_policy_revisions) from public,anon,authenticated,service_role;
create or replace function public.qa_review_readiness_tick(p public.qa_execution_policy_revisions)
returns jsonb language plpgsql set search_path='' as $f$
begin
 if public.qa_planner_assert_v1() is null then raise exception 'PLANNER_AUTHORITY_UNAVAILABLE';end if;
 return bootsy_planner_v2.refresh_review_projection(p);
end $f$;
update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(signature::regprocedure))
where signature='qa_review_readiness_tick(qa_execution_policy_revisions)';
do $hook$ declare d text;needle text:='evidence_changed:=bootsy_planner_v2.inspect_one_execution_evidence();';begin
 d:=pg_get_functiondef('public.qa_planner_v2_shadow_acquire(timestamptz,text)'::regprocedure);
 if position(needle in d)=0 then raise exception 'M44_REVIEW_SHADOW_HOOK_DRIFT';end if;
 d:=replace(d,'n bigint;','n bigint;review_change jsonb;');
 d:=replace(d,needle,$body$
  select bootsy_planner_v2.refresh_review_projection(p) into review_change
   from public.qa_execution_policy_revisions p order by version desc limit 1;
  evidence_changed:=bootsy_planner_v2.inspect_one_execution_evidence();
  evidence_changed:=evidence_changed or coalesce((review_change->>'changed')::int,0)>0;
 $body$);
 execute d;
end $hook$;
