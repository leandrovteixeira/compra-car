-- QA ONLY. Run after the migration, or prepend its SQL inside this transaction.
-- All fixtures, job execution, simulated decisions and window changes ROLLBACK.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
create temp table legacy_before as select public.qa_review_archive_snapshot() snapshot;
create temp table legacy_archive_before as select md5(coalesce(string_agg(to_jsonb(e)::text,'' order by batch_id,entity_kind,entity_id),'')) checksum from public.qa_review_archive_entries e;
create temp table legacy_product_before as select id,to_jsonb(target)-'mmv_id'-'updated_at' preserved from public.products target;

do $regression$
declare p public.qa_execution_policy_revisions; original public.qa_execution_policy_revisions;
 n integer; after_n integer; i integer; a jsonb; result jsonb; f public.agent_findings;
 x public.products; baseline jsonb; snap jsonb;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1; original:=p;
 select snapshot into baseline from pg_temp.legacy_before;
 if public.qa_legacy_mmv_label(' A  B ')<>'a b' or public.qa_legacy_mmv_label('A-B')=public.qa_legacy_mmv_label('AB')
 then raise exception 'LABEL_NORMALIZATION_COLLAPSES_IDENTITY';end if;
 -- Real reference gap, including an explicit current evaluation of archived evidence.
 a:=public.qa_legacy_mmv_assess(1173);
 if a->>'state'<>'REVIEW_REQUIRED' or a->>'mmvId' is not null
  or (select count(*) from public.product_specs where product_id=1173)<>151
 then raise exception 'ORA5_UNSAFE_MATCH_OR_SPEC_LOSS';end if;
 if a is distinct from public.qa_legacy_mmv_assess(1173) then raise exception 'UNSTABLE_EVIDENCE_VERSION';end if;
 if public.qa_legacy_mmv_assess(1296)->>'reason'<>'ALREADY_LINKED_OR_INACTIVE'
  or public.qa_legacy_mmv_assess(1297)->>'reason'<>'ALREADY_LINKED_OR_INACTIVE'
  or public.qa_legacy_mmv_assess(1233)->>'reason'<>'ALREADY_LINKED_OR_INACTIVE'
  or public.qa_legacy_mmv_assess(1234)->>'reason'<>'ALREADY_LINKED_OR_INACTIVE'
 then raise exception 'LINKED_BASELINE_NOT_PRESERVED';end if;
 select count(*) into n from public.agent_jobs;
 p.paused:=true;perform public.qa_legacy_mmv_tick(p);p:=original;
 update public.qa_budget_policy set enabled=false where singleton;
 perform public.qa_legacy_mmv_tick(p);
 update public.qa_budget_policy set enabled=true where singleton;
 if (select count(*) from public.agent_jobs)<>n then raise exception 'PAUSE_OR_GATE_IGNORED';end if;
 -- Natural scheduling is simulated ONLY inside this rolled-back regression.
 update public.qa_s28e_windows set scanned_at=now(),next_at=now()+interval '6 hours' where agent in('MMV_DISCOVERY','PRODUCT_YEAR');
 p.profiles:=jsonb_set(p.profiles,'{agentControls,MMV_DISCOVERY}','false');
 perform public.qa_legacy_mmv_tick(p);p:=original;
 if (select count(*) from public.agent_jobs)<>n then raise exception 'AGENT_OFF_IGNORED';end if;
 for i in 1..8 loop
  select count(*) into n from public.agent_jobs;
  perform public.qa_legacy_mmv_tick(p);
  select count(*) into after_n from public.agent_jobs;
  if after_n-n>8 then raise exception 'UNBOUNDED_BATCH';end if;
 end loop;
 if exists(select from public.qa_legacy_mmv_reconciliations where outcome in('BACKOFF','WAIT_CHANGED_EVIDENCE'))
 then raise exception 'RECONCILIATION_EXECUTION_ERROR %',(select jsonb_agg(receipt) from public.qa_legacy_mmv_reconciliations where outcome in('BACKOFF','WAIT_CHANGED_EVIDENCE'));end if;
 if (select count(*) from public.qa_legacy_mmv_reconciliations r join public.products target on target.id=r.product_id where target.brand='GWM')<>10
 then raise exception 'GWM_COVERAGE_INCOMPLETE';end if;
 if exists(select from public.qa_legacy_mmv_reconciliations r join public.products target on target.id=r.product_id where target.brand='Ford')
 then raise exception 'DISABLED_BRAND_PROCESSED';end if;
 select * into f from public.agent_findings where id=(select finding_id from public.qa_legacy_mmv_reconciliations where product_id=1173);
 if f.id is null or not public.qa_review_active('FINDING',f.id) then raise exception 'CURRENT_REVIEW_NOT_ACTIONABLE';end if;
 insert into public.agent_reviews(finding_id,decision,note,reviewed_by)
 values(f.id,'REJECT','ROLLED BACK REGRESSION: same evidence must not retry',p.actor_id);
 select count(*) into n from public.agent_jobs;
 for i in 1..8 loop perform public.qa_legacy_mmv_tick(p);end loop;
 if (select count(*) from public.agent_jobs)<>n then raise exception 'UNCHANGED_EVIDENCE_REPEATED';end if;
 -- Verify exact reuse with an already approved real identity/MY, then restore it.
 select * into x from public.products where id=1233;
 update public.products set mmv_id=null where id=x.id;
 a:=public.qa_legacy_mmv_assess(x.id);
 if a->>'state'<>'EXACT_MATCH' then raise exception 'APPROVED_EXACT_IDENTITY_NOT_REUSED %',a-'sources';end if;
 result:=public.qa_legacy_mmv_link(x.id,a->>'evidenceVersion');
 if (select mmv_id from public.products where id=x.id) is distinct from x.mmv_id
  or result->>'productReused'<>'true' then raise exception 'EXACT_LINK_FAILED';end if;
 -- Only the association and update clock may change, even for products with prices.
 if exists(select from pg_temp.legacy_product_before b join public.products target using(id)
  where b.preserved is distinct from to_jsonb(target)-'mmv_id'-'updated_at') then raise exception 'PRODUCT_DATA_CHANGED';end if;
 snap:=public.qa_review_archive_snapshot();
 if snap->'product_specs'<>baseline->'product_specs' or snap->'product_public_prices'<>baseline->'product_public_prices'
  or snap->'agent_spend_reservations'<>baseline->'agent_spend_reservations'
  or snap->'qa_execution_policy_revisions'<>baseline->'qa_execution_policy_revisions'
  or snap->'catalog_mmvs'<>baseline->'catalog_mmvs' or snap->'catalog_mmv_model_years'<>baseline->'catalog_mmv_model_years'
 then raise exception 'PROTECTED_DATA_OR_FINANCE_CHANGED';end if;
 if (select checksum from pg_temp.legacy_archive_before) is distinct from
  (select md5(coalesce(string_agg(to_jsonb(e)::text,'' order by batch_id,entity_kind,entity_id),'')) from public.qa_review_archive_entries e)
 then raise exception 'ARCHIVE_CHANGED';end if;
end $regression$;
select 'PASS: bounded execution, GWM x10, Jeep/VW, current review, rejection dedupe, proven reuse, MY, gate, controls, archive, specs/prices/finance preserved; all ROLLBACK' regression;
rollback;
