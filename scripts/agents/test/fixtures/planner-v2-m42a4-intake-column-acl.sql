-- Actual QA column grants. Never inferred from service_role BYPASSRLS.
grant update("first_seen_at","last_seen_at") on public.watcher_articles to service_role;
grant update("article_id","current_revision_id","current_observed_at","last_seen_at") on public.watcher_feed_items to service_role;
grant update("state_version","etag","last_modified","last_successful_observed_at","last_attempt_at","consecutive_failures","last_failure_code","lease_token","lease_owner","lease_expires_at") on public.watcher_source_state to service_role;
