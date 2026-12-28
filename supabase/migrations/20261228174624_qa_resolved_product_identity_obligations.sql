-- QA-only read projection. No product, finding, evidence, decision or archive is changed.
create index if not exists qa_mmv_resolution_product_receipts on public.qa_mmv_resolution_decisions(product_id,created_at desc) where product_id is not null;
create function public.qa_mmv_legacy_obligation_resolution(p_finding uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare f public.agent_findings;sf public.agent_findings;pr public.products;d public.qa_mmv_resolution_decisions;
begin
 select * into f from public.agent_findings where id=p_finding;
 if f.id is null or f.finding_type<>'AMBIGUOUS_MMV' or f.payload->>'reasonCode' is distinct from 'LEGACY_PRODUCT_IDENTITY_GAP'
  or f.subject_key is distinct from 'legacy-product:'||(f.subject->>'productId')
  or coalesce(f.subject->>'productId','')!~'^[1-9][0-9]*$' then return null;end if;
 select * into pr from public.products where id::text=f.subject->>'productId';
 if pr.id is null then return null;end if;
 for d in select q.* from public.qa_mmv_resolution_decisions q
  join public.agent_findings source on source.id=q.finding_id and source.fingerprint=q.finding_fingerprint
  join public.agent_review_cases c on c.id=q.case_id and c.source_ref=q.finding_id::text and c.source_snapshot_fingerprint=q.finding_fingerprint
  join public.agent_decision_events e on e.id=q.event_id and e.case_id=c.id and e.snapshot_fingerprint=q.finding_fingerprint
  where q.product_id=pr.id and q.scope_key='product:'||pr.id
   and q.receipt->>'decisionId'=q.id::text and q.receipt->>'productId'=pr.id::text and q.receipt->>'action'=q.action
   and e.effect_receipt->>'decisionId'=q.id::text
   and ((q.action in('LINK','CREATE') and c.status='APPROVED' and e.resulting_status='APPROVED'
     and e.action=case q.action when 'LINK' then 'MERGE' else 'APPROVE' end and e.canonical_target_ref=q.mmv_id::text)
    or (q.action='REJECT' and c.status='REJECTED' and e.resulting_status='REJECTED' and e.action='REJECT'))
  order by q.created_at desc,q.id desc limit 20 loop
  if d.action='REJECT' then
   if d.finding_id=f.id and d.finding_fingerprint=f.fingerprint then
    return jsonb_build_object('status','REJECTED','scopeKey',d.scope_key,'decisionId',d.id);end if;
   continue;
  end if;
  if pr.mmv_id is distinct from d.mmv_id or d.receipt->>'mmvId' is distinct from pr.mmv_id::text
   or public.qa_s28f_key(pr.brand)<>public.qa_s28f_key(d.validated_identity->>'brand')
   or public.qa_legacy_mmv_label(pr.model)<>public.qa_legacy_mmv_label(d.validated_identity->>'model')
   or public.qa_legacy_mmv_label(pr.version)<>public.qa_legacy_mmv_label(d.validated_identity->>'version')
   or pr.model_year::text is distinct from d.receipt#>>'{previousProductIdentity,modelYear}'
   or not exists(select from jsonb_array_elements(public.qa_canonical_identity_search(d.validated_identity,'')->'matches') m
     where m->>'id'=pr.mmv_id::text and m->>'compatible'='true') then continue;end if;
  select * into sf from public.agent_findings where id=d.finding_id;
  if sf.finding_type<>'AMBIGUOUS_MMV' or sf.payload->>'reasonCode' is distinct from 'LEGACY_PRODUCT_IDENTITY_GAP'
   or sf.subject_key is distinct from f.subject_key or sf.subject->>'productId' is distinct from f.subject->>'productId'
   or f.created_at>d.created_at
   or public.qa_s28f_key(f.subject->>'brand')<>public.qa_s28f_key(pr.brand)
   or public.qa_legacy_mmv_label(f.subject->>'model')<>public.qa_legacy_mmv_label(pr.model)
   or f.subject->>'modelYear' is distinct from pr.model_year::text
   or f.subject->'mmvId' is distinct from sf.subject->'mmvId'
   or f.payload#>'{reconciliation,revision}' is distinct from sf.payload#>'{reconciliation,revision}'
   or f.payload#>'{reconciliation,reason}' is distinct from sf.payload#>'{reconciliation,reason}'
   or f.payload#>'{reconciliation,collision}' is distinct from sf.payload#>'{reconciliation,collision}'
   or f.payload#>'{reconciliation,candidate}' is distinct from sf.payload#>'{reconciliation,candidate}'
   or f.payload->'structuredCandidate' is distinct from sf.payload->'structuredCandidate'
   or (f.payload#>>'{reconciliation,productId}' is not null and f.payload#>>'{reconciliation,productId}'<>pr.id::text)
   then continue;end if;
  -- Only previously assessed evidence contained in the applied decision is equivalent.
  if not exists(select from public.agent_evidence where finding_id=f.id) or exists(
   select from public.agent_evidence e where e.finding_id=f.id and not exists(
    select from jsonb_array_elements(coalesce(d.evidence->'references','[]')) proof
    where proof->>'url'=e.source_url and proof->>'fingerprint'=e.evidence_fingerprint
     and coalesce(proof->>'excerpt','')=coalesce(e.excerpt,''))) then continue;end if;
  return jsonb_build_object('status','APPROVED','scopeKey',d.scope_key,'decisionId',d.id,
   'sourceFindingId',sf.id,'mmvId',pr.mmv_id,'reason','APPLIED_EQUIVALENT_PRODUCT_IDENTITY');
 end loop;
 return null;
end $$;

-- Bounded adapter contract for the inbox; exact individual scopes remain independent.
create function public.qa_mmv_operational_resolutions(p_findings uuid[])
returns table(finding_id uuid,scope_key text,status text) language sql stable security definer set search_path='' as $$
 with requested as(select distinct id from unnest(p_findings) id limit 100),
 direct as(
 select d.finding_id,d.scope_key,case when d.action='REJECT' then 'REJECTED' else 'APPROVED' end status
 from public.qa_mmv_resolution_decisions d join requested r on r.id=d.finding_id
 join public.agent_findings f on f.id=d.finding_id and f.fingerprint=d.finding_fingerprint
 join public.agent_review_cases c on c.id=d.case_id and c.source_ref=f.id::text and c.source_snapshot_fingerprint=f.fingerprint
 join public.agent_decision_events e on e.id=d.event_id and e.case_id=c.id and e.effect_receipt->>'decisionId'=d.id::text
 where d.receipt->>'decisionId'=d.id::text and
  ((d.action='REJECT' and c.status='REJECTED' and e.resulting_status='REJECTED' and e.action='REJECT')
   or (d.action in('LINK','CREATE') and c.status='APPROVED' and e.resulting_status='APPROVED'
    and e.canonical_target_ref=coalesce(d.mmv_id,d.model_id)::text
    and ((d.product_id is null and exists(select from public.catalog_models m where m.id=d.model_id and m.status='ACTIVE'))
      or exists(select from public.products p join public.catalog_mmvs m on m.id=p.mmv_id and m.status='ACTIVE'
        where p.id=d.product_id and p.mmv_id=d.mmv_id and d.receipt->>'mmvId'=p.mmv_id::text)))))
 select * from direct
 union
 select r.id,x.proof->>'scopeKey',x.proof->>'status' from requested r
 cross join lateral(select public.qa_mmv_legacy_obligation_resolution(r.id) proof)x where x.proof is not null
$$;

-- Shared read projection also prevents an already applied obligation being committed again.
do $state$
declare src text;a int;b int;
begin
 src:=replace(pg_get_functiondef('public.qa_review_state(text,uuid)'::regprocedure),chr(13),'');
 src:=replace(src,'declare b public.qa_review_archive_batches;','declare product_resolution jsonb;b public.qa_review_archive_batches;');
 a:=strpos(src,'  if f.payload->>''reasonCode''=''LEGACY_PRODUCT_IDENTITY_GAP'' and exists(');
 b:=strpos(src,'  select * into r from public.agent_runs where id=f.run_id;');
 if a=0 or b<=a then raise exception 'RESOLVED_INBOX_STATE_DRIFT';end if;
 src:=overlay(src placing $new$  product_resolution:=public.qa_mmv_legacy_obligation_resolution(ref);
  if product_resolution is not null then
   return product_resolution||jsonb_build_object('state','RESOLVED','reason','APPLIED_PRODUCT_IDENTITY_OBLIGATION');
  end if;

$new$ from a for b-a);
 -- This obligation needs its own applied proof, even when a generic context says resolved.
 src:=replace(src,'if ctx.canonical_resolved then','if ctx.canonical_resolved and not (f.finding_type=''AMBIGUOUS_MMV'' and f.payload->>''reasonCode''=''LEGACY_PRODUCT_IDENTITY_GAP'') then');
 execute src;
end $state$;
revoke all on function public.qa_mmv_legacy_obligation_resolution(uuid),public.qa_mmv_operational_resolutions(uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.qa_mmv_operational_resolutions(uuid[]) to service_role;
notify pgrst,'reload schema';
