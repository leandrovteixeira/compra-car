-- The last effective publication or withdrawal is a barrier. A draft never replaces a publication.
create or replace view public.vw_product_public_price_periods with (security_invoker=true) as
with timeline as (
 select p.*,lead(p.starts_on) over(partition by p.product_id order by p.starts_on,p.id) as next_starts_on
 from public.product_public_prices p
 where p.price_type='msrp' and (p.status='published' or (p.status in ('archived','rejected') and p.published_at is not null))
)
select p.id,p.product_id,p.amount,p.currency_code,p.starts_on,p.next_starts_on,
 least(p.ends_on,p.next_starts_on-1) ends_on,p.published_at,
 coalesce(p.source_snapshot->>'sourceUrl',p.source_reference) as source,
 p.source_snapshot#>>'{panel,commercialTerms}' as commercial_terms,
 p.source_snapshot#>>'{panel,manufacturerStartsOn}' as manufacturer_starts_on,
 p.ends_on as recorded_ends_on
from timeline p where p.status='published' and p.amount>0;

create function public.qa_s28k_msrp_status(as_of date, starts date, ends date, successor date)
returns text language sql immutable set search_path='' as $$
 select case when as_of is null or starts is null or starts>as_of or successor<=as_of then 'UNAVAILABLE'
  when ends<as_of then 'LAST_KNOWN' else 'CURRENT' end
$$;
revoke all on function public.qa_s28k_msrp_status(date,date,date,date) from public,anon,authenticated;
grant execute on function public.qa_s28k_msrp_status(date,date,date,date) to service_role;

create or replace view public.vw_current_product_public_prices with (security_invoker=true) as
select p.id,p.product_id,p.amount,p.currency_code,p.starts_on,p.next_starts_on,p.ends_on,p.published_at,
 p.source,p.commercial_terms,p.manufacturer_starts_on,p.recorded_ends_on,
 (select max(o.observed_at) from public.agent_price_observations o
   join public.agent_runs r on r.id=o.run_id and r.status='COMPLETED' and r.agent_type='PRICE_INTELLIGENCE'
   where o.product_id=p.product_id and o.source_url=p.source and o.amount_brl=p.amount and o.market='BR'
   and r.provider='official-panel' and r.input->>'productId'=o.product_id::text
   and o.observed_at>=coalesce((select pp.published_at from public.product_public_prices pp where pp.product_id=p.product_id
   and pp.starts_on<p.starts_on and pp.published_at is not null order by pp.starts_on desc limit 1),'-infinity')) last_observed_at,
 status.price_status,status.price_status='CURRENT' is_current,status.price_status='LAST_KNOWN' is_last_known
from public.vw_product_public_price_periods p
cross join lateral (select public.qa_s28k_msrp_status((now() at time zone 'America/Sao_Paulo')::date,
 p.starts_on,p.ends_on,p.next_starts_on) price_status) status
where status.price_status<>'UNAVAILABLE';

create or replace view public.vw_product_value_current_v2 with (security_invoker=true) as
 SELECT product.id AS product_id,
    concat(product.brand, ' ', product.model, ' ', product.version, ' MY', product.model_year) AS product_name,
    product.brand,
    product.model,
    product.version,
    product.model_year,
    current_price.amount AS public_price,
    round(sum(
        CASE
            WHEN ((spec.type)::text = 'numeric'::text) THEN (COALESCE(product_spec.value, (0)::numeric) * COALESCE(spec.unit_perceived_value, (0)::numeric))
            WHEN ((spec.type)::text = 'binary'::text) THEN
            CASE
                WHEN (product_spec.is_present IS TRUE) THEN COALESCE(spec.unit_perceived_value, (0)::numeric)
                ELSE (0)::numeric
            END
            WHEN ((spec.type)::text = 'scale'::text) THEN
            CASE
                WHEN (product_spec.is_present IS TRUE) THEN COALESCE(spec.relative_value, (0)::numeric)
                ELSE (0)::numeric
            END
            ELSE (0)::numeric
        END), 0) AS perceived_value_total, max(current_price.price_status) as price_status, max(current_price.source) as price_source, max(current_price.last_observed_at) as price_observed_at
   FROM (((products product
     JOIN product_specs product_spec ON ((product_spec.product_id = product.id)))
     JOIN specs spec ON ((spec.id = product_spec.equipment_id)))
     JOIN vw_current_product_public_prices current_price ON ((current_price.product_id = product.id)))
  WHERE ((product.is_active = true) AND (spec.is_active = true))
  GROUP BY product.id, product.brand, product.model, product.version, product.model_year, current_price.amount;

CREATE OR REPLACE FUNCTION public.qa_s28h_price_review_evidence(p_ids uuid[])
 RETURNS TABLE(finding_id uuid, source_url text, evidence_at timestamp with time zone, observed_amount numeric, period jsonb, verified boolean, valid_now boolean, bonus text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with selected as (
  select f.id, f.run_id, f.fingerprint, e.captured_at, e.source_type, f.subject, f.proposal, f.payload, e.source_url, e.created_at, e.excerpt, e.metadata m,
   e.evidence_fingerprint, origin.provider='official-panel' or e.metadata ? 'snapshot' or
     exists(select from public.agent_evidence prev where prev.finding_id=f.id and prev.metadata ? 'snapshot') as panel
  from public.agent_findings f join public.agent_runs origin on origin.id=f.run_id
  join lateral (select * from public.agent_evidence a where a.finding_id=f.id
     order by a.created_at desc,a.id desc limit 1) e on true
  where f.id=any(p_ids) and f.finding_type in ('NEW_PRICE','PRICE_CHANGE')
   and origin.status='COMPLETED' and origin.market='BR' and origin.agent_type='PRICE_INTELLIGENCE'
 ), proof as (
  select s.*, o.amount_brl, o.observed_at, first_seen.at_time,
   case when s.panel then
     o.amount_brl>0 and o.source_fingerprint=s.evidence_fingerprint and o.source_url=s.source_url
     and o.product_id::text=s.subject->>'productId' and o.model_year::text=s.subject->>'modelYear'
     and o.market='BR' and o.state='new_price'
     and s.m->>'productId'=o.product_id::text and s.m->>'modelYear'=o.model_year::text
     and s.m->>'mmvId'=coalesce(s.subject->>'mmvIdentity',s.subject->>'mmvId')
     and s.m->>'currencyCode'='BRL' and s.m->>'priceType'='msrp'
     and s.m->'amount'=to_jsonb(o.amount_brl)
     and s.proposal->>'currencyCode'='BRL'
     and coalesce(s.proposal->>'startsOn',s.m->>'startsOn') is not distinct from s.m->>'startsOn'
     and coalesce(s.proposal->>'endsOn',s.m->>'endsOn') is not distinct from s.m->>'endsOn'
     and snap.http_status=200 and snap.content_sha256 ~ '^[0-9a-f]{64}$'
     and snap.source_url=o.source_url and snap.brand=o.brand and snap.market='BR'
     and snap.observed_at=o.observed_at and o.observed_at=s.captured_at and first_seen.at_time is not null
     and r.input->>'snapshotId'=snap.id::text and r.brand=o.brand
     and exists(select from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
        join public.catalog_mmv_model_years y on y.mmv_id=p.mmv_id and y.model_year=p.model_year
        where p.id=o.product_id and p.is_active and m.market='BR' and m.status='ACTIVE' and y.status='ACTIVE'
         and p.brand=o.brand and m.brand=p.brand and m.model=p.model and upper(m.official_version_label)=upper(p.version)
         and p.model_year=o.model_year and p.mmv_id::text=s.m->>'mmvId'
         and exists(select from jsonb_array_elements(snap.semantic_document->'vehicles') v
           where upper(v->>'model')=upper(p.model) and upper(v->>'version')=upper(p.version)
           and case when s.m->>'startsOn' is null then
            s.run_id=r.id and s.fingerprint=s.evidence_fingerprint and s.m->>'basis'='ADVERTISED_TRIM_PRICE'
            and s.proposal->>'startsOn' is null and s.proposal->>'priceType'='msrp'
            and s.proposal->'amount'=s.m->'amount' and s.proposal->'endsOn'=s.m->'endsOn'
            and v#>'{offer,amount}'=s.m->'amount' and v#>>'{offer,terms}'=s.m->>'commercialTerms'
            and s.proposal->>'commercialTerms'=s.m->>'commercialTerms' and r.summary->>'commercialTerms'=s.m->>'commercialTerms'
            and v->>'modelYear' is null and (v->>'locator')||'/column:'||(v->>'version')=s.m->>'locator'
            and s.excerpt=concat_ws(' ',v->>'excerpt',v#>>'{offer,terms}')
            and s.fingerprint=encode(sha256(convert_to(jsonb_build_array(p.id,p.mmv_id,p.model_year,
              s.proposal-'workflowStatus',s.excerpt)::text,'UTF8')),'hex')
            and exists(select from public.agent_jobs j where j.run_id=r.id and j.status='COMPLETED'
             and j.id::text=r.input->>'jobId' and j.job_type=r.agent_type and j.brand=p.brand)
            and not exists(select from public.products alt where alt.is_active and alt.mmv_id=p.mmv_id and alt.id<>p.id)
           else v->>'locator'=s.m->>'locator' and v->>'modelYear'=p.model_year::text end))
     and exists(select from public.brand_connector_targets t join public.brand_connectors bc on bc.target_id=t.id
       cross join lateral jsonb_array_elements(bc.source_entries) entry
       where t.brand=o.brand and t.market='BR' and entry->>'url'=o.source_url
        and entry->>'type'='MODEL_PAGE' and exists(select from unnest(bc.allowed_domains) d
         where lower(split_part(o.source_url,'/',3))=lower(d) or right(lower(split_part(o.source_url,'/',3)),length(d)+1)='.'||lower(d)))
     and case when s.proposal->>'amount' ~ '^[0-9]{1,12}([.][0-9]{1,2})?$'
       then (s.proposal->>'amount')::numeric=o.amount_brl else false end
     and r.provider='official-panel' and r.status='COMPLETED' and r.agent_type='PRICE_INTELLIGENCE'
     and r.market='BR' and r.summary->>'finding'=s.id::text and r.summary->>'source'=s.source_url
     and r.input->>'productId'=s.subject->>'productId' and r.input->>'mmvId'=s.m->>'mmvId'
     and r.summary @> jsonb_build_object('amount',o.amount_brl,'startsOn',s.m->>'startsOn',
       'endsOn',s.m->>'endsOn','snapshot',s.m->>'snapshot','locator',s.m->>'locator',
       'priceType','msrp','currencyCode','BRL')
    else s.proposal->>'endsOn' is null and s.source_type in ('OFFICIAL_MODEL_PAGE','OFFICIAL_PRICE_LIST')
      and s.m->>'contentHash' ~ '^[a-f0-9]{64}$' and s.captured_at is not null and s.captured_at<=now()
      and s.proposal->>'currencyCode'='BRL' and exists(select from public.agent_price_observations prior
        where prior.run_id=s.run_id and prior.product_id::text=s.subject->>'productId'
        and prior.model_year::text=s.subject->>'modelYear' and prior.market='BR'
        and prior.source_url=s.source_url and prior.source_fingerprint=s.m->>'contentHash'
        and case when s.proposal->>'amount' ~ '^[0-9]{1,12}([.][0-9]{1,2})?$'
         then prior.amount_brl=(s.proposal->>'amount')::numeric and prior.amount_brl>0 else false end)
     end ok
  from selected s left join public.agent_runs r on r.id::text=s.m->>'runId'
  left join public.agent_price_observations o on o.run_id=r.id and o.source_url=s.source_url
  left join public.agent_source_snapshots snap on snap.id::text=s.m->>'snapshot'
  left join lateral (
   select min(a.observed_at) at_time from public.agent_price_observations a
   join public.agent_runs ar on ar.id=a.run_id and ar.status='COMPLETED' and ar.provider='official-panel'
   join public.agent_source_snapshots ss on ss.id::text=ar.input->>'snapshotId' and ss.source_url=a.source_url
     and ss.observed_at=a.observed_at and ss.http_status=200 and ss.brand=a.brand
   where a.source_fingerprint=o.source_fingerprint and a.product_id=o.product_id and a.model_year=o.model_year
    and a.brand=o.brand and a.amount_brl=o.amount_brl and a.source_url=o.source_url and a.market='BR'
    and a.observed_at<=o.observed_at and ar.agent_type='PRICE_INTELLIGENCE' and ar.input->>'mmvId'=s.m->>'mmvId'
  ) first_seen on true
 ), dated as (
  select *,case when panel and ok then coalesce((m->>'startsOn')::date,(at_time at time zone 'America/Sao_Paulo')::date) end effective_start
  from proof
 )

 select id, source_url, coalesce(observed_at,captured_at), case when panel then amount_brl end,
  case when panel and ok then m||jsonb_build_object('effectiveStartsOn',effective_start,'manufacturerStartsOn',m->'startsOn','firstObservedAt',at_time,'lastObservedAt',observed_at) end,
  coalesce(ok and source_url ~ '^https://[^/@[:space:]]+(/|$)'
    and coalesce(proposal->>'priceType','msrp')='msrp',false),
  case when panel and ok then (now() at time zone 'America/Sao_Paulo')::date
    between effective_start and coalesce((m->>'endsOn')::date,'infinity'::date) else not panel end,
  case when panel and ok then (regexp_match(excerpt,'Bônus de R\$ *([0-9.]+,[0-9]{2})','i'))[1] end
 from dated
$function$
;
do $patch$
declare src text:=pg_get_functiondef('public.s28_decide_price_finding(uuid,text,uuid,text,date)'::regprocedure);
begin
 if strpos(src,$old$p_starts_on:=coalesce((panel_period->>'startsOn')::date,(f.created_at at time zone 'America/Sao_Paulo')::date);$old$)=0 then raise exception 'DRIFT s28_decide_price_finding(uuid,text,uuid,text,date)';end if;
 src:=replace(src,$old$p_starts_on:=coalesce((panel_period->>'startsOn')::date,(f.created_at at time zone 'America/Sao_Paulo')::date);$old$,$new$p_starts_on:=coalesce((panel_period->>'effectiveStartsOn')::date,(f.proposal->>'startsOn')::date,(proof.evidence_at at time zone 'America/Sao_Paulo')::date);$new$);
 execute src;
end $patch$;

do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$'currentPrice',exists(select from public.vw_current_product_public_prices where product_id=pr.id and amount>0)$old$)=0 then raise exception 'DRIFT qa_s28h_hour(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$'currentPrice',exists(select from public.vw_current_product_public_prices where product_id=pr.id and amount>0)$old$,$new$'currentPrice',exists(select from public.vw_current_product_public_prices where product_id=pr.id and is_current),
      'priceStatus',coalesce((select price_status from public.vw_current_product_public_prices where product_id=pr.id),'UNAVAILABLE')$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure);
begin
 if strpos(src,$old$current_amount numeric;$old$)=0 then raise exception 'DRIFT qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)';end if;
 src:=replace(src,$old$current_amount numeric;$old$,$new$current_amount numeric; last_known boolean; observed_quote jsonb;$new$);
 if strpos(src,$old$select amount into current_amount from public.vw_current_product_public_prices$old$)=0 then raise exception 'DRIFT qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)';end if;
 src:=replace(src,$old$select amount into current_amount from public.vw_current_product_public_prices$old$,$new$select amount,is_last_known into current_amount,last_known from public.vw_current_product_public_prices$new$);
 if strpos(src,$old$  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric)
   then return '{"state":"RESOLVED"}';end if;$old$)=0 then raise exception 'DRIFT qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)';end if;
 src:=replace(src,$old$  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric)
   then return '{"state":"RESOLVED"}';end if;$old$,$new$  -- A captured amount can be observed again even when the campaign expired.
  -- It is never a renewal or a publication.
  observed_quote:=quote;
  if current_amount>0 and panel is not null and quote is null then
    if panel#>>'{v,sheet}'='TRIM_COLUMN' and panel#>>'{v,offer,amount}'=trunc(current_amount)::text
      and current_amount=trunc(current_amount) and position('R$ '||to_char(current_amount,'FM999,999') in replace(panel#>>'{v,excerpt}','.',','))>0
    then observed_quote:=jsonb_build_object('amount',current_amount);
    elsif panel#>>'{v,excerpt}' ~* 'válido de [0-9]{2}/[0-9]{2}/[0-9]{4}' then
      observed_quote:=public.qa_s28h_msrp(panel#>>'{v,excerpt}',to_date(substring(panel#>>'{v,excerpt}' from '(?i)válido de ([0-9/]{10})'),'DD/MM/YYYY'));
    end if;
  end if;
  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric) then
    if (observed_quote->>'amount')::numeric=current_amount
     and (panel->>'observed_at')::timestamptz>=(now()-interval '7 days')
     and not exists(select from public.agent_price_observations o where o.product_id=pr.id and o.model_year=pr.model_year
      and o.source_url=panel->>'source_url' and o.observed_at>=(panel->>'observed_at')::timestamptz)
     and exists(select from public.qa_s28j_sources(public.qa_s28f_key(pr.brand)) src where src.id::text=panel->>'id')
    then quote:=jsonb_build_object('amount',current_amount,'observationOnly',true,'lastKnown',last_known,'snapshot',panel->>'id');
    else return jsonb_build_object('state',case when last_known then 'REFRESH_REQUIRED' else 'RESOLVED' end,
       'priceStatus',case when last_known then 'LAST_KNOWN' else 'CURRENT' end,'amount',current_amount); end if;
  end if;$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_record_price(public.products,jsonb,uuid,jsonb)'::regprocedure);
begin
 if strpos(src,$old$ select id into prior from public.product_public_prices$old$)=0 then raise exception 'DRIFT qa_s28h_record_price(public.products,jsonb,uuid,jsonb)';end if;
 src:=replace(src,$old$ select id into prior from public.product_public_prices$old$,$new$ if quote->>'observationOnly'='true' then
   if not exists(select from public.vw_current_product_public_prices where product_id=pr.id and amount=amount_brl)
    then raise exception 'STALE_MSRP';end if;
   insert into public.agent_price_observations(run_id,product_id,market,brand,model_year,source_url,
    source_fingerprint,amount_brl,state,evidence_excerpt,observed_at)
   select rid,pr.id,'BR',pr.brand,pr.model_year,panel->>'source_url',
    encode(sha256(convert_to(jsonb_build_array(pr.id,pr.model_year,panel->>'id',panel#>>'{v,excerpt}')::text,'UTF8')),'hex'),
    amount_brl,'unchanged',left(panel#>>'{v,excerpt}',220),(panel->>'observed_at')::timestamptz
   where not exists(select from public.agent_price_observations o where o.product_id=pr.id and o.source_url=panel->>'source_url'
    and o.observed_at>=(panel->>'observed_at')::timestamptz);
   return jsonb_build_object('state',case when quote->>'lastKnown'='true' then 'REFRESH_REQUIRED' else 'RESOLVED' end,
     'amount',amount_brl,'published',false,'observationOnly',true);
 end if;
 select id into prior from public.product_public_prices$new$);
 execute src;
end $patch$;

do $patch$
declare src text:=pg_get_functiondef('public.s28_decide_price_finding(uuid,text,uuid,text,date)'::regprocedure);
begin
 if strpos(src,$old$'panel',panel_period$old$)=0 then raise exception 'DRIFT s28_decide_price_finding(uuid,text,uuid,text,date)';end if;
 src:=replace(src,$old$'panel',panel_period$old$,$new$'panel',panel_period,'effectiveStartsOn',p_starts_on,'manufacturerStartsOn',coalesce(panel_period->'manufacturerStartsOn',f.proposal->'startsOn'),'lastObservedAt',proof.evidence_at$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28f_target(text,uuid)'::regprocedure);
begin
 if strpos(src,$old$where vp.product_id=pid$old$)=0 then raise exception 'DRIFT qa_s28f_target(text,uuid)';end if;
 src:=replace(src,$old$where vp.product_id=pid$old$,$new$where vp.is_current and vp.product_id=pid$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28f_evidence(text)'::regprocedure);
begin
 if strpos(src,$old$where vp.product_id=l.id$old$)=0 then raise exception 'DRIFT qa_s28f_evidence(text)';end if;
 src:=replace(src,$old$where vp.product_id=l.id$old$,$new$where vp.is_current and vp.product_id=l.id$new$);
 execute src;
end $patch$;
