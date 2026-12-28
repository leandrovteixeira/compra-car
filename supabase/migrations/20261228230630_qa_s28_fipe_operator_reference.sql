-- Operator-provided official reference is attributed evidence, never a fetched official assertion.
create function public.qa_request_fipe_with_reference(p_product bigint,p_code text,p_actor uuid,p_reference text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare receipt jsonb;ref jsonb;mid uuid;candidate record;
begin
 if p_reference is null or length(btrim(p_reference)) not between 1 and 2000 then raise exception 'FIPE_REFERENCE_INVALID';end if;
 receipt:=public.qa_request_fipe_investigation(p_product,p_code,p_actor);
 ref:=jsonb_build_object('text',btrim(p_reference),'operatorId',p_actor,'providedAt',now(),'sourceKind','OPERATOR_OFFICIAL_REFERENCE','verifiedByWorker',false);
 update public.agent_jobs set input=jsonb_set(input,'{fipeInvestigation}',(input->'fipeInvestigation')||
  jsonb_build_object('operatorOfficialReferences',coalesce(input#>'{fipeInvestigation,operatorOfficialReferences}','[]'::jsonb)||jsonb_build_array(ref)))
 where id=(receipt->>'jobId')::uuid returning (input->>'mmvId')::uuid into mid;
 for candidate in select c.id,f.id finding_id from public.agent_fipe_mapping_candidates c
  left join public.agent_findings f on f.subject->>'candidateId'=c.id::text and f.finding_type='FIPE_MAPPING_CANDIDATE'
  where c.mmv_id=mid and c.fipe_code=lpad(split_part(btrim(p_code),'-',1),6,'0')||'-'||split_part(btrim(p_code),'-',2)
 loop
  update public.agent_fipe_mapping_candidates set evidence=evidence||jsonb_build_object('operatorOfficialReferences',
   coalesce(evidence->'operatorOfficialReferences','[]'::jsonb)||jsonb_build_array(ref)) where id=candidate.id;
  if candidate.finding_id is not null and not exists(select from public.agent_evidence where finding_id=candidate.finding_id
   and metadata->>'sourceKind'='OPERATOR_OFFICIAL_REFERENCE' and excerpt=btrim(p_reference)) then
   insert into public.agent_evidence(id,finding_id,source_type,source_url,source_domain,title,excerpt,evidence_fingerprint,metadata,captured_at)
   values(gen_random_uuid(),candidate.finding_id,'FIPE','https://veiculos.fipe.org.br/','veiculos.fipe.org.br',
    'Referência oficial informada pelo operador; sem verificação automática',btrim(p_reference),
    md5(jsonb_build_array(candidate.finding_id,p_actor,btrim(p_reference))::text),ref,now());
  end if;
 end loop;
 return receipt||jsonb_build_object('operatorReferenceAttached',true);
end $$;
revoke all on function public.qa_request_fipe_with_reference(bigint,text,uuid,text) from public,anon,authenticated;
grant execute on function public.qa_request_fipe_with_reference(bigint,text,uuid,text) to service_role;

