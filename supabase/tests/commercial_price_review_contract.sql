-- QA real evidence regression. All adversarial changes are rolled back. No decisions.
begin;
set local statement_timeout='25s';
do $$
declare fid uuid:='86cf5d3e-1619-4ed2-8118-95e1b833133f';p jsonb;e public.qa_commercial_evidence;
 before_finding jsonb;before_prices bigint;before_reviews bigint;before_count bigint;
begin
 select to_jsonb(f) into strict before_finding from public.agent_findings f where id=fid;
 select count(*) into before_prices from public.product_public_prices;
 select count(*) into before_reviews from public.agent_reviews;
 select count(*) into before_count from public.agent_findings;
 p:=public.qa_price_review_contract(fid);
 assert p->>'verified'='true' and p->>'validNow'='true','REAL_ORA_ELIGIBLE';
 assert p->>'observedAmount'='169990.00' and p#>>'{period,startsOn}'='2026-12-01'
  and p#>>'{period,endsOn}'='2026-12-31','OWN_PRICE_AND_PERIOD';
 assert p#>>'{period,commercialTerms}' not like '%BEV45%'
  and p#>>'{period,commercialTerms}' like '%Pix%','SEGMENTED_TERMS';
 select * into strict e from public.qa_commercial_evidence where id=(p#>>'{period,commercialEvidenceId}')::uuid;

 update public.agent_source_snapshots set http_status=500 where id=e.snapshot_id;
 assert public.qa_price_review_contract(fid)->>'verified'='false','INVALID_SNAPSHOT';
 update public.agent_source_snapshots set http_status=200 where id=e.snapshot_id;
 update public.qa_commercial_artifacts set gzip_base64=encode(convert_to('tampered','UTF8'),'base64') where sha256=e.artifact_sha256;
 assert public.qa_price_review_contract(fid)->>'verified'='false','ALTERED_ARTIFACT';
 assert (select to_jsonb(f) from public.agent_findings f where id=fid)=before_finding,'FINDING_UNCHANGED';
 assert (select count(*) from public.agent_findings)=before_count,'NO_NEW_FINDING';
 assert (select count(*) from public.product_public_prices)=before_prices,'NO_PUBLICATION';
 assert (select count(*) from public.agent_reviews)=before_reviews,'NO_DECISION';
end $$;
rollback;

begin;
do $$ declare fid uuid:='86cf5d3e-1619-4ed2-8118-95e1b833133f';e public.qa_commercial_evidence;other_id uuid;
begin
 select * into strict e from public.qa_commercial_evidence
  where id=(public.qa_price_review_contract(fid)#>>'{period,commercialEvidenceId}')::uuid;
 insert into public.qa_commercial_evidence(brand,fingerprint,run_id,snapshot_id,artifact_sha256,evidence,reconciliation)
 values(e.brand,encode(sha256(convert_to('QA_CONTRADICTORY_PRICE_ONLY','UTF8')),'hex'),e.run_id,e.snapshot_id,e.artifact_sha256,
  jsonb_set(e.evidence,'{amount}',to_jsonb(((e.evidence->>'amount')::numeric+1)::text)),e.reconciliation) returning id into other_id;
 assert public.qa_price_review_contract(fid)->>'reason'='CONTRADICTORY_PRICES','CONFLICT_BLOCKED';
end $$;
rollback;

begin;
do $$ declare fid uuid:='86cf5d3e-1619-4ed2-8118-95e1b833133f';e public.qa_commercial_evidence;
 old_price public.product_public_prices;actor uuid;run_summary jsonb;original_proposal jsonb;
begin
 select * into strict e from public.qa_commercial_evidence
  where id=(public.qa_price_review_contract(fid)#>>'{period,commercialEvidenceId}')::uuid;
 update public.qa_commercial_evidence set evidence=jsonb_set(evidence,'{kind}','"FIPE"') where id=e.id;
 assert public.qa_price_review_contract(fid)->>'verified'='false','FIPE_NOT_MSRP';
 update public.qa_commercial_evidence set evidence=jsonb_set(e.evidence,'{modelYear}','null') where id=e.id;
 assert public.qa_price_review_contract(fid)->>'verified'='false','MY_NOT_BORROWED';
 update public.qa_commercial_evidence set evidence=e.evidence where id=e.id;
 assert public.qa_price_review_contract(fid)->>'verified'='true','ORIGINAL_PROOF_RESTORED';
 select summary into run_summary from public.agent_runs where id=e.run_id;
 update public.agent_runs set summary=jsonb_set(summary,'{receipts}','[]') where id=e.run_id;
 assert public.qa_price_review_contract(fid)->>'verified'='false','WORKER_RECEIPT_REQUIRED';
 update public.agent_runs set summary=run_summary where id=e.run_id;
 select proposal into original_proposal from public.agent_findings where id=fid;
 update public.agent_findings set proposal=jsonb_set(proposal,'{amount}','"149990.00"') where id=fid;
 assert public.qa_price_review_contract(fid)->>'verified'='false','PROPOSAL_AMOUNT_TAMPER';
 update public.agent_findings set proposal=original_proposal where id=fid;
 assert public.qa_s28k_msrp_status('2027-01-01','2026-12-01','2026-12-31',null)='LAST_KNOWN','EXPIRED_NOT_CURRENT';
 assert not exists(select from public.qa_s28h_price_review_evidence(array['0b69c40e-58dd-4a01-a0ac-d37c52fc999a',
  '63d73c81-03d8-423f-ac50-d3649c432df2','faac591b-bc55-4367-a435-fd5315cbe705']::uuid[]) where not verified),
  'BAIC_KIA_LEGACY_PANEL_PRESERVED';
 assert not exists(
  (select * from public.qa_price_previous_review_evidence(array['0b69c40e-58dd-4a01-a0ac-d37c52fc999a',
    '63d73c81-03d8-423f-ac50-d3649c432df2','faac591b-bc55-4367-a435-fd5315cbe705']::uuid[]))
  except
  (select * from public.qa_s28h_price_review_evidence(array['0b69c40e-58dd-4a01-a0ac-d37c52fc999a',
    '63d73c81-03d8-423f-ac50-d3649c432df2','faac591b-bc55-4367-a435-fd5315cbe705']::uuid[]))),
  'LEGACY_BATCH_EXACT_COMPATIBILITY';
 assert public.qa_price_review_contract(gen_random_uuid())->>'verified'='false','MISSING_EVIDENCE_BLOCKED';
 assert exists(select from public.agent_runs where id='ea6456e1-bf55-473f-bd9f-4ea5401ebd72'
  and summary->>'state'='BLOCKED_SOURCE' and summary->>'published'='false' and summary->>'findingCreated'='false'),
  'REAL_JEEP_INSUFFICIENT_EVIDENCE';
 select * into strict old_price from public.product_public_prices where status='published' order by id limit 1;
 select actor_id into actor from public.qa_execution_policy_revisions where version=696;
 begin
  perform public.publish_product_public_price(old_price.id,actor,old_price.lock_version,gen_random_uuid());
  raise exception 'DUPLICATE_PUBLICATION_WAS_ALLOWED';
 exception when sqlstate '55000' then null;end;
 assert (select max(version) from public.qa_execution_policy_revisions)=696,'FLIGHT_PRESERVED';
end $$;
select 'PASS real GWM segmented proof, BAIC/Kia legacy, artifact/snapshot tamper, FIPE, MY, conflict, expiry; no decisions' result;
rollback;
