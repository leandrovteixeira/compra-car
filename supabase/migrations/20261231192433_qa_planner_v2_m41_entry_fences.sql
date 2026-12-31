-- QA M4.1: guard outside legacy exception handlers and declaration initializers.
-- Preserve domain predicates, permits, ACLs and settlement; reject concurrent drift.
create table bootsy_authority.root_fences(
 signature text primary key,previous_hash text not null,current_hash text not null,
 original_definition text not null,original_acl text,installed_at timestamptz not null default clock_timestamp()
);
alter table bootsy_authority.root_fences enable row level security;
revoke all on bootsy_authority.root_fences from public,anon,authenticated,service_role;
do $patch$
declare r record; d text;s text;patched text;a text;
begin
 for r in select * from (values
('agent_spend_reserve(text,text,numeric)','ea7efdb02b2709c40560bc605360905b'),
('agent_spend_reserve_remaining(text,text,numeric)','f2e1e23d44180c230e02705028a47f72'),
('apply_catalog_mmv_model_year(uuid,uuid,jsonb,text)','5bc8073b704ff2c393496d6962872c65'),
('apply_catalog_mmvs(uuid,uuid,jsonb,text)','70b222793b595bf29c601766b39115f6'),
('claim_next_agent_job()','d8433699dfcf8072467e1fbbf5709536'),
('enqueue_brand_connector_job(text,text,uuid)','8db02446a110cba8a8d0bc578e1d55cb'),
('enqueue_mmv_discovery_job(text,boolean,text,uuid)','19fc44e7cf1b04178afb50b897ccb43a'),
('enqueue_price_agent_ai_job(text,uuid)','400257ba9f71de24ae9bf3110c1eecd3'),
('enqueue_price_agent_job(text,uuid,text)','d23e0614c18fd65d8d101da8d59b1671'),
('enqueue_price_intelligence_job(text,uuid)','0f4f558faa6e5fe4cff9a8baac2eea71'),
('enqueue_source_monitor_job(text,uuid)','d25bc783a4f384f8d9dc326941f32b2b'),
('qa_actionable_prev_reconcile(qa_execution_policy_revisions)','2003e383a95c4c195db93f3157b36618'),
('qa_actionable_prev_source_context(uuid,timestamp with time zone)','2489b10bd903e4392987be69463af3c7'),
('qa_actionable_prev_source_plan(qa_execution_policy_revisions)','3820228a29b187b2172fe2fd0adb098e'),
('qa_agent_spend_admit_job(uuid,text,text,numeric)','f353e9105512a29fdaa704eb7a93a436'),
('qa_canonical_cached_gaps(qa_execution_policy_revisions)','917615fd34b612674ce29133f2659c44'),
('qa_canonical_identity_tick(qa_execution_policy_revisions)','e15fad7e693ec6f7d7a64715690e9b16'),
('qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)','b15bf6aa89dc61186913773d254f311e'),
('qa_dispatch_fipe_my(text,uuid,boolean)','5353165b06768008e9322945b7cc8d40'),
('qa_enqueue_due_mmv_launch_checks(integer)','9ec644f2c9156670d6a4ac84cfdf918b'),
('qa_legacy_mmv_dependencies(qa_execution_policy_revisions)','ab24b0baa09363b5f86c5b72a231481a'),
('qa_legacy_mmv_execute(qa_execution_policy_revisions,bigint,jsonb)','89de91d1b7037b4ad36c57df5d10d5b0'),
('qa_legacy_mmv_tick(qa_execution_policy_revisions)','2bffeba9c9b8ac98322a48e4f4d7cb25'),
('qa_my_prev_other_admission(qa_execution_policy_revisions)','4d1ea9f16745db943b9752767803752c'),
('qa_my_prev_price_admission(qa_execution_policy_revisions)','646eed0bf5b4a4cb429aa280dbe71f28'),
('qa_my_prev_price_preflight(qa_execution_policy_revisions,text)','6f7c28a7eb2d5ba44cbeae3ddb9aa426'),
('qa_my_prev_spec_preflight(qa_execution_policy_revisions,text)','de0577f4ac748a5582082fe8fcf8893b'),
('qa_price_chain_preflight(qa_execution_policy_revisions,text)','61c25e59874f8e33bdecf8a7b793912b'),
('qa_price_my_next_admission(qa_execution_policy_revisions,text)','a825c19a7e6581b24a2ef053c386a04b'),
('qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)','04df379345d819e0e53bc6faec507a82'),
('qa_request_fipe_investigation(bigint,text,uuid)','3a2a7b1f2a2b0ba83ccd30637953ae50'),
('qa_request_fipe_with_reference(bigint,text,uuid,text)','d5eec4d055162c6b59ea7fabce865b33'),
('qa_request_watcher_version_sources(uuid,jsonb,uuid)','5b8fccf25543dd710d57d1fc36e595a8'),
('qa_review_readiness_tick(qa_execution_policy_revisions)','1d9fdf8985db890ed285d9927ae43824'),
('qa_runtime_claim_ready(qa_execution_policy_revisions)','c401b82a03dc5892716d233bec4b4382'),
('qa_runtime_normal_qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)','fb9910780b1b215ff3ecde2b0d7fe5a5'),
('qa_runtime_normal_qa_legacy_mmv_tick(qa_execution_policy_revisions)','d90a348cb22326cfadd70b448f64dccb'),
('qa_runtime_normal_qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)','edc4276aa83d667edfea94a1614d830b'),
('qa_runtime_normal_qa_s28_paid_plan(qa_execution_policy_revisions)','ab710e2f329c2003b379bcc974833917'),
('qa_runtime_normal_qa_s28g_reconcile(qa_execution_policy_revisions)','2af2ec5dd55f31434b42b3681d460e07'),
('qa_runtime_normal_qa_s28h_hour(qa_execution_policy_revisions)','0d87a364abc77d3d870400de0b1a7506'),
('qa_runtime_normal_qa_s28j_expand(qa_execution_policy_revisions)','ab049917635f6699e00854947198aa41'),
('qa_runtime_normal_qa_s28k_dependencies(qa_execution_policy_revisions)','fccb9d98b94d4fc00a84e95f1be957b4'),
('qa_runtime_prev_claim_next_agent_job()','62327f30b419023f4def2606685b070c'),
('qa_runtime_prev_qa_commercial_previous_qa_s28_paid_plan(qa_execution_policy_revisions)','7a84aaeceae41d44ce26edf44b93e5df'),
('qa_runtime_prev_qa_legacy_mmv_tick(qa_execution_policy_revisions)','439d579a8de4a210413913be86837ff2'),
('qa_runtime_prev_qa_price_prev_qa_s28_paid_plan(qa_execution_policy_revisions)','87a5b40270f82bc29f14dd6129d67717'),
('qa_runtime_prev_qa_s28_advance_fipe_batch(qa_execution_policy_revisions)','14c42923fbb64e59aba3641b319c849f'),
('qa_runtime_prev_qa_s28_paid_plan(qa_execution_policy_revisions)','3c9e4232599491efbbc569a9b0168565'),
('qa_runtime_prev_qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)','90baff97451200f1dde4c7684ec520ef'),
('qa_runtime_prev_qa_s28g_reconcile(qa_execution_policy_revisions)','6ba6769f660da8ffc0611a645f7b8bb2'),
('qa_runtime_prev_qa_s28h_gap(qa_execution_policy_revisions,products,text,jsonb,jsonb)','2de918987a798722f666ff3d15c0f967'),
('qa_runtime_prev_qa_s28h_hour(qa_execution_policy_revisions)','683b001902ca3da3df151fd5b584dde0'),
('qa_runtime_prev_qa_s28i_preflight(qa_execution_policy_revisions,text,text)','da292d12aea34891c77b10b304188abc'),
('qa_runtime_prev_qa_s28j_expand(qa_execution_policy_revisions)','14993ff087e1093e6b4dc4428fdf7b21'),
('qa_runtime_prev_qa_s28k_dependencies(qa_execution_policy_revisions)','839ac1f03f74decd92b8acd462bcc67f'),
('qa_runtime_recover_stale()','56a4e29fc91b7ec50c5f92c248fd907d'),
('qa_runtime_spec_context(uuid,timestamp with time zone)','e5a5572b03c3a369b7ba2876e4a1781a'),
('qa_runtime_spec_plan(qa_execution_policy_revisions)','f568bfaa090330a90011606e3a739706'),
('qa_runtime_spec_preflight(qa_execution_policy_revisions,text)','06a197a09000e720755c3fe5c81e1a17'),
('qa_s28_advance_fipe_batch(qa_execution_policy_revisions)','232999b2bb2b897ffe9ae05f2a77d4f9'),
('qa_s28_advance_price_batch(qa_execution_policy_revisions)','82dd973e8ccba6f2141eb9ddd281a63a'),
('qa_s28_authorize_request(uuid,bigint,text,numeric)','991620732bdf383de5246e774e12e6ba'),
('qa_s28_flight_checkpoint(uuid,timestamp with time zone,jsonb)','5ffe60a192d1b71ce866b00dc3bd25a3'),
('qa_s28_flight_poll()','c3b8fce416ed991ec3a18d22912982b5'),
('qa_s28_gate_openai_send(text,uuid,text,text,boolean)','8080e5ca5b18aeb5233f1439c648cf33'),
('qa_s28_paid_plan(qa_execution_policy_revisions)','f48defeb3cb349ff1eee0d9741678de9'),
('qa_s28_permit_price(uuid,bigint,uuid,text)','be0197783104c650653a9090cb4551ce'),
('qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)','15d750aa535275a36060a9e9ccaa7334'),
('qa_s28b_reassess_completed_job(uuid)','5626de4fb61aa42fe37c21bff029485e'),
('qa_s28e_ford_price(qa_execution_policy_revisions)','093443a0bfc9df0549fac399cf5f903f'),
('qa_s28e_recover_brand(timestamp with time zone)','702ac32244137b3b5209a4ef30c57bf6'),
('qa_s28e_tick(qa_execution_policy_revisions)','81ea02edba6e5be625381c344345e241'),
('qa_s28e_verified_specs(qa_execution_policy_revisions)','7764c4222d21748fe52d48d408cc1208'),
('qa_s28f_plan(qa_execution_policy_revisions)','bac84a18bd1e6b581dbe7547bef4bea6'),
('qa_s28g_reconcile(qa_execution_policy_revisions)','a05992137b0b117c356fc6f38c2a08f9'),
('qa_s28h_apply(qa_execution_policy_revisions,products,text,jsonb,text,jsonb)','661c0d67f983f29feec720a16f336ec0'),
('qa_s28h_fallback(qa_execution_policy_revisions,products,text)','306332458c4b0e22fef82d0cfd5ee706'),
('qa_s28h_gap(qa_execution_policy_revisions,products,text,jsonb,jsonb)','5b4639798b4bf7cdb89785e7b85e5b8e'),
('qa_s28h_hour(qa_execution_policy_revisions)','9e7874bd75aa0bfc39e3573fbeecf785'),
('qa_s28i_preflight(qa_execution_policy_revisions,text,text)','30cb31da677e7dbdbbc709e058d5e662'),
('qa_s28j_expand(qa_execution_policy_revisions)','47e4627c56c12f88526c921002e26af6'),
('qa_s28k_dependencies(qa_execution_policy_revisions)','01c803b59fe923f4c062d006bb426d45'),
('qa_watcher_flight_plan(qa_execution_policy_revisions)','267106b224302ad33950e0c07d1fe0d1'),
('qa_watcher_schedule_tick()','cc82012cf5d236efb0a02bf19d40fc83'),
('qa_watcher_version_handoff(qa_execution_policy_revisions)','dafa6633f008e37c068a48008d5cf450'),
('s26_complete_matching_mmv_handoffs()','fdb8efea02a5b48d84bbffa7b7ee3e86'),
('s26_enqueue_model_year_handoffs()','2648a0318992dc3c76d5b622af5d61cf'),
('s27e_enqueue_approved_alias_finding()','9986d92df87b420815c4d5717f2f7643'),
('s27f_enqueue_source_validity_approved()','3e9ca0a8cdf8c08da51ab91dec01e93f'),
('watcher_claim_schedule_job()','3972ed496077ee15627625c9904fa959'),
('watcher_claim_source(text,text,integer)','fb7f87011ac06e87c9cf1d60bb978360'),
('watcher_enqueue_schedule_job(text,timestamp with time zone)','3853d074998ce35ccbec8d863bf37aeb'),
('qa_s28_flight_reserve(uuid,timestamp with time zone)','c7678665b56f9b376a77a29a97695110')
 ) roots(signature,expected_hash) loop
  select pg_get_functiondef(r.signature::regprocedure),prosrc,proacl::text into d,s,a
   from pg_proc where oid=r.signature::regprocedure;
  if md5(d) is distinct from r.expected_hash then raise exception 'M41_ENTRY_ROOT_DRIFT: %',r.signature;end if;
  if s !~* '\mend[ \t\r\n]*;?[ \t\r\n]*$' then raise exception 'M41_ENTRY_ROOT_BODY_UNSUPPORTED';end if;
  patched:=E'begin\n perform bootsy_authority.assert_current(); -- PLANNER_AUTHORITY_V1 entry fence\n'
   ||regexp_replace(s,';[ \t\r\n]*$','')||E';\nend;';
  execute replace(d,s,patched);
  insert into bootsy_authority.root_fences(signature,previous_hash,current_hash,original_definition,original_acl)
   values(r.signature,md5(d),md5(pg_get_functiondef(r.signature::regprocedure)),d,a);
 end loop;
end $patch$;

