do $$ begin
 if md5(pg_get_functiondef('public.qa_review_readiness_tick(public.qa_execution_policy_revisions)'::regprocedure))<>'691c9d8f739ddbc86a6de80a0582b3a8'
 then raise exception 'REVIEW_RECONCILIATION_PARALLEL_CHANGE';end if;
end $$;
CREATE OR REPLACE FUNCTION public.qa_review_readiness_tick(p qa_execution_policy_revisions)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare item record;g jsonb;h text;rev integer;changed integer:=0;checked integer:=0;begin
 for item in select q.* from (
  select 'FINDING'::text kind,f.id from public.agent_findings f where f.requires_review
   and public.qa_review_active('FINDING',f.id)
  union all select 'FIPE',c.id from public.agent_fipe_mapping_candidates c where c.decision in('PENDING','DEFER') and public.qa_review_active('FIPE',c.id)
  union all select 'CASE',c.id from public.agent_review_cases c where c.status in('WAITING','POSTPONED')
   and c.case_kind='SPEC_SOURCE_VALIDITY' and public.qa_review_active('CASE',c.id)
  union select s.entity_kind,s.entity_id from public.qa_review_readiness s
   where s.status<>'DECIDED' and (
    (s.entity_kind='FIPE' and exists(select from public.agent_fipe_mapping_candidates c where c.id=s.entity_id and c.decision in('ACCEPT','REJECT')))
    or (s.entity_kind='CASE' and exists(select from public.agent_review_cases c where c.id=s.entity_id and c.status in('APPROVED','REJECTED')))
    or (s.entity_kind='FINDING' and (
     exists(select from public.agent_reviews r where r.finding_id=s.entity_id and r.decision in('ACCEPT','REJECT'))
     or exists(select from public.agent_review_cases c where c.source_ref=s.entity_id::text and c.status in('APPROVED','REJECTED'))))
   )
 )q left join public.qa_review_readiness s on s.entity_kind=q.kind and s.entity_id=q.id
 order by s.checked_at nulls first,q.kind,q.id limit 4
 loop
  g:=public.qa_review_actionability(item.kind,item.id);h:=md5(g::text||coalesce(case when item.kind='FINDING' then
   (select md5(jsonb_build_array(f.fingerprint,f.subject,f.proposal,public.qa_review_evidence(f),public.qa_review_context(f))::text) from public.agent_findings f where f.id=item.id) end,''));
  if not exists(select from public.qa_review_readiness where entity_kind=item.kind and entity_id=item.id and input_hash=h) then
   insert into public.qa_review_readiness(entity_kind,entity_id,status,reason,contract,input_hash)
    values(item.kind,item.id,g->>'status',g->>'reason',g,h)
    on conflict(entity_kind,entity_id) do update set status=excluded.status,reason=excluded.reason,contract=excluded.contract,
     input_hash=excluded.input_hash,revision=qa_review_readiness.revision+1,checked_at=now() returning revision into rev;
   insert into public.qa_review_readiness_events(entity_kind,entity_id,revision,input_hash,contract) values(item.kind,item.id,rev,h,g);
   changed:=changed+1;
  else update public.qa_review_readiness set checked_at=now() where entity_kind=item.kind and entity_id=item.id;end if;
  checked:=checked+1;
 end loop;
 return jsonb_build_object('checked',checked,'changed',changed,'providerCalls',0,'costUsd',0);
end $function$;
