-- Isolated transactions only. No HTTP/provider invocation and no Worker can see fixtures.
begin;
set local statement_timeout='20s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$
declare p public.qa_execution_policy_revisions;j public.agent_jobs;c jsonb;w text;rev uuid;rid uuid;
 boot timestamptz:=clock_timestamp();policy_hash text;n integer;why text;reservation uuid;other_job uuid:=gen_random_uuid();
 src public.watcher_article_revisions;fixture uuid;payload jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 policy_hash:=md5(to_jsonb(p)::text);
 if p.version<>701 then raise exception 'POLICY_CHANGED_REBASE_REQUIRED';end if;
 -- Two new, explicitly synthetic revisions exist only inside this rollback transaction.
 -- Reuse source/item identity; never mutate or delete an immutable historical revision.
 for src in select r.* from public.watcher_article_revisions r join public.watcher_feed_items i on i.current_revision_id=r.id
  where i.source_id='motor1-br-pilot' and not exists(select from public.watcher_ai_revision_jobs a where a.revision_id=r.id)
  order by r.id limit 2
 loop
  fixture:=gen_random_uuid();
  payload:=src.item_payload||jsonb_build_object('title','GWM rollback financial fixture, not news',
   'excerpt','Brasil: teste isolado sem HTTP ou fato comercial. Nenhum modelo, versão ou preço é confirmado.');
  insert into public.watcher_article_revisions(id,article_id,feed_item_id,evidence_fingerprint,item_payload,first_observed_at)
   values(fixture,src.article_id,src.feed_item_id,public.qa_watcher_payload_fingerprint(payload),payload,now());
  update public.watcher_feed_items set current_revision_id=fixture,current_observed_at=now(),last_seen_at=now() where id=src.feed_item_id;
 end loop;
 if not exists(select from public.watcher_schedule_jobs where status='QUEUED') then
  update public.watcher_schedule_jobs set status='QUEUED',claimed_at=null,completed_at=null
   where id=(select id from public.watcher_schedule_jobs where status='COMPLETED' order by window_utc limit 1);
 end if;
 perform public.qa_runtime_register_worker(boot,repeat('a',40));
 perform public.qa_watcher_register_worker(boot,repeat('a',40));
 if not public.qa_runtime_worker_ready('WATCHER_FLIGHT_V1') then raise exception 'CAPABILITY_REQUIRED';end if;
 -- Establish the negative fixture explicitly, even when this regression runs during a real window.
 update public.qa_s28e_windows set last_at=now()-interval '2 hours',scanned_at=now()-interval '2 hours' where agent='WATCHER';
 perform public.qa_watcher_flight_plan(p);
 if exists(select from public.agent_jobs where job_type='WATCHER' and created_at>=now()) then raise exception 'OUTSIDE_WINDOW_ADMISSION';end if;
 update public.qa_s28e_windows set last_at=now(),scanned_at=now() where agent='WATCHER';
 for iteration in 1..30 loop
  perform public.qa_watcher_flight_plan(p);
  select * into j from public.agent_jobs where job_type='WATCHER' and status='QUEUED' order by created_at,id limit 1;
  exit when j.id is not null;
 end loop;
 if j.id is null then raise exception 'NO_ELIGIBLE_FIXTURE %',(select jsonb_agg(to_jsonb(s)) from public.qa_watcher_flight_state s);end if;
 if exists(select from public.qa_s28_flight_poll()) then raise exception 'RSS_PRIORITY_BYPASSED';end if;
 rev:=(j.input->>'watcherRevisionId')::uuid;
 c:=public.qa_s28j_resolve(j);
 if c is null or (c->>'usd')::numeric>0.005 then raise exception 'INVALID_MAXIMUM_COST';end if;
 select count(*) into n from public.agent_jobs where job_type='WATCHER';
 perform public.qa_watcher_flight_plan(p);
 if (select count(*) from public.agent_jobs where job_type='WATCHER')<>n then raise exception 'ADMISSION_NOT_IDEMPOTENT';end if;
 update public.agent_jobs set status='RUNNING',claimed_at=boot where id=j.id returning * into j;
 select id into strict other_job from public.watcher_schedule_jobs where status='QUEUED' order by window_utc limit 1;
 update public.watcher_schedule_jobs set status='RUNNING',claimed_at=boot where id=other_job;
 if public.qa_s28_flight_match(p,j,false) then raise exception 'GLOBAL_CONCURRENCY_BYPASSED';end if;
 update public.watcher_schedule_jobs set status='QUEUED',claimed_at=null where id=other_job;
 w:=public.qa_s28_flight_reserve(j.id,boot);
 select id into strict reservation from public.agent_spend_reservations where job_id=j.id and status='PENDING';
 if not exists(select from public.watcher_ai_revision_jobs where revision_id=rev and worker_job_id=j.id and state='RUNNING') then raise exception 'RESERVATION_NOT_BOUND_TO_REVISION';end if;
 begin
  perform public.qa_s28_flight_reserve(j.id,boot);raise exception 'RESERVATION_REPLAY_ALLOWED';
 exception when others then if sqlerrm='RESERVATION_REPLAY_ALLOWED' then raise;end if;end;
 if public.qa_s28_gate_openai_send('WATCHER',j.id,'BR:'||j.brand,repeat('0',64),false)='ALLOWED' then raise exception 'HASH_TAMPER_ALLOWED';end if;
 if public.qa_s28_gate_openai_send('WATCHER',j.id,'BR:'||j.brand,j.input->>'hash',false)<>'ALLOWED' then raise exception 'GATE_DENIED_VALID_RESERVATION';end if;
 if public.qa_s28_gate_openai_send('WATCHER',j.id,'BR:'||j.brand,j.input->>'hash',false)<>'ALREADY_ATTEMPTED' then raise exception 'SEND_REPLAY_ALLOWED';end if;
 -- A synthetic measured receipt is never an operational execution claim; rollback removes it.
 c:=jsonb_build_object('diagnostic',jsonb_build_object('clientRequestId',j.id,'attempted',true),
  'receipt',jsonb_build_object('id','resp_qa_fixture_usage','model','gpt-4.1-mini-2025-04-14','input',100,'output',20,'cached',0,'assessment','{"events":[]}'));
 perform public.qa_s28_flight_checkpoint(j.id,boot,c);
 perform public.qa_s28_flight_checkpoint(j.id,boot,c);
 rid:=public.qa_s28_flight_finish(j.id,boot,c);
 if rid is null or not exists(select from public.agent_runs where id=rid and summary->>'state'='VERIFIED_NO_ACTIONABLE_EVENT') then raise exception 'NO_VERIFIED_OUTCOME';end if;
 if not exists(select from public.agent_spend_reservations where id=reservation and status='COMPLETED' and actual_cost_usd=0.000072) then raise exception 'ACTUAL_SPEND_NOT_RECONCILED';end if;
 if not exists(select from public.watcher_ai_revision_jobs where revision_id=rev and state='COMPLETED' and estimated_cost_usd=0.000072) then raise exception 'WATCHER_RECEIPT_NOT_SETTLED';end if;
 if public.qa_s28_flight_finish(j.id,boot,null) is distinct from rid then raise exception 'SETTLEMENT_REPLAY_FAILED';end if;
 -- Evidence rejection is an investigation gap, never a verified absence or paid replay.
 update public.watcher_ai_revision_jobs set state='RUNNING' where worker_job_id=j.id;
 c:=public.qa_watcher_apply_flight(j,rid,'{"events":[{"category":"NEW_MODEL","brand":null,"model":null,"version":null,"market":"UNKNOWN","evidence":"fabricated evidence not in the source","uncertain":true}]}',100,20,0.000072);
 if c->>'state'<>'INSUFFICIENT_LITERAL_EVIDENCE' or not exists(select from public.qa_watcher_flight_state where job_id=j.id and state='INVESTIGATING' and retry_at is null) then raise exception 'REJECTED_EVIDENCE_MISREPORTED_AS_SUCCESS';end if;
 -- The unchanged source cannot cause another paid analysis.
 select count(*) into n from public.agent_jobs where job_type='WATCHER' and input->>'watcherRevisionId'=rev::text;
 perform public.qa_watcher_flight_plan(p);
 if (select count(*) from public.agent_jobs where job_type='WATCHER' and input->>'watcherRevisionId'=rev::text)<>n then raise exception 'UNCHANGED_SOURCE_REPAID';end if;
 -- A second admitted send without usage stays UNKNOWN and cannot be replayed.
 select * into j from public.agent_jobs where job_type='WATCHER' and status='QUEUED' order by created_at,id limit 1;
 if j.id is null then raise exception 'SECOND_UNKNOWN_FIXTURE_REQUIRED';end if;
 if j.id is not null then
  update public.agent_jobs set status='RUNNING',claimed_at=boot where id=j.id returning * into j;
  w:=public.qa_s28_flight_reserve(j.id,boot);
  if public.qa_s28_gate_openai_send('WATCHER',j.id,'BR:'||j.brand,j.input->>'hash',false)<>'ALLOWED' then raise exception 'SECOND_GATE_DENIED';end if;
  perform public.qa_s28_flight_finish(j.id,boot,null);
  if not exists(select from public.agent_spend_reservations where job_id=j.id and status='UNKNOWN' and amount_usd>0) then raise exception 'UNKNOWN_EXPOSURE_LOST';end if;
  if not exists(select from public.qa_watcher_flight_state where job_id=j.id and state='UNKNOWN' and retry_at is null) then raise exception 'UNKNOWN_AUTOMATICALLY_REPLAYABLE';end if;
 end if;
 p.day_usd:=0.000001;
 why:=public.qa_s28i_finance(p,j.brand,0.002,false,'WATCHER',1000);
 if why not in('DAY_LIMIT','AGENT_LIMIT','JOB_LIMIT') then raise exception 'BUDGET_DENIAL_MISSING %',why;end if;
 if (select md5(to_jsonb(real_policy)::text) from public.qa_execution_policy_revisions real_policy order by version desc limit 1)<>policy_hash then raise exception 'STORED_POLICY_CHANGED';end if;
 if has_function_privilege('authenticated','public.qa_watcher_register_worker(timestamptz,text)','execute') then raise exception 'PUBLIC_WORKER_REGISTRATION';end if;
 if exists(select from public.watcher_ai_claim_revision()) then raise exception 'LEGACY_FINANCIAL_PATH_OPEN';end if;
end $test$;
rollback;
