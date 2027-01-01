-- Actual QA collector transaction. Fixture-only, no replacement business validation.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.watcher_persist_batch(p_batch_id uuid, p_token uuid, p_config_version bigint, p_state_version bigint, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare s public.watcher_sources; st public.watcher_source_state; b public.watcher_batches; f public.watcher_feed_items;
 o jsonb; item jsonb; cp jsonb; observed timestamptz; source_id_value text; payload_hash_value text;
 article_id_value uuid; revision_id_value uuid; feed_id_value uuid; item_key_value text; fingerprint_value text; decision_value text; seen_keys text[]:='{}';
 advance_value boolean; n timestamptz; failure_code_value text;
begin
 if coalesce((p_batch_id is null or p_config_version is null or p_config_version<1 or p_state_version is null or p_state_version<0),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 if coalesce((public.watcher_exact_object(p_payload,array['batch','checkpoint','advanceCheckpoint','checkpointBlockedReason','diagnostics']) is not true or octet_length(p_payload::text)>2097152),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 if coalesce((public.watcher_exact_object(p_payload->'batch',array['schemaVersion','sourceId','observedAt','observations','failures']) is not true or public.watcher_strings_ok(p_payload->'batch',array['schemaVersion','sourceId','observedAt'],array[]::text[]) is not true or p_payload#>>'{batch,schemaVersion}'<>'watcher-ingestion/1' or jsonb_typeof(p_payload#>'{batch,observations}')<>'array' or jsonb_typeof(p_payload#>'{batch,failures}')<>'array' or jsonb_typeof(p_payload->'diagnostics')<>'array' or jsonb_typeof(p_payload->'advanceCheckpoint')<>'boolean'),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 if coalesce((jsonb_array_length(p_payload#>'{batch,observations}')>100 or jsonb_array_length(p_payload#>'{batch,failures}')>100 or jsonb_array_length(p_payload->'diagnostics')>301),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 source_id_value:=p_payload#>>'{batch,sourceId}'; observed:=(p_payload#>>'{batch,observedAt}')::timestamptz;
 cp:=p_payload->'checkpoint'; advance_value:=(p_payload->>'advanceCheckpoint')::boolean;
 if coalesce((observed is null or not isfinite(observed) or observed>clock_timestamp()+interval '5 minutes' or public.watcher_exact_object(cp,array['sourceId','etag','lastModified','lastSuccessfulObservedAt']) is not true or public.watcher_strings_ok(cp,array['sourceId'],array['etag','lastModified','lastSuccessfulObservedAt']) is not true or cp->>'sourceId'<>source_id_value or (cp->>'etag' is not null and not public.watcher_text_ok(cp->>'etag',1024)) or (cp->>'lastModified' is not null and not public.watcher_text_ok(cp->>'lastModified',128))),true) then raise exception 'WATCHER_INVALID_CHECKPOINT'; end if;
 if coalesce((p_payload->>'checkpointBlockedReason' is not null and p_payload->>'checkpointBlockedReason' not in ('CONFLICT','LIMIT_EXCEEDED')),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 for o in select value from jsonb_array_elements(p_payload->'diagnostics') loop
  if coalesce((public.watcher_exact_object(o,array['code','itemIndex']) is not true or jsonb_typeof(o->'code')<>'string' or jsonb_typeof(o->'itemIndex') not in ('number','null') or o->>'code' not in ('MISSING_DATE','INVALID_DATE','INVALID_ITEM','EXCERPT_TRUNCATED','ITEMS_TRUNCATED') or (o->>'itemIndex' is not null and (o->>'itemIndex')::integer<0)),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 end loop;
 for o in select value from jsonb_array_elements(p_payload#>'{batch,failures}') loop
  if coalesce((public.watcher_exact_object(o,array['sourceId','itemKey','observedAt','stage','code','retryable']) is not true or public.watcher_strings_ok(o,array['sourceId','observedAt','stage','code'],array['itemKey']) is not true or o->>'sourceId'<>source_id_value or o->>'stage' not in ('FETCH','PARSE','NORMALIZE','PERSIST') or o->>'code' not in ('UNAVAILABLE','TIMEOUT','LIMIT_EXCEEDED','INVALID_FEED','INVALID_ITEM','CONFLICT') or jsonb_typeof(o->'retryable')<>'boolean' or (o->>'observedAt')::timestamptz>observed or (o->>'itemKey' is not null and o->>'itemKey' !~ '^watcher-item/1:sha256:[a-f0-9]{64}$')),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 end loop;
 if advance_value and (jsonb_array_length(p_payload#>'{batch,failures}')<>0 or p_payload->>'checkpointBlockedReason' is not null or exists(select 1 from jsonb_array_elements(p_payload->'diagnostics') d where d->>'code'<>'MISSING_DATE') or (cp->>'lastSuccessfulObservedAt')::timestamptz is distinct from observed) then raise exception 'WATCHER_CHECKPOINT_BLOCKED'; end if;
 if coalesce((not advance_value and jsonb_array_length(p_payload#>'{batch,failures}')=0 and p_payload->>'checkpointBlockedReason' is null),true) then raise exception 'WATCHER_INVALID_BATCH'; end if;
 payload_hash_value:=encode(sha256(convert_to(jsonb_build_array(p_config_version,p_payload)::text,'UTF8')),'hex');
 -- Receipt first: a lost response can be recovered even after its original lease expired/released.
 perform pg_advisory_xact_lock(hashtextextended(p_batch_id::text,0));
 select * into b from public.watcher_batches where id=p_batch_id;
 if found then
  if b.source_id<>source_id_value or b.payload_hash<>payload_hash_value then raise exception 'WATCHER_CONTENT_CONFLICT'; end if;
  return public.watcher_batch_receipt(b,true);
 end if;
 select * into strict s from public.watcher_sources where id=source_id_value for share;
 select * into strict st from public.watcher_source_state where source_id=source_id_value for update;
 n:=clock_timestamp();
 if st.lease_token is distinct from p_token or st.lease_expires_at is null or st.lease_expires_at<=n then raise exception 'WATCHER_STALE_LEASE'; end if;
 if s.definition->>'enabled'<>'true' or s.config_version<>p_config_version or st.state_version<>p_state_version or (st.last_attempt_at is not null and observed<st.last_attempt_at) then raise exception 'WATCHER_STALE_STATE'; end if;
 insert into public.watcher_batches(id,source_id,source_snapshot,config_version,payload_hash,observed_at,status,checkpoint_advanced,state_version,failures,diagnostics,blocked_reason)
 values(p_batch_id,s.id,to_jsonb(s),s.config_version,payload_hash_value,observed,case when advance_value then 'COMMITTED' when jsonb_array_length(p_payload#>'{batch,observations}')>0 then 'PARTIAL' else 'FAILED' end,advance_value,st.state_version+1,p_payload#>'{batch,failures}',p_payload->'diagnostics',p_payload->>'checkpointBlockedReason') returning * into b;
 -- Canonical URL order gives concurrent sources a consistent article-row lock order.
 for o in select value from jsonb_array_elements(p_payload#>'{batch,observations}') order by value#>>'{item,url}',value->>'itemKey',value->>'evidenceFingerprint' loop
  if coalesce((public.watcher_exact_object(o,array['item','itemKey','evidenceFingerprint','observedAt']) is not true or public.watcher_strings_ok(o,array['itemKey','evidenceFingerprint','observedAt'],array[]::text[]) is not true),true) then raise exception 'WATCHER_INVALID_OBSERVATION'; end if;
  item:=o->'item';
  if coalesce((public.watcher_exact_object(item,array['sourceId','guid','url','title','excerpt','publishedAt','updatedAt']) is not true or item->>'sourceId'<>s.id or public.watcher_url_ok(item->>'url') is not true or (o->>'observedAt')::timestamptz>observed or (o->>'observedAt')::timestamptz is null or not isfinite((o->>'observedAt')::timestamptz)),true) then raise exception 'WATCHER_INVALID_OBSERVATION'; end if;
  if item->>'publishedAt' is not null then
   if coalesce((item->>'publishedAt'<>to_char((item->>'publishedAt')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')),true) then raise exception 'WATCHER_INVALID_OBSERVATION'; end if;
  end if;
  if item->>'updatedAt' is not null then
   if coalesce((item->>'updatedAt'<>to_char((item->>'updatedAt')::timestamptz at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') or (item->>'publishedAt' is not null and (item->>'updatedAt')::timestamptz<(item->>'publishedAt')::timestamptz)),true) then raise exception 'WATCHER_INVALID_OBSERVATION'; end if;
  end if;
  item_key_value:=public.watcher_array_digest('watcher-item/1',array[s.id,case when item->>'guid' is null then 'URL' else 'GUID' end,coalesce(item->>'guid',item->>'url')]);
  fingerprint_value:=public.watcher_array_digest('watcher-evidence/1',array['watcher-url/1',item_key_value,item->>'url',item->>'title',item->>'excerpt',item->>'publishedAt',item->>'updatedAt']);
  if o->>'itemKey' is distinct from item_key_value or o->>'evidenceFingerprint' is distinct from fingerprint_value then raise exception 'WATCHER_INVALID_FINGERPRINT'; end if;
  if item_key_value=any(seen_keys) then raise exception 'WATCHER_BATCH_CONFLICT'; end if;
  seen_keys:=array_append(seen_keys,item_key_value);
  insert into public.watcher_articles(canonical_url,first_seen_at,last_seen_at) values(item->>'url',(o->>'observedAt')::timestamptz,(o->>'observedAt')::timestamptz)
   on conflict(canonical_url) do update set first_seen_at=least(watcher_articles.first_seen_at,excluded.first_seen_at),last_seen_at=greatest(watcher_articles.last_seen_at,excluded.last_seen_at) returning id into article_id_value;
  select * into f from public.watcher_feed_items where source_id=s.id and item_key=item_key_value for update;
  if not found then
   feed_id_value:=gen_random_uuid(); revision_id_value:=gen_random_uuid(); decision_value:='NEW';
   insert into public.watcher_feed_items(id,source_id,item_key,guid,article_id,current_revision_id,current_observed_at,first_seen_at,last_seen_at)
    values(feed_id_value,s.id,item_key_value,item->>'guid',article_id_value,revision_id_value,(o->>'observedAt')::timestamptz,(o->>'observedAt')::timestamptz,(o->>'observedAt')::timestamptz);
  else
   if (o->>'observedAt')::timestamptz<f.last_seen_at then raise exception 'WATCHER_STALE_STATE'; end if;
   feed_id_value:=f.id;
   select id into revision_id_value from public.watcher_article_revisions where feed_item_id=f.id and evidence_fingerprint=fingerprint_value;
   if revision_id_value is null then revision_id_value:=gen_random_uuid(); end if;
   decision_value:=case when f.current_revision_id=revision_id_value then 'UNCHANGED' else 'UPDATED' end;
  end if;
  insert into public.watcher_article_revisions(id,article_id,feed_item_id,evidence_fingerprint,item_payload,first_observed_at)
   values(revision_id_value,article_id_value,feed_id_value,fingerprint_value,item,(o->>'observedAt')::timestamptz) on conflict(feed_item_id,evidence_fingerprint) do nothing;
  if not exists(select 1 from public.watcher_article_revisions where id=revision_id_value and article_id=article_id_value and item_payload=item) then raise exception 'WATCHER_CONTENT_CONFLICT'; end if;
  update public.watcher_feed_items set article_id=article_id_value,current_revision_id=revision_id_value,current_observed_at=case when decision_value='UNCHANGED' then current_observed_at else (o->>'observedAt')::timestamptz end,last_seen_at=greatest(last_seen_at,(o->>'observedAt')::timestamptz) where id=feed_id_value;
  insert into public.watcher_batch_items(batch_id,feed_item_id,revision_id,observed_at,decision) values(p_batch_id,feed_id_value,revision_id_value,(o->>'observedAt')::timestamptz,decision_value);
 end loop;
 -- Recheck after all writes: expiry during persistence rolls the ENTIRE transaction back.
 if st.lease_expires_at<=clock_timestamp() then raise exception 'WATCHER_STALE_LEASE'; end if;
 failure_code_value:=coalesce(p_payload#>>'{batch,failures,0,code}',p_payload->>'checkpointBlockedReason');
 update public.watcher_source_state set state_version=b.state_version,last_attempt_at=observed,
 etag=case when advance_value then cp->>'etag' else etag end,last_modified=case when advance_value then cp->>'lastModified' else last_modified end,
 last_successful_observed_at=case when advance_value then observed else last_successful_observed_at end,
 consecutive_failures=case when advance_value then 0 else consecutive_failures+1 end,last_failure_code=case when advance_value then null else failure_code_value end,
 lease_token=null,lease_owner=null,lease_expires_at=null where source_id=s.id;
 return public.watcher_batch_receipt(b,false);
end $function$
;
