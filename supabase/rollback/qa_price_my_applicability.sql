-- QA only. Redeploy prior Web/Worker and drain work first. Keep evidence and human decisions.
begin;
set local lock_timeout='3s';
do $restore$ declare item record;d text;begin
 for item in select * from (values ('s28_decide_price_finding','s28_decide_price_finding(uuid,text,uuid,text,date)','c1f0b4a8276025d4c5d37159c9d2a31e','4ccab2f93b29bbc2ee91137379fa488a','qa_price_my_previous_s28_decide_price_finding'),
('qa_commercial_stage_evidence','qa_commercial_stage_evidence(agent_jobs,uuid,uuid,text,jsonb,jsonb)','629f8a6028e297c546d0bb0cc04e1f21','4555841ae6ddeb4011b4dad78c3438bb','qa_price_my_previous_qa_commercial_stage_evidence'),
('qa_commercial_price_review_contract','qa_commercial_price_review_contract(uuid)','6f0613d6b2eeeb02e5466fd382ecc63a','8c1c763973108822bacb4318dbcd4456','qa_price_my_previous_qa_commercial_price_review_contract'),
('qa_price_chain_preflight','qa_price_chain_preflight(qa_execution_policy_revisions,text)','ee3dd2b0f1aed01a4367e34636b499af','42afa35c4296b715447030a9d571793d','qa_my_prev_price_preflight'),
('qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan','qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)','71301b57296912deb9b11b24cf1e792d','fb9910780b1b215ff3ecde2b0d7fe5a5','qa_my_prev_price_admission'),
('qa_runtime_normal_qa_price_prev_qa_s28_paid_plan','qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)','1799ff3a653d54e579e5d52c51e69644','edc4276aa83d667edfea94a1614d830b','qa_my_prev_other_admission'),
('qa_runtime_spec_preflight','qa_runtime_spec_preflight(qa_execution_policy_revisions,text)','9fb36086b08f58c4d757f7707650e8bb','06a197a09000e720755c3fe5c81e1a17','qa_my_prev_spec_preflight')) t(name,signature,previous_hash,applied_hash,backup) loop
  if md5(pg_get_functiondef(('public.'||item.signature)::regprocedure))<>item.applied_hash then raise exception 'PRICE_MY_ROLLBACK_PARALLEL_CHANGE:%',item.name;end if;
  select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname=item.backup;
  execute replace(d,'FUNCTION public.'||item.backup||'(','FUNCTION public.'||item.name||'(');
  if md5(pg_get_functiondef(('public.'||item.signature)::regprocedure))<>item.previous_hash then raise exception 'PRICE_MY_ROLLBACK_MISMATCH:%',item.name;end if;
 end loop;
end $restore$;
revoke execute on function public.qa_confirm_price_my(uuid,text,integer,text,bigint,text,text) from authenticated;
-- Private state/events and findings retained. No price, MY, policy or ledger rollback.
commit;
