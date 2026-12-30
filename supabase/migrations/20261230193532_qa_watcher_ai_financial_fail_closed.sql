-- QA: no current adapter atomically reserves global budget for this legacy claim.
-- Keep existing analysis jobs and all measured/UNKNOWN spend intact.
do $guard$ begin
 if md5(pg_get_functiondef('public.watcher_ai_claim_revision()'::regprocedure))<>'a413c4f1c44dfce5ab46e8f9c80b1ecc'
 then raise exception 'WATCHER_AI_CLAIM_CHANGED_REBASE_REQUIRED';end if;
end $guard$;
create or replace function public.watcher_ai_claim_revision()
returns table(revision_id uuid,article_title text,article_excerpt text)
language plpgsql set search_path='' as $fn$
begin
 -- ON/schedule authorizes collection; it cannot replace a financial preflight.
 -- A future integrated adapter must replace this contract with atomic reservations,
 -- global concurrency and actual/UNKNOWN reconciliation before any provider send.
 raise log 'WATCHER_AI_BLOCKED_GLOBAL_FINANCIAL_ADAPTER_REQUIRED';
 return;
end $fn$;
