-- QA ONLY. Synthetic identities are test fixtures, never observations or operational receipts.
-- Prepend the migration after BEGIN when testing before deployment. Everything ROLLBACK.
begin;
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $journey$
declare p public.qa_execution_policy_revisions; pid bigint; rid uuid:=gen_random_uuid(); fid uuid:=gen_random_uuid();
 a jsonb; receipt jsonb; decision jsonb; f public.agent_findings; mid uuid; key text; pr public.products;
 count_before integer; stale_rejected boolean:=false; started timestamptz:=clock_timestamp();
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 update public.qa_s28e_windows set scanned_at=now() where agent in('MMV_DISCOVERY','PRODUCT_YEAR');
 select count(*) into count_before from public.products;
 insert into public.products(brand,model,version,model_year,is_active,is_public)
 values('GWM','ZZZ ROLLBACK TEST MODEL','COMMERCIAL TEST TRIM',2027,true,false) returning id into pid;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,created_by,input,summary)
 values(rid,'MMV_DISCOVERY','COMPLETED','BR','GWM','regression-fixture','ROLLBACK_FIXTURE','TEST',started,clock_timestamp(),p.actor_id,
  '{"simulation":true}','{}');
 insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,summary,requires_review,subject,payload)
 values(fid,rid,'NEW_VERSION',md5(fid::text),'rollback-test-model','Synthetic test evidence','Not a real vehicle observation',false,
  jsonb_build_object('brand','GWM','model','ZZZ ROLLBACK TEST MODEL','officialVersionLabel','COMMERCIAL TEST TRIM'),
  jsonb_build_object('structuredCandidate',jsonb_build_object('brand','GWM','model','ZZZ ROLLBACK TEST MODEL',
   'officialVersionLabel','COMMERCIAL TEST TRIM','modelYear',2027,'extractionWarnings','[]'::jsonb)));
 insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,title,excerpt,evidence_fingerprint,captured_at)
 values(gen_random_uuid(),fid,'MODEL_PAGE','https://www.gwmmotors.com.br/qa-rollback-fixture','www.gwmmotors.com.br',
  'SYNTHETIC FIXTURE','Synthetic structured trim and explicit MY2027; not an observed manufacturer claim.',md5('fixture-evidence'),clock_timestamp());
 a:=public.qa_legacy_mmv_assess(pid);
 if a->>'state'<>'NEW_CANONICAL_MMV' then raise exception 'NEW_IDENTITY_NOT_REVIEWABLE %',a;end if;
 receipt:=public.qa_legacy_mmv_execute(p,pid,a);
 select * into f from public.agent_findings where id=(receipt->>'findingId')::uuid;
 key:=f.proposal#>>'{identities,0,identityKey}';
 if f.finding_type<>'NEW_VERSION' or key is null or not public.qa_review_active('FINDING',f.id)
 then raise exception 'MMV_REVIEW_NOT_ACTIONABLE';end if;
 update public.products set version='CHANGED AFTER REVIEW' where id=pid;
 begin
  perform public.s26_decide_mmv_identity(f.id,key,f.fingerprint,'REJECT',p.actor_id);
 exception when serialization_failure then stale_rejected:=true;end;
 if not stale_rejected then raise exception 'STALE_PRODUCT_REVIEW_ACCEPTED';end if;
 update public.products set version='COMMERCIAL TEST TRIM' where id=pid;
 decision:=public.s26_decide_mmv_identity(f.id,key,f.fingerprint,'ACCEPT',p.actor_id);
 mid:=(decision->>'mmvId')::uuid;
 if mid is null or (select count(*) from public.products)<>count_before+1
 then raise exception 'CANONICAL_APPROVAL_DUPLICATED_PRODUCT';end if;
 a:=public.qa_legacy_mmv_assess(pid);
 if a->>'reason'<>'CANONICAL_MY_REQUIRED' or a#>>'{candidate,modelYear}'<>'2027'
 then raise exception 'MY_PREREQUISITE_NOT_RECOVERED %',a;end if;
 receipt:=public.qa_legacy_mmv_execute(p,pid,a);
 select * into f from public.agent_findings where id=(receipt->>'findingId')::uuid;
 if f.finding_type<>'NEW_PRODUCT_YEAR' then raise exception 'MY_REVIEW_MISSING %',receipt;end if;
 decision:=public.s26_decide_model_year(f.id,f.fingerprint,'ACCEPT',p.actor_id);
 select * into pr from public.products where id=pid;
 if pr.mmv_id is distinct from mid or pr.model_year<>2027 or (select count(*) from public.products)<>count_before+1
 then raise exception 'MY_APPROVAL_DID_NOT_REUSE_PRODUCT';end if;
 -- Existing QA policy also accepts a reviewed official MY as enrichment proof.
 -- FIPE discovery remains an independent missing dependency; do not tighten policy here.
 if public.qa_s28h_gap(p,pr,'PRICE_INTELLIGENCE',null,null)->>'state'<>'PRICE_COMPACT_PERMIT_REQUIRED'
  or public.qa_s28h_gap(p,pr,'SPEC_INTELLIGENCE',null,null)->>'state'<>'AWAITING_SOURCE'
  or public.qa_s28b_fipe_proposal(mid)->>'eligibility'<>'ELIGIBLE'
 then raise exception 'DEPENDENCY_ELIGIBILITY_NOT_RECOVERED';end if;
 if not exists(select from public.qa_legacy_mmv_dirty_brands where brand='GWM')
  or exists(select from public.qa_s28e_windows where brand='GWM' and planner_checkpoint is not null)
 then raise exception 'APPROVAL_DID_NOT_WAKE_PLANNER';end if;
 -- New official evidence must wake AWAITING_SOURCE without a Watcher change.
 if not exists(select from public.agent_jobs where id=(receipt->>'jobId')::uuid and status='COMPLETED')
 then raise exception 'EXECUTION_NOT_COMPLETED';end if;
 -- MY cannot be silently copied from another year.
 update public.products set mmv_id=null,model_year=2026 where id=pid;
 a:=public.qa_legacy_mmv_assess(pid);
 if a->>'state'='EXACT_MATCH' then raise exception 'CROSS_MY_LINK_ALLOWED';end if;
end $journey$;
-- Actual confirmed Kia prerequisites + a TEMP empty price view simulate a missing MSRP.
-- No canonical price is removed, inferred or published.
create temp view legacy_no_prices as select * from public.vw_current_product_public_prices where false;
do $copy$
declare src text;
begin
 src:=pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure);
 src:=replace(src,'FUNCTION public.qa_s28h_gap','FUNCTION pg_temp.legacy_gap');
 src:=replace(src,'public.vw_current_product_public_prices','pg_temp.legacy_no_prices');
 execute src;
end $copy$;
do $eligibility$
declare p public.qa_execution_policy_revisions; pr public.products; stage text; state text;
begin
 select * into p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into pr from public.products where id=1233;
 foreach stage in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  state:=pg_temp.legacy_gap(p,pr,stage,null,null)->>'state';
  if state not in('AWAITING_SOURCE','RESOLVED','PRICE_COMPACT_PERMIT_REQUIRED') then raise exception 'CONFIRMED_PREREQUISITES_NOT_ELIGIBLE % %',stage,state;end if;
 end loop;
end $eligibility$;
select 'PASS: SYNTHETIC missing MMV -> review -> canonical approval -> MY review -> same product linked -> FIPE discovery eligible + independent Spec/Price prerequisites satisfied; real Kia prerequisites + simulated missing MSRP; all ROLLBACK' regression;
rollback;
