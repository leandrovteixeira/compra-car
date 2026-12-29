-- QA runtime rollback. Retains receipts, reviews, history, tables and compatibility definitions.
-- Check no runtime-source execution is RUNNING; then restore this transaction and redeploy a440de4 with its original build command.
begin;
set local lock_timeout='3s';
select pg_advisory_xact_lock(hashtextextended('qa_s28e_claim',0));
do $safe$ begin
 if exists(select from public.agent_jobs where status='RUNNING') then raise exception 'WAIT_FOR_IN_FLIGHT_JOBS_BEFORE_ROLLBACK';end if;
end $safe$;
update public.qa_runtime_worker_capabilities set disabled_at=coalesce(disabled_at,now());
update public.agent_jobs set status='CANCELLED',completed_at=now(),error='{"code":"RUNTIME_ROLLBACK_QUEUED_ONLY"}'
 where status='QUEUED' and input->>'provider'='runtime-spec-source';
drop trigger if exists qa_runtime_guard_job_scope on public.agent_jobs;
do $restore$ declare item record;d text;begin
 for item in select * from (values
('qa_runtime_prev_job_start_allowed','qa_s28_job_start_allowed','qa_s28_job_start_allowed(qa_execution_policy_revisions,agent_jobs)','10d554d5d8ebf9f762330ebab1d2f701','4c5c9d6a03ae8b4918b6f71dd6d0fab2'),
('qa_runtime_prev_job_blocks','qa_s28_flight_job_blocks','qa_s28_flight_job_blocks(uuid[])','183588908ba4ff174e26559cb14240a5','8322cbf42c5c1f24fa847c28d17d523c'),
('qa_runtime_prev_guard_agent_job','qa_s28_guard_agent_job','qa_s28_guard_agent_job()','dbc81d9c706612e62cb53d3c4d62c572','814bd1cdd90f6007078f3dea50a31d34'),
('qa_runtime_prev_qa_operator_fipe_allowed','qa_operator_fipe_allowed','qa_operator_fipe_allowed(qa_execution_policy_revisions,agent_jobs)','610f4f419717bdcd38b63100939c5796','956c30a1b322acd35d60e36538ec70ac'),
('qa_runtime_prev_qa_s28g_job_allowed','qa_s28g_job_allowed','qa_s28g_job_allowed(qa_execution_policy_revisions,agent_jobs)','3fcb9b943506b03a93e3b5395804e3b5','99d5e6e31945d192c845771e24ddd3d6'),
('qa_runtime_prev_qa_s28_read_agent_control','qa_s28_read_agent_control','qa_s28_read_agent_control(text)','250f62cf549947dc175300eba05d9131','33151c185c3560014d1e73e1e6cbde1e'),
('qa_runtime_prev_claim_next_agent_job','claim_next_agent_job','claim_next_agent_job()','ed7ee2d3a0d5f907a049f2814199159c','d8433699dfcf8072467e1fbbf5709536'),
('qa_runtime_prev_qa_s28_flight_poll','qa_s28_flight_poll','qa_s28_flight_poll()','aeeb91d828827d3f326fd05215dbef6b','668a236eae21ab6be4d473f3232271fc'),
('qa_runtime_prev_qa_stage_fipe_review_findings','qa_stage_fipe_review_findings','qa_stage_fipe_review_findings(text)','743860d204a8e806b54ce0a153b31599','1472512e61c90ee4912d23676c647ee6'),
('qa_runtime_prev_qa_commercial_source_allowed','qa_commercial_source_allowed','qa_commercial_source_allowed(qa_execution_policy_revisions,agent_jobs)','174062e894f6403c003fdf7b7a83f47d','daa8ab2c233fdb21344d11694834a16e'),
('qa_runtime_prev_qa_s28g_reconcile','qa_s28g_reconcile','qa_s28g_reconcile(qa_execution_policy_revisions)','b67565d1910e0c3aa7b59a475b311e4c','a96b762d3dbe23a519c6c55ca7247263'),
('qa_runtime_prev_qa_legacy_mmv_tick','qa_legacy_mmv_tick','qa_legacy_mmv_tick(qa_execution_policy_revisions)','e79c47b3d496fd4e61830159f433b315','2bffeba9c9b8ac98322a48e4f4d7cb25'),
('qa_runtime_prev_qa_s28k_dependencies','qa_s28k_dependencies','qa_s28k_dependencies(qa_execution_policy_revisions)','b46ff1b9a8e267c63a919efba39fe2eb','01c803b59fe923f4c062d006bb426d45'),
('qa_runtime_prev_qa_s28h_hour','qa_s28h_hour','qa_s28h_hour(qa_execution_policy_revisions)','d1327db988af91503ee62e390c441b7e','9e7874bd75aa0bfc39e3573fbeecf785'),
('qa_runtime_prev_qa_s28j_expand','qa_s28j_expand','qa_s28j_expand(qa_execution_policy_revisions)','7419f8befc4adcc6e8578aeb49b3dae8','47e4627c56c12f88526c921002e26af6'),
('qa_runtime_prev_qa_s28_paid_plan','qa_s28_paid_plan','qa_s28_paid_plan(qa_execution_policy_revisions)','8e2033312abacfce160cd7fbf3eee62a','311f661df66e399e6c3a50e00b7997a0'),
('qa_runtime_prev_qa_commercial_previous_qa_s28_paid_plan','qa_commercial_previous_qa_s28_paid_plan','qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)','79b073f7651aced6401a538bd63b0b3d','b15bf6aa89dc61186913773d254f311e'),
('qa_runtime_prev_qa_price_prev_qa_s28_paid_plan','qa_price_prev_qa_s28_paid_plan','qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)','5b702877c4b4e08826f16b95db994c3e','04df379345d819e0e53bc6faec507a82'),
('qa_runtime_prev_qa_s28h_gap','qa_s28h_gap','qa_s28h_gap(qa_execution_policy_revisions,products,text,jsonb,jsonb)','08fd5cb582290a284dc971b83af07cb5','5b4639798b4bf7cdb89785e7b85e5b8e'),
('qa_runtime_prev_qa_s28_save_finance_policy','qa_s28_save_finance_policy','qa_s28_save_finance_policy(bigint,uuid,text,jsonb)','d5b715281cd27b6d74c77c76fa75feef','2446b8e4ecbd36c699b12b23525da6d7'),
('qa_runtime_prev_qa_s28b_materialize_work','qa_s28b_materialize_work','qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)','ae4761bb96f6a0cb2dcf64c879bc18ae','15d750aa535275a36060a9e9ccaa7334'),
('qa_runtime_prev_qa_s28_advance_fipe_batch','qa_s28_advance_fipe_batch','qa_s28_advance_fipe_batch(qa_execution_policy_revisions)','849cbb7d9e4aa4399a631b56b628974f','232999b2bb2b897ffe9ae05f2a77d4f9'),
('qa_runtime_prev_qa_s28b_fipe_proposal','qa_s28b_fipe_proposal','qa_s28b_fipe_proposal(uuid)','b871377e1787d29b92aecb726b1da788','6ac9c7910f70d6dc4a0c239d2f35af9a'),
('qa_runtime_prev_qa_price_prev_qa_s28b_stage_proposal','qa_price_prev_qa_s28b_stage_proposal','qa_price_prev_qa_s28b_stage_proposal(text,text,jsonb,uuid)','324d90510608175ccc1e3d9869e5d8e0','10b75861a0e1c85a33c3a5f7564ee951'),
('qa_runtime_prev_qa_s28g_niro_variant_conflict','qa_s28g_niro_variant_conflict','qa_s28g_niro_variant_conflict(uuid,text)','4298863adf5d8705f5e11be8344a622e','214823eb05e5bbb72ec97f7d2be9a289'),
('qa_runtime_prev_qa_s28i_candidate','qa_s28i_candidate','qa_s28i_candidate(text,text,text,uuid)','705cd01c0ae14a7e866441325369e8f2','327ca7e36a3b27a84e25ad4b52d45418'),
('qa_runtime_prev_qa_s28i_preflight','qa_s28i_preflight','qa_s28i_preflight(qa_execution_policy_revisions,text,text)','64cba617816b79ae38c1d88e2da9c301','30cb31da677e7dbdbbc709e058d5e662'),
('qa_runtime_prev_qa_price_prev_qa_s28i_proposal','qa_price_prev_qa_s28i_proposal','qa_price_prev_qa_s28i_proposal(agent_jobs,uuid,text)','2f57078bb0bb8cb69632afbe5bc272d1','ae44b81a7a166b96b78f8bcda274cffb')
 ) t(backup,name,signature,expected_hash,applied_hash) loop
  if md5(pg_get_functiondef(('public.'||item.signature)::regprocedure))<>item.applied_hash then
   raise exception 'ROLLBACK_PARALLEL_CHANGE:%',item.name;end if;
  select pg_get_functiondef(oid) into strict d from pg_proc where pronamespace='public'::regnamespace and proname=item.backup;
  execute replace(d,'FUNCTION public.'||item.backup||'(','FUNCTION public.'||item.name||'(');
  if md5(pg_get_functiondef(('public.'||item.signature)::regprocedure))<>item.expected_hash then
   raise exception 'ROLLBACK_DEFINITION_MISMATCH:%',item.name;
  end if;
 end loop;
end $restore$;
-- Financial history, UNKNOWN and policy696 are never reset.
commit;
