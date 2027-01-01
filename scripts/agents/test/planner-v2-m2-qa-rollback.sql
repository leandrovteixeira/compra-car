-- Real QA regression. Every catalog/source edit below is inside a rolled-back subtransaction.
-- No review decision, job, send or financial reservation is requested.
do $test$
declare before_events bigint;before_jobs bigint;before_reservations bigint;before_catalog text;before_finance text;
 pr record;s public.agent_source_snapshots;clone public.agent_source_snapshots;n integer:=0;inside_events bigint;started timestamptz:=clock_timestamp();
begin
 select count(*) into before_events from bootsy_planner_v2.outbox;
 select count(*) into before_jobs from public.agent_jobs;
 select count(*) into before_reservations from public.agent_spend_reservations;
 select md5(string_agg(row_to_json(p)::text,'' order by id)) into before_catalog from public.products p;
 select md5(string_agg(row_to_json(r)::text,'' order by id)) into before_finance from public.agent_spend_reservations r;
 begin
  for pr in select distinct on(public.qa_s28f_key(x.brand)) x.id,x.brand from public.products x
   cross join lateral(select * from public.qa_execution_policy_revisions order by version desc limit 1)p
   where x.is_active and p.profiles#>>array['brandControls',public.qa_s28f_key(x.brand),'enabled']='true'
   order by public.qa_s28f_key(x.brand),x.id loop
   update public.products set is_public=not coalesce(is_public,false) where id=pr.id;
   n:=n+1;
  end loop;
  select count(*) into inside_events from bootsy_planner_v2.outbox;
  if n<>5 or inside_events<>before_events+5 then raise exception 'M2_MULTIBRAND_CAPTURE_FAILED';end if;
  if (select count(*) from public.agent_jobs)<>before_jobs or (select count(*) from public.agent_spend_reservations)<>before_reservations
  then raise exception 'M2_OPERATIONAL_SIDE_EFFECT';end if;
  raise exception using errcode='P0002',message='M2_EXPECTED_ROLLBACK';
 exception when no_data_found then
  if sqlerrm<>'M2_EXPECTED_ROLLBACK' then raise;end if;
 end;
 if (select count(*) from bootsy_planner_v2.outbox)<>before_events then raise exception 'M2_EVENT_ROLLBACK_FAILED';end if;
 if (select md5(string_agg(row_to_json(p)::text,'' order by id)) from public.products p) is distinct from before_catalog then raise exception 'M2_CATALOG_ROLLBACK_FAILED';end if;
 begin
  select * into strict s from public.agent_source_snapshots where http_status=200 and content_sha256 ~ '^[a-f0-9]{64}$'
   order by observed_at desc,id desc limit 1;
  clone:=s;clone.id:=gen_random_uuid();clone.observed_at:=clock_timestamp();clone.created_at:=clock_timestamp();
  insert into public.agent_source_snapshots(id,market,brand_identity_id,brand,source_url,source_type,http_status,etag,last_modified,content_length,content_sha256,normalized_sha256,semantic_document,observed_at,created_at)
  values(clone.id,clone.market,clone.brand_identity_id,clone.brand,clone.source_url,clone.source_type,clone.http_status,clone.etag,clone.last_modified,clone.content_length,clone.content_sha256,clone.normalized_sha256,clone.semantic_document,clone.observed_at,clone.created_at);
  clone.id:=gen_random_uuid();clone.http_status:=304;clone.observed_at:=clone.observed_at+interval '1 microsecond';
  insert into public.agent_source_snapshots(id,market,brand_identity_id,brand,source_url,source_type,http_status,etag,last_modified,content_length,content_sha256,normalized_sha256,semantic_document,observed_at,created_at)
  values(clone.id,clone.market,clone.brand_identity_id,clone.brand,clone.source_url,clone.source_type,clone.http_status,clone.etag,clone.last_modified,clone.content_length,clone.content_sha256,clone.normalized_sha256,clone.semantic_document,clone.observed_at,clone.created_at);
  if (select count(*) from bootsy_planner_v2.outbox)<>before_events then raise exception 'M2_OBSERVATION_NOISE_EVENT';end if;
  raise exception using errcode='P0002',message='M2_EXPECTED_NOISE_ROLLBACK';
 exception when no_data_found then
  if sqlerrm<>'M2_EXPECTED_NOISE_ROLLBACK' then raise;end if;
 end;
 begin
  update bootsy_planner_v2.sources set enabled=false;
  update public.products set is_public=not coalesce(is_public,false) where id=(select min(id) from public.products where is_active);
  if (select count(*) from bootsy_planner_v2.outbox)<>before_events then raise exception 'M2_CAPTURE_ROLLBACK_GUARD_FAILED';end if;
  raise exception using errcode='P0002',message='M2_EXPECTED_CAPTURE_ROLLBACK';
 exception when no_data_found then
  if sqlerrm<>'M2_EXPECTED_CAPTURE_ROLLBACK' then raise;end if;
 end;
 if exists(select from bootsy_planner_v2.sources where not enabled) then raise exception 'M2_CAPTURE_NOT_RESTORED';end if;
 if (select md5(string_agg(row_to_json(r)::text,'' order by id)) from public.agent_spend_reservations r) is distinct from before_finance then raise exception 'M2_FINANCIAL_HISTORY_CHANGED';end if;
 perform set_config('bootsy.m2_probe',jsonb_build_object('version','PLANNER_V2_M2_QA_ROLLBACK_V1','passed',true,
  'brandsTested',n,'eventsSeenInsideTransaction',inside_events-before_events,'eventsPersistedByProbe',0,
  'jobsCreated',0,'reservationsCreated',0,'noiseCases',2,'captureRollbackRestored',true,
  'catalogHash',before_catalog,'financialHash',before_finance,'durationMs',extract(epoch from clock_timestamp()-started)*1000)::text,true);
end $test$;
select current_setting('bootsy.m2_probe')::jsonb as receipt;
