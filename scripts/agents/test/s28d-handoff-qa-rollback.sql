-- QA service-role proof, synthetic rows in a single rolled-back transaction.
begin;
set local role service_role;
do $$ declare p public.qa_execution_policy_revisions;v bigint;begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.mode<>'DISABLED' or not p.paused or exists(select from public.qa_budget_policy where enabled)
  or exists(select from public.agent_jobs where status in ('QUEUED','RUNNING'))
  or exists(select from public.agent_runs where id='20000000-0000-4000-8000-000000000002')
 then raise exception 'QA_ROLLBACK_PROOF_NOT_IDLE';end if;
 perform set_config('bootsy.test_actor',p.actor_id::text,true);
 v:=public.qa_s28_toggle_flight_control(p.version,p.actor_id,'brand','Ford',true);
 v:=public.qa_s28_edit_flight_policy(v,p.actor_id,'S28D QA role proof; synthetic rollback only','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
end $$;
insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,started_at,completed_at)
values('20000000-0000-4000-8000-000000000002','BRAND_CONNECTOR','COMPLETED','BR','Ford','deterministic-expansion','{"syntheticFixture":true}','{"productPagesVerified":13}',now(),now());
insert into public.agent_findings(id,run_id,finding_type,proposal,payload,subject,fingerprint,title)
values('30000000-0000-4000-8000-000000000003','20000000-0000-4000-8000-000000000002','CONNECTOR_DRIFT','{}','{}','{}','brand-finding','QA synthetic rollback fixture');
insert into public.agent_source_snapshots(id,market,brand,source_url,source_type,http_status,content_sha256)
values('40000000-0000-4000-8000-000000000004','BR','Ford','https://www.ford.com.br/ford-pro/transit-chassi/','MODEL_PAGE',200,repeat('a',64));
insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,started_at,completed_at)
values('50000000-0000-4000-8000-000000000005','BRAND_CONNECTOR','COMPLETED','BR','Ford','classified-sources',
 jsonb_build_object('classificationRevision','FORD_LITERAL_IDENTITY_V1','classificationFingerprint',repeat('b',64),
 'sourceFindingId','30000000-0000-4000-8000-000000000003','classifiedSources',jsonb_build_array(jsonb_build_object(
 'brand','Ford','url','https://www.ford.com.br/ford-pro/transit-chassi/','status','VERIFIED','sourceType','MODEL_PAGE',
 'sha256',repeat('a',64),'snapshotId','40000000-0000-4000-8000-000000000004',
 'variants',jsonb_build_array(jsonb_build_object('model','Transit Chassi','version','350E MT','modelYear',2026,'evidence','Transit Chassi 350E MT; modelYear=2026'))))), '{}',now(),now());
insert into public.agent_runs(id,agent_type,status,market,brand,provider,input,summary,started_at,completed_at)
values('60000000-0000-4000-8000-000000000006','MMV_DISCOVERY','COMPLETED','BR','Ford','classified-sources',
 '{"sourceBrandRunId":"50000000-0000-4000-8000-000000000005","syntheticFixture":true}','{}',now(),now());
insert into public.agent_jobs(id,job_type,status,market,brand,created_by,input)
values('70000000-0000-4000-8000-000000000007','MMV_DISCOVERY','RUNNING','BR','Ford',current_setting('bootsy.test_actor')::uuid,
 jsonb_build_object('provider','classified-sources','classifiedBrandRunId','50000000-0000-4000-8000-000000000005',
 'mmvHandoffRunId','60000000-0000-4000-8000-000000000006','s28Planner',jsonb_build_object('evidenceVersion',repeat('b',64)),
 'canonicalProposal',jsonb_build_object('action','STAGE_MMV_IDENTITIES','market','BR','sourceJobId','70000000-0000-4000-8000-000000000007',
 'identities',jsonb_build_array(jsonb_build_object('identityKey','["mmv-current:v2","ford","transit chassi","350e mt",null]',
 'brand','Ford','model','Transit Chassi','officialVersionLabel','350E MT','bodyStyle',null,'powertrainLabel',null,
 'propulsion',null,'engineDisplacement',null,'resolvedMmvId',null,'sourceUrl','https://www.ford.com.br/ford-pro/transit-chassi/',
 'sourceSha256',repeat('a',64),'sourceSnapshotId','40000000-0000-4000-8000-000000000004','modelYear',2026,
 'evidence','Transit Chassi 350E MT; modelYear=2026')))));
set local role service_role;
do $$
declare p jsonb; bad jsonb; old_time timestamptz;
begin
 select input->'canonicalProposal' into p from public.agent_jobs where id='70000000-0000-4000-8000-000000000007';
 bad:=jsonb_set(p,'{identities}',(p->'identities')||jsonb_build_array(
   jsonb_set(jsonb_set(p#>'{identities,0}','{officialVersionLabel}','"UNPROVEN"'),
     '{identityKey}','"[\"mmv-current:v2\",\"ford\",\"transit chassi\",\"unproven\",null]"')));
 update public.agent_jobs set input=jsonb_set(input,'{canonicalProposal}',bad) where id='70000000-0000-4000-8000-000000000007';
 begin
  perform public.apply_catalog_mmvs(null,current_setting('bootsy.test_actor')::uuid,bad,repeat('b',64));
  raise exception 'UNPROVEN_SECOND_IDENTITY_ACCEPTED';
 exception when others then if SQLERRM<>'MMV_AUTOMATIC_LITERAL_PROOF_REQUIRED' then raise;end if;end;
 if exists(select from public.catalog_mmvs where source_finding_id='30000000-0000-4000-8000-000000000003') then raise exception 'PARTIAL_CANONICAL_WRITE';end if;
 update public.agent_jobs set input=jsonb_set(input,'{canonicalProposal}',p) where id='70000000-0000-4000-8000-000000000007';
 perform public.apply_catalog_mmvs(null,current_setting('bootsy.test_actor')::uuid,p,repeat('b',64));
 if (select count(*) from public.catalog_mmvs where source_finding_id='30000000-0000-4000-8000-000000000003')<>1 or (select count(*) from public.agent_reviews where finding_id='30000000-0000-4000-8000-000000000003')<>0
   then raise exception 'CANONICAL_OR_SYNTHETIC_REVIEW_FAILURE'; end if;
 select updated_at into old_time from public.catalog_mmvs where source_finding_id='30000000-0000-4000-8000-000000000003' limit 1;
 perform public.apply_catalog_mmvs(null,current_setting('bootsy.test_actor')::uuid,p,repeat('b',64));
 if (select count(*) from public.catalog_mmvs where source_finding_id='30000000-0000-4000-8000-000000000003')<>1 or (select updated_at from public.catalog_mmvs where source_finding_id='30000000-0000-4000-8000-000000000003' limit 1) is distinct from old_time
   then raise exception 'DUPLICATE_OR_TIMESTAMP_CHURN'; end if;
 if not exists(select from public.agent_jobs where input#>>'{mmvCanonicalReceipt,created}'='1')
   or not exists(select from public.agent_runs where id='60000000-0000-4000-8000-000000000006' and jsonb_array_length(input->'classifiedCandidates')=1)
   then raise exception 'ATOMIC_RECEIPT_OR_MY_HANDOFF_MISSING'; end if;
 begin
  perform public.apply_catalog_mmvs(null,current_setting('bootsy.test_actor')::uuid,p,'stale');
  raise exception 'STALE_ACCEPTED';
 exception when others then if SQLERRM<>'MMV_AUTOMATIC_JOB_NOT_ALLOWED' then raise;end if;end;
 begin
  perform public.apply_catalog_mmvs(null,'10000000-0000-4000-8000-000000000009',p,repeat('b',64));
  raise exception 'WRONG_ACTOR_ACCEPTED';
 exception when others then if SQLERRM<>'MMV_AUTOMATIC_JOB_NOT_ALLOWED' then raise;end if;end;
 perform public.qa_s28_edit_flight_policy((select max(version) from public.qa_execution_policy_revisions),current_setting('bootsy.test_actor')::uuid,'S28D rollback proof: pause','{"mode":"DISABLED","paused":true,"aiGate":false}');
 begin
  perform public.apply_catalog_mmvs(null,current_setting('bootsy.test_actor')::uuid,p,repeat('b',64));
  raise exception 'PAUSED_ACCEPTED';
 exception when others then if SQLERRM<>'MMV_AUTOMATIC_JOB_NOT_ALLOWED' then raise;end if;end;
 perform public.qa_s28_edit_flight_policy((select max(version) from public.qa_execution_policy_revisions),current_setting('bootsy.test_actor')::uuid,'S28D rollback proof: unpause before rollback','{"mode":"SUPERVISED","paused":false,"aiGate":false}');
 if exists(select from public.agent_spend_reservations where job_id='70000000-0000-4000-8000-000000000007') or exists(select from public.qa_budget_policy where enabled)
   then raise exception 'FINANCIAL_STATE_CHANGED'; end if;
end $$;
reset role;
rollback;

select 'QA_SERVICE_ROLE_CANONICAL_ROLLBACK_PASS' as result;
