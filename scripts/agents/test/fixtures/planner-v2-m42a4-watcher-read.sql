-- Actual QA read and receipt definitions. Fixture-only, no production migration.
set check_function_bodies=off;
CREATE OR REPLACE FUNCTION public.watcher_batch_receipt(b watcher_batches, p_replayed boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('batch_id',b.id,'source_id',b.source_id,'status',b.status,'state_version',b.state_version,'checkpoint_advanced',b.checkpoint_advanced,'replayed',p_replayed);
$function$
;
CREATE OR REPLACE FUNCTION public.watcher_query(p_kind text, p_filter text DEFAULT NULL::text, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000 then raise exception 'WATCHER_INVALID_PAGE'; end if;
 case p_kind
 when 'SOURCES' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select * from public.watcher_sources order by id limit p_limit offset p_offset)t;
 when 'STATE' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select st.*,s.config_version from public.watcher_source_state st join public.watcher_sources s on s.id=st.source_id where st.source_id=p_filter)t;
 when 'ARTICLES' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select * from public.watcher_articles order by last_seen_at desc,id limit p_limit offset p_offset)t;
 when 'REVISIONS' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select * from public.watcher_article_revisions where article_id=p_filter::uuid order by first_observed_at desc,id limit p_limit offset p_offset)t;
 when 'SOURCE_ITEMS' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select f.*,r.item_payload,r.evidence_fingerprint from public.watcher_feed_items f join public.watcher_article_revisions r on r.id=f.current_revision_id where f.source_id=p_filter order by f.item_key limit p_limit offset p_offset)t;
 when 'SOURCE_REVISIONS' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select r.* from public.watcher_article_revisions r join public.watcher_feed_items f on f.id=r.feed_item_id where f.source_id=p_filter order by r.first_observed_at,r.id limit p_limit offset p_offset)t;
 when 'BATCHES' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select * from public.watcher_batches where source_id=p_filter order by observed_at desc,id limit p_limit offset p_offset)t;
 when 'CANDIDATES' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select * from public.watcher_candidates order by updated_at desc,id limit p_limit offset p_offset)t;
 when 'EVIDENCE' then select coalesce(jsonb_agg(to_jsonb(t)),'[]') into result from (select * from public.watcher_candidate_evidence where candidate_id=p_filter::uuid order by created_at,id limit p_limit offset p_offset)t;
 else raise exception 'WATCHER_INVALID_QUERY'; end case;
 return result;
end $function$
;
