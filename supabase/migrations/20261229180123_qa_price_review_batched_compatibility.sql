-- QA: preserve the legacy set-based verifier. Never call it once per finding.
create or replace function public.qa_s28h_price_review_evidence(p_ids uuid[])
returns table(finding_id uuid,source_url text,evidence_at timestamptz,observed_amount numeric,period jsonb,verified boolean,valid_now boolean,bonus text)
language sql stable set search_path='' as $$
 with selected as materialized (
  select f.id,r.provider from public.agent_findings f join public.agent_runs r on r.id=f.run_id where f.id=any(p_ids)
 ), commercial as materialized (
  select id,public.qa_commercial_price_review_contract(id) c from selected where provider='commercial-source'
 )
 select * from public.qa_price_previous_review_evidence(array(select id from selected where provider is distinct from 'commercial-source'))
 union all
 select id,c->>'sourceUrl',(c->>'evidenceAt')::timestamptz,(c->>'observedAmount')::numeric,
  nullif(c->'period','null'::jsonb),coalesce((c->>'verified')::boolean,false),coalesce((c->>'validNow')::boolean,false),c->>'bonus'
 from commercial
$$;
