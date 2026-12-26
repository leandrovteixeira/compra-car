-- Real function copies and real QA baseline in TEMP tables only. No public jobs, runs,
-- decisions, canonical rows, or paid calls are written. ROLLBACK removes all fixtures.
begin;
set local search_path=pg_temp,public;
do $copy$
declare n text; f record; src text; names text[]:=array[
 'products','specs','product_specs','product_public_prices','product_fipe_map','catalog_mmvs','catalog_mmv_model_years',
 'catalog_mmv_fipe_mappings','brand_connectors','agent_findings','agent_reviews','agent_review_cases','agent_decision_events','agent_mmv_identity_reviews',
 'agent_evidence','agent_jobs','agent_runs','agent_dependency_nodes','agent_dependency_events','agent_source_snapshots','agent_source_change_events',
 'agent_spec_documents','agent_spec_source_validities','agent_spec_validity_changes','agent_spec_source_validity_decisions','agent_spec_coverage',
 'agent_spend_reservations','agent_ai_usage_events','agent_spend_budgets','qa_execution_policy_revisions','qa_budget_policy','qa_s28e_windows',
 'agent_fipe_mapping_candidates','agent_fipe_model_year_candidates',
 'qa_review_archive_batches','qa_review_archive_entries','qa_review_assessment_contexts'];
begin
 foreach n in array names loop
  if n like 'qa_review_%' then
   execute format('create temp table %I (like public.%I including all)',n,n);
  else execute format('create temp table %I as select * from public.%I',n,n);end if;
 end loop;
 for f in select p.oid from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public'
  and (p.proname like 'qa_review_%' or p.proname in('qa_archive_review_queue','qa_reverse_review_archive'))
  order by case p.proname when 'qa_review_stable_json' then 1 when 'qa_review_condition' then 2 when 'qa_review_evidence' then 3 when 'qa_review_context' then 4 when 'qa_review_capture_context' then 5 when 'qa_review_state' then 6 when 'qa_review_active' then 7 else 8 end loop
  src:=pg_get_functiondef(f.oid);
  src:=replace(src,'FUNCTION public.','FUNCTION pg_temp.');
  src:=regexp_replace(src,'public[.](qa_review_[a-z_]+|qa_archive_review_queue|qa_reverse_review_archive)','pg_temp.\1','g');
  foreach n in array names loop
   src:=replace(src,'public.'||n,'pg_temp.'||n);
   src:=regexp_replace(src,'(?<![a-zA-Z0-9_.])'||n||'(?=[ ,;)])','pg_temp.'||n,'g');
  end loop;
  src:=replace(src,'from public.%I','from pg_temp.%I');
  if src ~* '(insert into|update|delete from) public[.]' then raise exception 'Unexpected public writer';end if;
  execute src;
 end loop;
end $copy$;
create trigger qa_review_capture_context after insert on pg_temp.agent_findings for each row execute function pg_temp.qa_review_capture_context();
create trigger qa_review_history_guard before insert on pg_temp.agent_reviews for each row execute function pg_temp.qa_review_archive_guard();
create trigger qa_review_finding_frozen before update or delete on pg_temp.agent_findings for each row execute function pg_temp.qa_review_archive_guard();

do $cases$
declare first_result jsonb; second_result jsonb; before_state jsonb; original pg_temp.agent_findings;
 fresh pg_temp.agent_findings; r pg_temp.agent_runs; j pg_temp.agent_jobs; ev pg_temp.agent_evidence;
 verdict jsonb; caught boolean; new_run uuid:=gen_random_uuid(); new_finding uuid:=gen_random_uuid(); human pg_temp.agent_reviews;
begin
 before_state:=pg_temp.qa_review_archive_snapshot();
 first_result:=pg_temp.qa_archive_review_queue('REGRESSION_TEMP_BASELINE');
 if pg_temp.qa_review_archive_snapshot()<>before_state then raise exception 'Original data changed';end if;
 second_result:=pg_temp.qa_archive_review_queue('REGRESSION_TEMP_BASELINE');
 if first_result->>'batchId'<>second_result->>'batchId' or second_result->>'idempotent'<>'true' then raise exception 'Archive not idempotent';end if;
 if exists(select from pg_temp.agent_findings f where f.requires_review and pg_temp.qa_review_active('FINDING',f.id))
  or exists(select from pg_temp.agent_review_cases c where pg_temp.qa_review_active('CASE',c.id))
  or exists(select from pg_temp.agent_fipe_mapping_candidates c where c.decision='PENDING' and pg_temp.qa_review_active('FIPE',c.id))
 then raise exception 'Initial active queue not empty';end if;
 select f.* into strict original from pg_temp.agent_findings f join pg_temp.qa_review_archive_entries e on e.finding_id=f.id
  where f.requires_review and not e.canonical_resolved and f.finding_type not in('NEW_MODEL','NEW_VERSION','NEW_PRODUCT_YEAR','NEW_MODEL_YEAR','FIPE_MAPPING','FIPE_MAPPING_CANDIDATE')
  and exists(select from pg_temp.products p where p.id::text=coalesce(f.subject->>'productId',f.proposal->>'productId'))
  and coalesce(f.payload->>'reasonCode','') !~ '(RETROACTIVE|SUPERSEDED|OBSOLETE)' limit 1;
 caught:=false;
 begin perform pg_temp.qa_review_assert_active('FINDING',original.id);exception when sqlstate '55000' then caught:=true;end;
 if not caught then raise exception 'Archived approval allowed';end if;
 caught:=false;
 begin update pg_temp.agent_findings set title='Forbidden' where id=original.id;exception when sqlstate '55000' then caught:=true;end;
 if not caught then raise exception 'Archived evidence mutated';end if;
 select * into r from pg_temp.agent_runs where id=original.run_id;
 r.id:=new_run;r.started_at:=clock_timestamp();r.status:='COMPLETED';
 insert into pg_temp.agent_runs select r.*;
 fresh:=original;fresh.id:=new_finding;fresh.run_id:=new_run;fresh.created_at:=clock_timestamp();
 insert into pg_temp.agent_findings select fresh.*;
 insert into pg_temp.agent_evidence select (jsonb_populate_record(null::pg_temp.agent_evidence,to_jsonb(e)||jsonb_build_object('id',gen_random_uuid(),'finding_id',new_finding))).* from pg_temp.agent_evidence e where e.finding_id=original.id;
 verdict:=pg_temp.qa_review_state('FINDING',new_finding);
 if verdict->>'reason'<>'UNCHANGED_BASELINE_EVIDENCE' then raise exception 'Unchanged evidence repopulated: %',verdict;end if;
 -- A real new source fingerprint is evaluated by the actual function, not a mocked state.
 select * into ev from pg_temp.agent_evidence limit 1;
 ev.id:=gen_random_uuid();ev.finding_id:=new_finding;ev.evidence_fingerprint:='regression-official-new-source';
 insert into pg_temp.agent_evidence select ev.*;
 verdict:=pg_temp.qa_review_state('FINDING',new_finding);
 if verdict->>'reason'<>'NEW_RELEVANT_EVIDENCE' then raise exception 'New evidence not eligible: %',verdict;end if;
 perform pg_temp.qa_review_assert_active('FINDING',new_finding);
 select * into human from pg_temp.agent_reviews limit 1;
 human.id:=gen_random_uuid();human.finding_id:=new_finding;human.decision:='ACCEPT';human.note:='Regression human decision';human.created_at:=clock_timestamp();
 insert into pg_temp.agent_reviews select human.*;
 if not exists(select from pg_temp.agent_reviews where id=human.id and decision='ACCEPT') then raise exception 'Active human review failed';end if;
 human.id:=gen_random_uuid();human.finding_id:=original.id;caught:=false;
 begin insert into pg_temp.agent_reviews select human.*;exception when sqlstate '55000' then caught:=true;end;
 if not caught then raise exception 'Archived human decision persisted';end if;
 -- Open gap: genuinely different proposal plus documented completed reassessment.
 fresh.id:=gen_random_uuid();fresh.proposal:=fresh.proposal||'{"regressionOpenGap":"new diagnostic proposal"}'::jsonb;
 fresh.summary:='Documented reassessment: the real unresolved canonical gap still needs operator input.';
 insert into pg_temp.agent_findings select fresh.*;
 insert into pg_temp.agent_evidence select (jsonb_populate_record(null::pg_temp.agent_evidence,to_jsonb(e)||jsonb_build_object('id',gen_random_uuid(),'finding_id',fresh.id))).* from pg_temp.agent_evidence e where e.finding_id=original.id;
 select * into j from pg_temp.agent_jobs limit 1;
 j.id:=gen_random_uuid();j.run_id:=new_run;j.created_at:=clock_timestamp();j.status:='COMPLETED';
 insert into pg_temp.agent_jobs select j.*;
 verdict:=pg_temp.qa_review_state('FINDING',fresh.id);
 if verdict->>'reason'<>'DOCUMENTED_OPEN_GAP_REASSESSMENT' then raise exception 'Documented gap blocked: %',verdict;end if;
 -- A canonical change must be observed by a fresh evaluation. It cannot revive old evidence retroactively.
 update pg_temp.products set is_public=not coalesce(is_public,false) where id::text=coalesce(fresh.subject->>'productId',fresh.proposal->>'productId');
 fresh.id:=gen_random_uuid();fresh.proposal:=original.proposal;
 insert into pg_temp.agent_findings select fresh.*;
 insert into pg_temp.agent_evidence select (jsonb_populate_record(null::pg_temp.agent_evidence,to_jsonb(e)||jsonb_build_object('id',gen_random_uuid(),'finding_id',fresh.id))).* from pg_temp.agent_evidence e where e.finding_id=original.id;
 if pg_temp.qa_review_state('FINDING',fresh.id)->>'reason'<>'CANONICAL_CONTEXT_CHANGED' then raise exception 'New canonical context not recognized';end if;
 if pg_temp.qa_review_state('FINDING',original.id)->>'state'<>'ARCHIVED' then raise exception 'Old finding revived';end if;
 -- Applied obligations and forward-only conditions cannot reopen even on a new run.
 update pg_temp.qa_review_assessment_contexts set canonical_resolved=true where finding_id=fresh.id;
 if pg_temp.qa_review_state('FINDING',fresh.id)->>'state'<>'RESOLVED' then raise exception 'Applied obligation reopened';end if;
 update pg_temp.qa_review_assessment_contexts set canonical_resolved=false where finding_id=fresh.id;
 update pg_temp.agent_findings set payload=payload||'{"reasonCode":"RETROACTIVE_YEAR_BLOCKED"}' where id=fresh.id;
 if pg_temp.qa_review_state('FINDING',fresh.id)->>'state'<>'RESOLVED' then raise exception 'Retroactive MY reopened';end if;
 perform pg_temp.qa_reverse_review_archive((first_result->>'batchId')::uuid,'Regression metadata-only reversal');
 if not pg_temp.qa_review_active('FINDING',original.id) then raise exception 'Reversal did not restore old projection';end if;
 if (pg_temp.qa_reverse_review_archive((first_result->>'batchId')::uuid,'Regression repeated reversal')->>'idempotent')<>'true' then raise exception 'Reversal not idempotent';end if;
end $cases$;
select 'PASS: empty queue; immutable originals; idempotent archive/reversal; new evidence; unchanged suppression; documented open gap; applied and retroactive protection; no persisted jobs' as result;
rollback;
