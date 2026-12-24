-- SIMULATED fault injection into the deployed replan block, temp tables only.
begin isolation level repeatable read;
create temp table agent_jobs as select * from public.agent_jobs with no data;
create temp table calls(kind text,job uuid);
create function pg_temp.test_fingerprint(j public.agent_jobs) returns text language plpgsql as $$
begin
 insert into pg_temp.calls values('fingerprint',j.id);
 if j.brand='Jeep' then raise exception using errcode='57014',message='synthetic timeout';end if;
 return 'fixture-fingerprint';
end $$;
create function pg_temp.test_reassess(j uuid) returns void language plpgsql as $$
begin insert into pg_temp.calls values('reassess',j);end $$;
do $copy$
declare src text; a int; b int;
begin
 src:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 a:=strpos(src,'  -- Bound selection BEFORE');b:=strpos(src,'  -- Changes to the connector');
 if a=0 or b<=a then raise exception 'Replan block not found';end if;
 src:=substring(src from a for b-a);
 src:=replace(src,'public.agent_jobs','pg_temp.agent_jobs');
 src:=replace(src,'public.qa_s28b_replan_fingerprint','pg_temp.test_fingerprint');
 src:=replace(src,'public.qa_s28b_reassess_completed_job','pg_temp.test_reassess');
 execute 'create function pg_temp.replan(p public.qa_execution_policy_revisions) returns void language plpgsql as $body$ '||
 'declare replan_revision text;replan_stage text;replan_state text;replan_context text;checkpoint text;review_job public.agent_jobs;begin '||
 src||' end $body$';
end $copy$;
do $cases$
declare p public.qa_execution_policy_revisions; j public.agent_jobs; broken uuid; healthy uuid; count_before int;rev text;i int;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where status='COMPLETED' and job_type='FIPE_DISCOVERY' and run_id is not null limit 1;
 j.id:=gen_random_uuid();broken:=j.id;j.brand:='Jeep';j.created_at:=now()-interval '2 days';
 j.input:=jsonb_build_object('mmvId',gen_random_uuid(),'s28Planner',jsonb_build_object('origin','S28B_BRAND_PLANNER','replanCheckpoint','last-success'));
 insert into pg_temp.agent_jobs select j.*;
 j.id:=gen_random_uuid();healthy:=j.id;j.brand:='Kia';j.created_at:=now()-interval '1 day';
 insert into pg_temp.agent_jobs select j.*;
 perform pg_temp.replan(p);
 if not exists(select from pg_temp.agent_jobs where id=broken and input#>>'{s28Planner,reviewReplanError,code}'='57014'
  and input#>>'{s28Planner,reviewReplanError,stage}'='REPLAN_FINGERPRINT'
  and input#>>'{s28Planner,replanCheckpoint}'='last-success'
  and input#>>'{s28Planner,replanInputRevision}' is null)
 then raise exception 'Failed checkpoint consumed or timeout not isolated';end if;
 if (select count(*) from pg_temp.calls)<>0 then raise exception 'Failed subtransaction retained side effects';end if;
 perform pg_temp.replan(p);
 if not exists(select from pg_temp.agent_jobs where id=healthy and input#>>'{s28Planner,replanCheckpoint}'='fixture-fingerprint')
  or (select count(*) from pg_temp.calls where kind='reassess')<>1
 then raise exception 'Independent job blocked';end if;
 select count(*) into count_before from pg_temp.calls;
 perform pg_temp.replan(p);
 if (select count(*) from pg_temp.calls)<>count_before then raise exception 'Unchanged poll recalculated';end if;
 p.version:=p.version+1;perform pg_temp.replan(p);
 if (select count(*) from pg_temp.calls where kind='fingerprint')<>2
  or (select count(*) from pg_temp.calls where kind='reassess')<>1
 then raise exception 'Policy wakeup or semantic dedup failed';end if;
 select public.qa_s28l_replan_revision(p) into rev;
 update pg_temp.agent_jobs set updated_at=now()+interval '1 day';
 if public.qa_s28l_replan_revision(p) is distinct from rev then raise exception 'Metadata invalidated input revision';end if;
 update pg_temp.agent_jobs set brand='Kia',input=jsonb_set(input,'{s28Planner,replanRetryAt}',to_jsonb(now()-interval '1 second')) where id=broken;
 perform pg_temp.replan(p);
 if not exists(select from pg_temp.agent_jobs where id=broken and input#>>'{s28Planner,replanCheckpoint}'='fixture-fingerprint'
  and input#>'{s28Planner,reviewReplanError}' is null and jsonb_array_length(input#>'{s28Planner,replanHistory}')=1)
  or (select count(*) from pg_temp.calls where kind='reassess')<>2
 then raise exception 'Recovery lost audit or failed to resume';end if;
 select count(*) into count_before from pg_temp.calls where kind='fingerprint';
 j.brand:='Kia';j.created_at:=now();
 for i in 1..1000 loop
  j.id:=gen_random_uuid();insert into pg_temp.agent_jobs select j.*;
 end loop;
 perform pg_temp.replan(p);
 if (select count(*) from pg_temp.calls where kind='fingerprint')<>count_before+1
 then raise exception 'Backlog exceeded one expensive evaluation';end if;
 if has_function_privilege('anon','public.qa_s28l_replan_revision(public.qa_execution_policy_revisions)','EXECUTE')
 then raise exception 'Private helper exposed';end if;
end $cases$;
select 'PASS: bounded selection, timeout isolation, retry, peer progress, unchanged cache, policy wakeup, semantic dedup; temp fixtures only, ROLLBACK' regression;
rollback;
