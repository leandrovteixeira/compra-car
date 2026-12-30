-- Real QA tables and contracts, transaction-isolated from Workers and fully rolled back.
begin;
set local statement_timeout='20s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$
declare p public.qa_execution_policy_revisions;pr public.products;b text;c jsonb;n bigint;
 j public.agent_jobs;fid uuid:=gen_random_uuid();stamp timestamptz:=clock_timestamp();m uuid;policy_hash text;
 checkpoint text;replan text;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 policy_hash:=md5(to_jsonb(p)::text);
 if p.version<>701 then raise exception 'REBASE_FIXTURE_ON_CURRENT_POLICY';end if;
 -- No setting changes: OFF autoRun is scheduled-only, not an unconditional grant.
 update public.qa_s28e_windows set scanned_at=null,last_at=null where agent='WATCHER';
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'<>'false' or c->>'status'<>'WAITING_SCHEDULE'
 or c->>'autoRun'<>'false' or c->>'frequency'<>'4' then raise exception 'WATCHER_SCHEDULE_DENIAL_FAILED';end if;
 select count(*) into n from public.watcher_schedule_jobs;
 c:=public.qa_watcher_schedule_tick();
 if (c->>'inserted')::int<>0 or (select count(*) from public.watcher_schedule_jobs)<>n
 or exists(select from public.watcher_claim_schedule_job()) then raise exception 'WATCHER_OUTSIDE_WINDOW_ADMITTED';end if;
 update public.qa_s28e_windows set last_at=now()-interval '2 hours',scanned_at=now() where agent='WATCHER';
 if public.qa_watcher_schedule_contract()->>'allowed'<>'false' then raise exception 'EXPIRED_WATCHER_WINDOW_REOPENED';end if;
 if public.qa_s28e_next('2026-12-30T19:00:00Z',4,0)<>'2026-12-30T21:00:00Z'::timestamptz
 or public.qa_s28e_next('2026-12-30T21:00:00Z',4,0)<>'2026-12-31T03:00:00Z'::timestamptz
 then raise exception 'FOUR_DAILY_LOCAL_WINDOWS_CHANGED';end if;
 -- Emulate the existing Flight timer opening a valid slot; never change policy.
 update public.qa_s28e_windows set last_at=now(),scanned_at=now() where agent='WATCHER';
 c:=public.qa_watcher_schedule_contract();
 if c->>'allowed'<>'true' or c->>'status'<>'ELIGIBLE_SCHEDULE_WINDOW' then raise exception 'WATCHER_WINDOW_NOT_ADMITTED';end if;
 select count(*) into n from public.watcher_ai_revision_jobs;
 if exists(select from public.watcher_ai_claim_revision()) or (select count(*) from public.watcher_ai_revision_jobs)<>n
 then raise exception 'WATCHER_LEGACY_FINANCIAL_PREFLIGHT_BYPASSED';end if;
 c:=public.qa_watcher_schedule_tick();
 if (c->>'inserted')::int not between 0 and 1
 or (public.qa_watcher_schedule_tick()->>'inserted')::int<>0 then raise exception 'WATCHER_WINDOW_REPLAY';end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true' loop
  select * into strict pr from public.products where is_active and mmv_id is not null
   and public.qa_s28f_key(brand)=b order by id limit 1;
  -- Actual identity unlink/relink uses existing canonical identity, never invents one.
  update public.qa_s28e_windows set planner_checkpoint='fixture' where brand=b;
  update public.products set mmv_id=null where id=pr.id;
  update public.products set mmv_id=pr.mmv_id where id=pr.id;
  if exists(select from public.qa_s28e_windows where brand=b and planner_checkpoint is not null) then raise exception 'MMV_NOT_WAKING_PLANNER %',b;end if;
  -- FIPE/MY state transitions reuse provenance and are invisible outside this transaction.
  select f.mmv_id into m from public.catalog_mmv_fipe_mappings f join public.catalog_mmvs cm on cm.id=f.mmv_id
   where public.qa_s28f_key(cm.brand)=b and f.status='CONFIRMED' limit 1;
  if m is not null then
   update public.qa_s28e_windows set planner_checkpoint='fixture' where brand=b;
   update public.catalog_mmv_fipe_mappings set status='CANDIDATE' where mmv_id=m and status='CONFIRMED';
   update public.catalog_mmv_fipe_mappings set status='CONFIRMED' where mmv_id=m and status='CANDIDATE';
   if exists(select from public.qa_s28e_windows where brand=b and planner_checkpoint is not null) then raise exception 'FIPE_NOT_WAKING_PLANNER %',b;end if;
  end if;
  select y.mmv_id into m from public.catalog_mmv_model_years y join public.catalog_mmvs cm on cm.id=y.mmv_id
   where public.qa_s28f_key(cm.brand)=b and y.status='ACTIVE' limit 1;
  if m is not null then
   update public.qa_s28e_windows set planner_checkpoint='fixture' where brand=b;
   update public.catalog_mmv_model_years set status='UNKNOWN' where mmv_id=m and status='ACTIVE';
   update public.catalog_mmv_model_years set status='ACTIVE' where mmv_id=m and status='UNKNOWN';
   if exists(select from public.qa_s28e_windows where brand=b and planner_checkpoint is not null) then raise exception 'MY_NOT_WAKING_PLANNER %',b;end if;
  end if;
  -- A new draft reuses a real price; published economic identity stays immutable.
  checkpoint:=public.qa_s28e_checkpoint(p);replan:=public.qa_s28l_replan_revision(p);
  update public.qa_s28e_windows set planner_checkpoint='fixture' where brand=b;
  insert into public.product_public_prices(product_id,amount,currency_code,starts_on,status,source_type,
   source_snapshot,created_by,price_type,ends_on,source_reference)
   select pp.product_id,pp.amount,pp.currency_code,
    (select max(starts_on)+1 from public.product_public_prices existing where existing.product_id=pp.product_id),
    'draft',pp.source_type,pp.source_snapshot,p.actor_id,pp.price_type,null,pp.source_reference
   from public.product_public_prices pp join public.products ppd on ppd.id=pp.product_id
   where public.qa_s28f_key(ppd.brand)=b order by pp.id limit 1;
  if exists(select from public.qa_s28e_windows where brand=b and planner_checkpoint is not null) then raise exception 'PRICE_NOT_WAKING_PLANNER %',b;end if;
  if checkpoint=public.qa_s28e_checkpoint(p) or replan=public.qa_s28l_replan_revision(p)
   then raise exception 'OTHER_BRAND_CHECKPOINT_CAN_MASK_WRITE %',b;end if;
 end loop;
 -- One rate limit holds ALL FIPE brands, not just the failed target.
 select * into strict j from public.agent_jobs where job_type='FIPE_DISCOVERY' order by created_at desc limit 1;
 insert into public.agent_jobs(id,job_type,status,market,brand,input,created_by,claimed_at)
  values(fid,'FIPE_DISCOVERY','RUNNING','BR','BAIC',j.input-'s28Planner',p.actor_id,stamp);
 perform public.qa_runtime_record_failure(fid,stamp,'{"version":"RUNTIME_FAILURE_V1","failureClass":"SOURCE_UNAVAILABLE","code":"FIPE_RATE_LIMITED","sqlstate":null,"recovery":"SHARED_SOURCE_COOLDOWN","retryAfterMs":7200000,"maximumAttempts":3}');
 update public.agent_jobs set status='FAILED',completed_at=now(),error='{"code":"FIPE_RATE_LIMITED"}' where id=fid;
 j.id:=gen_random_uuid();j.status:='QUEUED';j.brand:='GWM';
 c:=public.qa_runtime_job_contract(p,j);
 if c->>'reason'<>'FIPE_SOURCE_COOLDOWN' or c->>'allowed'<>'false' then raise exception 'GLOBAL_FIPE_COOLDOWN_FAILED %',c;end if;
 if not exists(select from public.qa_runtime_job_state where job_id=fid and retry_at>=now()+interval '119 minutes') then raise exception 'RETRY_AFTER_LOST';end if;
 if (select md5(to_jsonb(current_policy)::text) from public.qa_execution_policy_revisions current_policy
  order by version desc limit 1)<>policy_hash then raise exception 'POLICY_FIXTURE_CHANGED';end if;
 c:=public.qa_autonomy_coverage();
 if c->>'policyVersion'<>'701' or (c->>'total')::int<>(select count(*) from public.products scoped_product
  where scoped_product.is_active and p.profiles#>>array['brandControls',public.qa_s28f_key(scoped_product.brand),'enabled']='true')
  or has_function_privilege('authenticated','public.qa_autonomy_coverage()','execute')
  or has_function_privilege('anon','public.qa_autonomy_coverage()','execute')
 then raise exception 'COVERAGE_SCOPE_OR_ACL_FAILED';end if;
end $test$;
rollback;
