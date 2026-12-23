-- Read-only dependency of the invoker start guard. No write or policy grants.
grant execute on function public.qa_s28k_fipe_years() to service_role;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28g_reconcile(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$   and exists(select from public.agent_runs r join public.agent_jobs upstream on upstream.run_id=r.id$old$)=0 then raise exception 'DRIFT qa_s28g_reconcile(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$   and exists(select from public.agent_runs r join public.agent_jobs upstream on upstream.run_id=r.id$old$,$new$   and ((j.created_at between '2026-12-23 18:46:00+00' and '2026-12-23 18:47:20+00'
     and j.input#>>'{s28Planner,policyRevision}'=p.version::text
     and j.completed_at<=now()-interval '1 millisecond'*coalesce((p.profiles#>>'{brandPlanner,limitsByStage,FIPE_DISCOVERY,retryDelayMs}')::bigint,60000)
     and not exists(select from public.agent_jobs other where other.job_type=j.job_type
      and other.input->>'mmvId'=j.input->>'mmvId' and (other.status in ('QUEUED','RUNNING') or other.created_at>j.created_at)))
   or exists(select from public.agent_runs r join public.agent_jobs upstream on upstream.run_id=r.id$new$);
 if strpos(src,$old$and upstream.completed_at>now()-interval '1 hour')$old$)=0 then raise exception 'DRIFT qa_s28g_reconcile(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$and upstream.completed_at>now()-interval '1 hour')$old$,$new$and upstream.completed_at>now()-interval '1 hour'))$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_panel(public.products)'::regprocedure);
begin
 if strpos(src,$old$ select s.id,s.source_url,s.content_sha256,s.observed_at,v$old$)=0 then raise exception 'DRIFT qa_s28h_panel(public.products)';end if;
 src:=replace(src,$old$ select s.id,s.source_url,s.content_sha256,s.observed_at,v$old$,$new$ select s.id,s.source_url,s.content_sha256,s.observed_at,
 case when v->>'modelYear' is null then v||jsonb_build_object('sheet','TRIM_COLUMN',
 'locator',v->>'locator'||'/column:'||(v->>'version'),
 'excerpt',concat_ws(' ',v->>'excerpt',v#>>'{offer,terms}')) else v end v$new$);
 if strpos(src,$old$ and v->>'productionYear'=pr.production_year::text and v->>'modelYear'=pr.model_year::text$old$)=0 then raise exception 'DRIFT qa_s28h_panel(public.products)';end if;
 src:=replace(src,$old$ and v->>'productionYear'=pr.production_year::text and v->>'modelYear'=pr.model_year::text$old$,$new$ and ((v->>'productionYear'=pr.production_year::text and v->>'modelYear'=pr.model_year::text)
 or (v->>'modelYear' is null and v->>'productionYear' is null and v->>'locator' like 'price-heading:%'
  and jsonb_array_length(v->'rows')>0 and s.observed_at>now()-interval '7 days'
  and exists(select from public.qa_s28j_sources(public.qa_s28f_key(pr.brand)) approved where approved.id=s.id)
  and not exists(select from public.products alt where alt.is_active and alt.id<>pr.id and
    (alt.mmv_id=pr.mmv_id or (upper(alt.brand)=upper(pr.brand) and upper(alt.model)=upper(pr.model) and upper(alt.version)=upper(pr.version))))
  and not exists(select from public.catalog_mmv_model_years other where other.mmv_id=pr.mmv_id and other.status='ACTIVE'
    and other.model_year<>pr.model_year)
  and not exists(select from public.agent_fipe_model_year_candidates cand where cand.mmv_id=pr.mmv_id
    and cand.model_year<>pr.model_year and cand.decision in ('PENDING','DEFER'))
  and not exists(select from jsonb_array_elements(s.semantic_document->'vehicles') vv
    where upper(vv->>'model')=upper(pr.model) and upper(vv->>'version')=upper(pr.version) and vv->>'modelYear' is not null)))$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure);
begin
 if strpos(src,$old$  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric)$old$)=0 then raise exception 'DRIFT qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)';end if;
 src:=replace(src,$old$  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric)$old$,$new$  if panel#>>'{v,sheet}'='TRIM_COLUMN' then
    -- A retail heading is a supervised proposal. Never infer an effective start or a page MY.
    quote:=null;
    panel:=panel #- '{v,rows}';
    if panel#>>'{v,offer,amount}' ~ '^[1-9][0-9]{4,6}$'
     and panel#>>'{v,offer,terms}' ~ '^\*?Válido até [0-9]{2}/[0-9]{2}/[0-9]{4}( ou até esgotar o primeiro lote de [0-9]+ unidades, o que ocorrer primeiro)?\.$'
     and replace(substring(panel#>>'{v,excerpt}' from 'R\$ ([0-9]+\.[0-9]{3}) '),'.','')=panel#>>'{v,offer,amount}'
    then
     select jsonb_build_object('amount',(panel#>>'{v,offer,amount}')::numeric,'currencyCode','BRL',
       'priceType','msrp','startsOn',null,'endsOn',expiry,'commercialTerms',panel#>>'{v,offer,terms}',
       'sourceModelYear',null,'basis','ADVERTISED_TRIM_PRICE')
      into quote from (select to_date(substring(panel#>>'{v,offer,terms}' from '[0-9]{2}/[0-9]{2}/[0-9]{4}'),'DD/MM/YYYY') expiry) dates
      where expiry>=(now() at time zone 'America/Sao_Paulo')::date;
    end if;
  end if;
  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric)$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_record_price(public.products,jsonb,uuid,jsonb)'::regprocedure);
begin
 if strpos(src,$old$left(panel#>>'{v,excerpt}',210)||' … '||substring(panel#>>'{v,excerpt}' from 'válido de .{10} até .{10}')$old$)=0 then raise exception 'DRIFT qa_s28h_record_price(public.products,jsonb,uuid,jsonb)';end if;
 src:=replace(src,$old$left(panel#>>'{v,excerpt}',210)||' … '||substring(panel#>>'{v,excerpt}' from 'válido de .{10} até .{10}')$old$,$new$concat_ws(' … ',left(panel#>>'{v,excerpt}',210),substring(panel#>>'{v,excerpt}' from 'válido de .{10} até .{10}'))$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$ and not exists(select from public.products x where x.is_active$old$)=0 then raise exception 'DRIFT qa_s28h_hour(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$ and not exists(select from public.products x where x.is_active$old$,$new$ and not exists(select from public.agent_source_snapshots s where public.qa_s28f_key(s.brand)=b
    and s.observed_at>(previous->>'evaluatedAt')::timestamptz and s.http_status=200
    and exists(select from jsonb_array_elements(s.semantic_document->'vehicles') v where v ? 'rows'))
 and not exists(select from public.products x where x.is_active$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$and s.observed_at>(previous->>'evaluatedAt')::timestamptz and s.http_status=200$old$)=0 then raise exception 'DRIFT qa_s28h_hour(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$and s.observed_at>(previous->>'evaluatedAt')::timestamptz and s.http_status=200$old$,$new$and (previous->>'columnRevision' is distinct from '1' or s.observed_at>(previous->>'evaluatedAt')::timestamptz) and s.http_status=200$new$);
 if strpos(src,$old$report:=jsonb_build_object('schema','28I.2'$old$)=0 then raise exception 'DRIFT qa_s28h_hour(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$report:=jsonb_build_object('schema','28I.2'$old$,$new$report:=jsonb_build_object('columnRevision','1','schema','28I.2'$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_hour(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$    report:=jsonb_set(report,array['products',pr.id::text],result);$old$)=0 then raise exception 'DRIFT qa_s28h_hour(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$    report:=jsonb_set(report,array['products',pr.id::text],result);$old$,$new$    if result#>>'{SPEC_INTELLIGENCE,applied}' is not null then
     result:=jsonb_set(result,'{specRows}',to_jsonb((select count(*) from public.product_specs where product_id=pr.id)));
    end if;
    report:=jsonb_set(report,array['products',pr.id::text],result);$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28i_extract(jsonb)'::regprocedure);
begin
 if strpos(src,$old$ if tag is null then return query select * from public.qa_s28h_specs(body);return;end if;$old$)=0 then raise exception 'DRIFT qa_s28i_extract(jsonb)';end if;
 src:=replace(src,$old$ if tag is null then return query select * from public.qa_s28h_specs(body);return;end if;$old$,$new$ if tag='TRIM_COLUMN' then
  return query with cells as (
   select row_data->>0 label,row_data->>1 val,concat_ws(' | ',panel#>>'{v,version}',row_data->>0,row_data->>1) citation
   from jsonb_array_elements(panel#>'{v,rows}') row_data
  ), binary_map(label,keys) as (values
   ('ABS + EBD','SF_0018 SF_0019'),('ESP + TCS','SF_0022 SF_0017'),
   ('Airbag frontal do motorista e do passageiro','SF_0011'),('Airbags laterais dianteiros','SF_0012'),
   ('Airbags de cortina','SF_0015'),('Fixações ISOFIX','SF_0008'),
   ('Controle de subida (Hill-hold)','SF_0023'),('Controle de descida','SF_0024'),
   ('Auto Hold','SF_0030'),('Freio de estacionamento eletrônico (EPB)','SF_0029'),
   ('Direção com assistência elétrica','IN_0033'),('Limpadores com sensor de chuva','SF_0043'),
   ('Sensores de estacionamento traseiros','SF_0032'),('Alerta de saída de faixa (LDW)','AD_0013'),
   ('Frenagem automática de emergência (AEB)','AD_0004'),('Alerta de colisão frontal (FCW)','AD_0002'),
   ('Retrovisores com ajuste elétrico','EX_0027'),('Retrovisores com rebatimento elétrico','EX_0028'),
   ('Tampa do porta-malas com acionamento elétrico','EX_0041')
  ), dimensions as (
   select citation,regexp_match(val,'^([1-9]\.[0-9]{3}) × ([1-9]\.[0-9]{3}) × ([1-9]\.[0-9]{3}) mm$') sizes
   from cells where label='Comprimento × largura × altura'
  ), rules(label,k,u,pattern) as (values
   ('Distância entre-eixos','DM_0004','mm','^([1-9]\.[0-9]{3}) mm$'),
   ('Peso em ordem de marcha','DM_0008','kg','^([1-9]\.[0-9]{3}) kg$'),
   ('Porta-malas','DM_0007','L','^([1-9][0-9]{1,2}) L \(até [0-9.]+ L com banco rebatido\)$'),
   ('Porta-malas','DM_0006','L','^[0-9]+ L \(até ([1-9]\.[0-9]{3}) L com banco rebatido\)$'),
   ('Aceleração de 0 a 100 km/h','PW_0037','s','^([0-9]{1,2}(?:,[0-9]+)?) s$'),
   ('Capacidade da bateria','PW_0028','kWh','^([0-9]{1,3}(?:,[0-9]+)?) kWh$'),
   ('Potência máxima de recarga CC','PW_0030','kW','^([0-9]{1,3}(?:,[0-9]+)?) kW$'),
   ('Potência de recarga CA','PW_0029','kW','^([0-9]{1,3}(?:,[0-9]+)?) kW$'),
   ('Autonomia no PBEV (INMETRO)','OW_0007','km','^([1-9][0-9]{1,3}) km$')
  ), hits as (
   select item k,null::text u,val='Sim' yes,null::numeric num,citation
    from cells join binary_map using(label) cross join lateral unnest(string_to_array(keys,' ')) item
    where val in ('Sim','Não disponível') and (val='Sim' or keys not like '% %')
   union all select k,u,null,replace(replace((regexp_match(val,pattern))[1],'.',''),',','.')::numeric,citation
    from cells join rules using(label) where val ~ pattern
   union all select 'DM_000'||i,'mm',null,replace(sizes[i],'.','')::numeric,citation
    from dimensions cross join generate_series(1,3) i where sizes is not null
  )
  select k,bool_and(yes),max(num),min(citation),count(distinct yes)>1 or count(distinct num)>1
   from hits join public.specs sp on sp.code=k and sp.is_active
   where (u is null and sp.type='binary') or (num>0 and sp.unit=u and sp.type='numeric')
   group by k;
  return;
 end if;
 if tag is null then return query select * from public.qa_s28h_specs(body);return;end if;$new$);
 execute src;
end $patch$;
