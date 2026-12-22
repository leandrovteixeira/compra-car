-- Preserve the exact validity and version on both the existing and new finding.
-- Keep original findings and human decisions. Attach corroboration to a matching open proposal.
create or replace function public.qa_s28h_record_price(pr public.products, panel jsonb, rid uuid, quote jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare f public.agent_findings; fp text; prior bigint; amount_brl numeric:=(quote->>'amount')::numeric;
begin
 perform pg_advisory_xact_lock(9472,pr.id::int);
 select id into prior from public.product_public_prices where product_id=pr.id and status='published'
 order by starts_on desc,id desc limit 1;
 select af.* into f from public.agent_findings af join public.agent_runs ar on ar.id=af.run_id
 where af.subject->>'productId'=pr.id::text and ar.agent_type='PRICE_INTELLIGENCE'
 and af.finding_type in ('NEW_PRICE','PRICE_CHANGE') and af.requires_review
 order by af.created_at desc,af.id desc limit 1 for update of af;
 if f.id is not null and (exists(select from public.agent_reviews where finding_id=f.id)
    or exists(select from public.agent_review_cases where source_ref=f.id::text)
    or f.proposal->>'currencyCode' is distinct from 'BRL'
    or (f.proposal->>'amount')::numeric is distinct from amount_brl
    or f.subject->>'modelYear' is distinct from pr.model_year::text
    or coalesce(f.subject->>'mmvIdentity',f.subject->>'mmvId') is distinct from pr.mmv_id::text)
 then return '{"state":"REVIEW_CONFLICT"}'; end if;
 fp:=encode(sha256(convert_to(jsonb_build_array(pr.id,pr.mmv_id,pr.model_year,quote,panel#>>'{v,excerpt}')::text,'UTF8')),'hex');
 insert into public.agent_price_observations(run_id,product_id,market,brand,model_year,source_url,
 source_fingerprint,amount_brl,state,evidence_excerpt,observed_at)
 values(rid,pr.id,'BR',pr.brand,pr.model_year,panel->>'source_url',fp,amount_brl,'new_price',
 left(panel#>>'{v,excerpt}',220),(panel->>'observed_at')::timestamptz);
 if f.id is null then
  f.id:=gen_random_uuid();
  insert into public.agent_findings(id,run_id,finding_type,fingerprint,subject_key,title,requires_review,subject,proposal,payload)
  values(f.id,rid,case when prior is null then 'NEW_PRICE' else 'PRICE_CHANGE' end,fp,pr.id::text,
  concat_ws(' ',pr.brand,pr.model,pr.version,pr.model_year,'MSRP'),true,
  jsonb_build_object('productId',pr.id::text,'mmvIdentity',pr.mmv_id,'modelYear',pr.model_year),
  quote||'{"workflowStatus":"needs_review"}',jsonb_build_object('observedAmount',amount_brl,'priorPriceId',prior));
 end if;
 insert into public.agent_evidence(id,finding_id,source_type,source_url,excerpt,evidence_fingerprint,metadata,captured_at)
 values(gen_random_uuid(),f.id,'MODEL_PAGE',panel->>'source_url',left(panel#>>'{v,excerpt}',210)||' … '||substring(panel#>>'{v,excerpt}' from 'válido de .{10} até .{10}'),fp,
 quote||jsonb_build_object('productId',pr.id,'mmvId',pr.mmv_id,'modelYear',pr.model_year,'snapshot',panel->>'id','locator',panel#>>'{v,locator}','runId',rid),
 (panel->>'observed_at')::timestamptz) on conflict(finding_id,evidence_fingerprint) do nothing;
 return quote||jsonb_build_object('state','AWAITING_REVIEW','finding',f.id,'published',false);
end $$;


-- Keep the same approval flow. On approval only, use the documented MSRP period.
do $patch$
declare def text:=pg_get_functiondef('public.s28_decide_price_finding(uuid,text,uuid,text,date)'::regprocedure);
begin
 if position('p_starts_on:=(f.created_at' in def)=0 or position('p_starts_on,null,''draft''' in def)=0
 then raise exception 'PRICE_DECISION_SHAPE_CHANGED';end if;
 def:=replace(def,'DECLARE actor uuid', 'DECLARE panel_period jsonb; actor uuid');
 def:=replace(def,'IF p_starts_on IS NULL THEN',$sql$
   SELECT e.metadata INTO panel_period FROM public.agent_evidence e
    JOIN public.agent_runs proof ON proof.id::text=e.metadata->>'runId'
     AND proof.provider='official-panel' AND proof.agent_type='PRICE_INTELLIGENCE'
     AND proof.input->>'productId'=p.id::text AND proof.summary->>'finding'=f.id::text
     AND proof.summary->>'snapshot'=e.metadata->>'snapshot'
     AND proof.summary->>'startsOn'=e.metadata->>'startsOn' AND proof.summary->>'endsOn'=e.metadata->>'endsOn'
     AND (proof.summary->>'amount')::numeric=(f.proposal->>'amount')::numeric
    WHERE e.finding_id=f.id AND e.metadata->>'mmvId'=p.mmv_id::text
     AND e.metadata->>'modelYear'=p.model_year::text
    ORDER BY e.created_at DESC LIMIT 1;
   IF panel_period IS NOT NULL THEN
    p_starts_on:=(panel_period->>'startsOn')::date;
    IF (now() at time zone 'America/Sao_Paulo')::date NOT BETWEEN p_starts_on AND (panel_period->>'endsOn')::date
    THEN RAISE EXCEPTION 'PRICE_PANEL_EXPIRED';END IF;
   END IF;
   IF p_starts_on IS NULL THEN$sql$);
 def:=replace(def,'p_starts_on,null,''draft''','p_starts_on,(panel_period->>''endsOn'')::date,''draft''');
 if position('DECLARE panel_period' in def)=0 then raise exception 'PRICE_ACTOR_SHAPE_CHANGED';end if;
 execute def;
end $patch$;
