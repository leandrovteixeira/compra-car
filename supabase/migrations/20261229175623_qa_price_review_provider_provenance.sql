-- Preserve actual legacy provider provenance; do not relabel hybrid/deterministic as official-panel.
CREATE OR REPLACE FUNCTION public.qa_price_review_contract(p_finding uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare v record;begin
 if exists(select from public.agent_findings f join public.agent_runs r on r.id=f.run_id
  where f.id=p_finding and r.provider='commercial-source') then
  return public.qa_commercial_price_review_contract(p_finding);
 end if;
 select * into v from public.qa_price_previous_review_evidence(array[p_finding]);
 return jsonb_build_object('revision','PRICE_REVIEW_CONTRACT_V1','provider',(select r.provider from public.agent_findings f join public.agent_runs r on r.id=f.run_id where f.id=p_finding),
  'findingId',p_finding,'sourceUrl',v.source_url,'evidenceAt',v.evidence_at,'observedAmount',v.observed_amount,
  'period',v.period,'verified',coalesce(v.verified,false),'validNow',coalesce(v.valid_now,false),'bonus',v.bonus);
end $function$;
