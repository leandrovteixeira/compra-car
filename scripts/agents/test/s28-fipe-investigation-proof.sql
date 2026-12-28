-- Run after installing the two migration definitions INSIDE this transaction.
-- All operational writes and policy probes are rolled back by the caller.
do $$
declare p public.qa_execution_policy_revisions;j public.agent_jobs;a jsonb;b jsonb;before_maps bigint;
begin
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select count(*) into before_maps from public.catalog_mmv_fipe_mappings;
 a:=public.qa_request_fipe_investigation(1173,'096018-7',p.actor_id);
 b:=public.qa_request_fipe_investigation(1173,'096018-7',p.actor_id);
 assert a->>'jobId'=b->>'jobId','SAME_REQUEST_MUST_DEDUPE';
 assert b->>'deduplicated'='true','DEDUPE_RECEIPT_REQUIRED';
 select * into strict j from public.agent_jobs where id=(a->>'jobId')::uuid;
 assert j.input#>>'{fipeInvestigation,originalCode}'='096018-7','ORIGINAL_CODE_LOST';
 assert j.created_by=p.actor_id,'OPERATOR_LOST';
 assert j.input#>>'{s28Planner,maximumUsd}'='0','ZERO_COST_REQUIRED';
 assert (select count(*) from public.catalog_mmv_fipe_mappings)=before_maps,'REQUEST_MUST_NOT_MAP';
 p.paused:=true;
 assert not public.qa_operator_fipe_allowed(p,j),'PAUSE_MUST_BLOCK';
 p.paused:=false;p.profiles:=jsonb_set(p.profiles,'{agentControls,FIPE_DISCOVERY}','false');
 assert not public.qa_operator_fipe_allowed(p,j),'AGENT_OFF_MUST_BLOCK';
 begin
  perform public.qa_request_fipe_investigation(1173,'invalid',p.actor_id);
  raise exception 'INVALID_CODE_ACCEPTED';
 exception when raise_exception then
  if sqlerrm<>'FIPE_CODE_INVALID' then raise;end if;
 end;
 begin
  perform public.qa_request_fipe_investigation(1173,'096018-7',null);
  raise exception 'NULL_ACTOR_ACCEPTED';
 exception when raise_exception then
  if sqlerrm<>'FIPE_ADMIN_REQUIRED' then raise;end if;
 end;
 assert not has_function_privilege('anon','public.qa_request_fipe_investigation(bigint,text,uuid)','EXECUTE'),'ANON_RPC_EXPOSED';
 assert not has_function_privilege('authenticated','public.qa_request_fipe_investigation(bigint,text,uuid)','EXECUTE'),'PUBLIC_RPC_EXPOSED';
 assert not public.qa_official_version_source_allowed('[{"url":"https://www.gwmmotors.com.br/pt/media-center","type":"MEDIA_CENTER"}]',
  'https://evil.test/pt/media-center/news/ora-5'),'EXTERNAL_SOURCE_ALLOWED';
 assert not public.qa_official_version_source_allowed('[{"url":"https://www.gwmmotors.com.br/pt/media-center","type":"MEDIA_CENTER"}]',
  'https://www.gwmmotors.com.br/pt/media-center/news/ora-5?redirect=evil'),'QUERY_SOURCE_ALLOWED';
end $$;
select 'PASS' as manual_request_dedupe_policy_actor_source_guards;
