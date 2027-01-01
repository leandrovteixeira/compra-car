-- Observed QA batch-item table, omitted from the older structural fixture.
do $c$ begin if not exists(select from pg_constraint where conrelid='public.watcher_batches'::regclass and contype='p') then alter table public.watcher_batches add constraint watcher_batches_pkey primary key(id);end if;end $c$;
create table public.watcher_batch_items("batch_id" uuid not null,"feed_item_id" uuid not null,"revision_id" uuid not null,"observed_at" timestamp with time zone not null,"decision" text not null);
alter table public.watcher_batch_items add constraint "watcher_batch_items_batch_id_fkey" FOREIGN KEY (batch_id) REFERENCES watcher_batches(id) ON DELETE RESTRICT;
alter table public.watcher_batch_items add constraint "watcher_batch_items_decision_check" CHECK ((decision = ANY (ARRAY['NEW'::text, 'UPDATED'::text, 'UNCHANGED'::text])));
alter table public.watcher_batch_items add constraint "watcher_batch_items_feed_item_id_fkey" FOREIGN KEY (feed_item_id) REFERENCES watcher_feed_items(id) ON DELETE RESTRICT;
alter table public.watcher_batch_items add constraint "watcher_batch_items_pkey" PRIMARY KEY (batch_id, feed_item_id);
alter table public.watcher_batch_items add constraint "watcher_batch_items_revision_id_fkey" FOREIGN KEY (revision_id) REFERENCES watcher_article_revisions(id) ON DELETE RESTRICT;
