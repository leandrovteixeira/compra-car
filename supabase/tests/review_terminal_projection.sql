begin;
set local statement_timeout='20s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $test$
declare target uuid;p public.qa_execution_policy_revisions;receipt jsonb;prior_revision int;
begin
 select s.entity_id,s.revision into strict target,prior_revision from public.qa_review_readiness s
  join public.agent_fipe_mapping_candidates c on c.id=s.entity_id
  where s.entity_kind='FIPE' and c.decision in('ACCEPT','REJECT') order by s.entity_id limit 1;
 update public.qa_review_readiness set status='HUMAN',input_hash=repeat('0',32),checked_at='2000-01-01' where entity_kind='FIPE' and entity_id=target;
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 receipt:=public.qa_review_readiness_tick(p);
 if (receipt->>'checked')::int>4 or receipt->>'providerCalls'<>'0' then raise exception 'BOUNDS_OR_FINANCE_CHANGED';end if;
 if not exists(select from public.qa_review_readiness where entity_kind='FIPE' and entity_id=target
  and status='DECIDED' and reason='DECISION_RETAINED' and revision=prior_revision+1)
 then raise exception 'TERMINAL_PROJECTION_STALE';end if;
 if not exists(select from public.qa_review_readiness_events where entity_kind='FIPE' and entity_id=target and revision=prior_revision+1
  and contract->>'status'='DECIDED') then raise exception 'RECONCILIATION_AUDIT_MISSING';end if;
end $test$;
rollback;
