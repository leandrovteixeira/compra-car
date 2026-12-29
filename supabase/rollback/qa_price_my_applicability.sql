-- QA only. Redeploy prior Web/Worker and drain work first. Keep all evidence and human decisions.
begin;
set local lock_timeout='3s';
do $restore$ declare item record;d text;begin
 for item in select * from (values ('s28_decide_price_finding','s28_decide_price_finding(uuid,text,uuid,text,date)','c1f0b4a8276025d4c5d37159c9d2a31e','4ccab2f93b29bbc2ee91137379fa488a'),
('qa_commercial_stage_evidence','qa_commercial_stage_evidence(agent_jobs,uuid,uuid,text,jsonb,jsonb)','629f8a6028e297c546d0bb0cc04e1f21','4555841ae6ddeb4011b4dad78c3438bb'),
('qa_commercial_price_review_contract','qa_commercial_price_review_contract(uuid)','6f0613d6b2eeeb02e5466fd382ecc63a','8c1c763973108822bacb4318dbcd4456')) t(name,signature,previous_hash,applied_hash) loop
  if md5(pg_get_functiondef(('public.'||item.signature)::regprocedure))<>item.applied_hash then raise exception 'PRICE_MY_ROLLBACK_PARALLEL_CHANGE:%',item.name;end if;
  select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname='qa_price_my_previous_'||item.name;
  execute replace(d,'FUNCTION public.qa_price_my_previous_'||item.name||'(','FUNCTION public.'||item.name||'(');
  if md5(pg_get_functiondef(('public.'||item.signature)::regprocedure))<>item.previous_hash then raise exception 'PRICE_MY_ROLLBACK_MISMATCH:%',item.name;end if;
 end loop;
end $restore$;
revoke execute on function public.qa_confirm_price_my(uuid,text,integer,text,bigint,text,text) from authenticated;
-- Private state/events and findings are retained. No price, MY, policy or ledger rollback.
commit;
