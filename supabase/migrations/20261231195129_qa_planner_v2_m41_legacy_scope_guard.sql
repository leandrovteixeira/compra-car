-- New research capabilities never inherit a legacy pilot/batch lane.
do $fix$ declare d text;needle text:='if j.input->>''provider'' is distinct from ''entity-source-research''';begin
 select pg_get_functiondef('bootsy_authority.entity_research_scope(public.agent_jobs)'::regprocedure) into d;
 if position(needle in d)=0 then raise exception 'M41_ENTITY_LANE_DRIFT';end if;
 execute replace(d,needle,'if public.qa_runtime_job_lane(j) is distinct from ''NORMAL'' or j.input->>''provider'' is distinct from ''entity-source-research''');
end $fix$;

