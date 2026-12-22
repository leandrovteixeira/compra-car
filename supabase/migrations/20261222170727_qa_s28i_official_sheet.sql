-- QA only. Join one current model panel to its active official specification sheet.
create or replace function public.qa_s28i_sheet(pr public.products,panel jsonb)
returns jsonb language sql stable set search_path='' as $$
 with target as (
 select case upper(pr.version) when 'EX' then 'N.855' when 'SX PRESTIGE' then 'N.861' end tag
 where upper(pr.brand)='KIA' and upper(pr.model)='NIRO' and pr.production_year=2026 and pr.model_year=2027
 ), latest as (
 select s.id,s.source_url,s.content_sha256,s.observed_at,s.http_status,s.semantic_document->>'text' body
 from public.agent_source_snapshots s where s.market='BR' and upper(s.brand)='KIA'
 and s.source_url='https://www.kia.com.br/niro/especificacoes'
 and exists(select from public.brand_connectors c join public.brand_connector_targets t on c.target_id=t.id
 cross join lateral jsonb_array_elements(c.source_entries) e
 where t.enabled and t.market='BR' and upper(t.brand)='KIA' and c.status='ACTIVE' and e->>'url'=s.source_url)
 order by s.observed_at desc,s.id desc limit 1)
 select (to_jsonb(l)-'body')||jsonb_build_object('v',jsonb_build_object('excerpt',body,'locator',tag||'.2627','sheet',tag))
 from latest l,target where http_status=200 and content_sha256 ~ '^[a-f0-9]{64}$'
 and position(' Código: '||tag||' ' in panel#>>'{v,excerpt}')>0
 and position('Itens de Série N.855 N.861 ' in body)>0 and body !~ 'Item N[.]861 N[.]855'
 and body like '% N.855.2627 % N.861.2627 %' and body not ilike '%Rio Limited%'
$$;
create or replace function public.qa_s28i_extract(panel jsonb)
returns table(code text,present boolean,amount numeric,proof text,contradictory boolean)
language plpgsql stable set search_path='' as $$
declare body text:=panel#>>'{v,excerpt}';tag text:=panel#>>'{v,sheet}';
begin
 if tag is null then return query select * from public.qa_s28h_specs(body);return;end if;
 if tag not in ('N.855','N.861') then return;end if;
 return query with labels(label,codes) as (values
   ('Abertura elétrica da tampa de combustível','CO_0051'),
   ('Bancos da segunda fileira bi-partidos 60/40','IN_0022'),
   ('Cobertura dobrável do porta malas','CO_0052'),
   ('Console central com descansa-braço, porta-objetos, porta-copos e saída de ar para o banco traseiro','IN_0054 IN_0056 CO_0041'),
   ('Direção com assistência elétrica (C-MDPS)','IN_0033'),
   ('Freio de estacionamento com acionamento eletrônico (EPB - Electronic Parking Brake)','SF_0029'),
   ('Iluminação no porta-malas e porta-luvas','IN_0052'),
   ('Pára-sóis dianteiros com espelho e iluminação','IN_0047'),
   ('Tampa do porta malas com acionamento elétrico e abertura programável (Smart Tailgate)','EX_0041'),
   ('Antena estilo "Shark"','EX_0040'),
   ('Espelhos retrovisores externos na cor do veículo com regulagem e rebatimento elétricos e repetidores das setas integrados em LED','EX_0019 EX_0027 EX_0028'),
   ('Faróis de neblina em LED','EX_0018'),
   ('Lanternas traseiras em LED','EX_0022'),
   ('Limpador do parabrisa com acionamento intermitente por sensor de chuva','SF_0043'),
   ('Rack de teto com barras longitudinais','EX_0038'),
   ('Spoiler traseiro com brake light em LED','EX_0039'),
   ('Teto solar com acionamento elétrico','EX_0035'),
   ('Acendimento automático dos faróis','EX_0011'),
   ('Airbag de joelho para o motorista','SF_0016'),
   ('Airbags frontais duplos, laterais dianteiros e de cortina (2 fileiras de assentos)','SF_0011 SF_0012 SF_0015'),
   ('Alerta de fadiga do condutor incluindo partida do veículo à frente (DAW - Driver Attention Warning w/ Leading Vehicle Departure Alert)','AD_0010'),
   ('Alerta de ocupantes no banco traseiro','AD_0001'),
   ('Alerta de saída de faixa de rodagem (LDW - Lane Departure Warning)','AD_0013'),
   ('Assistente ativo de prevenção de colisão traseira em tráfego cruzado (RCCA - Rear Cross-traffic Collision-avoidance Assist)','AD_0008'),
   ('Assistente ativo para prevenção de colisão por ponto cego (BCA - Blind-spot Collision-avoidance Assist) incluindo saídas paralelas','AD_0019'),
   ('Assistente de farol alto (HBA - High Beam Assist)','EX_0012'),
   ('Assistente de Parada Automática (Auto Hold)','SF_0030'),
   ('Assistente de partida em rampa ( HAC - Hill start Active Control)','SF_0023'),
   ('Botão "Start/Stop" para partida do motor por reconhecimento da chave inteligente','CO_0048'),
   ('Câmera de ré com guias dinâmicas de estacionamento (RVM - Rear View Monitor)','SF_0034'),
   ('Chave inteligente para comando das portas, tampa traseira, alarme, imobilizador eletrônico e funcionamento do motor - "Smart Key"','CO_0046 SF_0044 SF_0045'),
   ('Controle eletrônico de estabilidade (ESC - Electronic Stability Control)','SF_0022'),
   ('Controle eletrônico de tração (TCS - Traction Control System)','SF_0017'),
   ('Destravamento automático das portas em caso de colisão','SF_0037'),
   ('Espelho retrovisor interno eletrocrômico','IN_0049'),
   ('Freios a disco nas 4 rodas, sendo duplos ventilados na dianteira e sólidos na traseira, com ABS e EBD','SF_0025 SF_0026 SF_0027 SF_0018 SF_0019'),
   ('Piloto automático adaptativo (SCC - Smart Cruise Control) com assistente de congestionamentos','AD_0009 AD_0011'),
   ('Piloto automático convencional','CO_0032'),
   ('Seletor de modo de condução com comando no volante com 2 programas: Eco e Sport','CO_0004'),
   ('Sensores de estacionamento dianteiros (PDW - Park Distance Warning, Forward)','SF_0031'),
   ('Sensores de estacionamento traseiros (PDW - Park Distance Warning, Reverse)','SF_0032'),
   ('Sistema de fixação de cadeira infantil padrão Isofix no banco traseiro (2)','SF_0008'),
   ('Sistema de monitoramento individual de pressão dos pneus (TPMS - Tire Pressure Monitoring System)','SF_0042'),
   ('Tecnologia "Bluetooth" para pareamento simultâneo de dois aparelhos celulares, telefonia sem fio e transmissão de áudio','CO_0007'),
   ('Trocas de marcha ou do nível de regeneração da bateria por borboletas atrás do volante (Shift Paddles)','CO_0003')
 ), lines as (
 select regexp_replace(ln,'^.*Item N[.]855 N[.]861 ','') line
 from regexp_split_to_table(regexp_replace(split_part(split_part(body,'Itens de Série N.855 N.861 ',2),
 ' Ficha Técnica Lista ',1),' ([●-]) ([●-])($| )',' \1 \2~','g'),'~') ln
 ), marks as (
 select unnest(string_to_array(codes,' ')) k,line from labels join lines on left(line,-4)=label
 where right(line,4) ~ '^ [●-] [●-]$' and substring(right(line,3),case tag when 'N.855' then 1 else 3 end,1)='●'
 and (select count(*) from lines l where left(l.line,-4)=label)=1
 ), metrics(k,u,pattern,idx,divisor) as (values
   ('DM_0001','mm','Comprimento [(]mm[)] ([1-9][.][0-9]{3}) DIMENSÕES DO VEÍCULO',2,1),
   ('DM_0002','mm','Largura [(]mm[)] ([1-9][.][0-9]{3}) DIMENSÕES DO VEÍCULO',2,1),
   ('DM_0003','mm','Altura [(]mm[)] ([1-9][.][0-9]{3}) DIMENSÕES DO VEÍCULO',2,1),
   ('DM_0004','mm','Distância entre eixos [(]mm[)] ([1-9][.][0-9]{3}) DIMENSÕES DO VEÍCULO',2,1),
   ('DM_0008','kg','Pesos em ordem de marcha ([1-9][.][0-9]{3}|[1-9][0-9]{2}) PESOS',2,1),
   ('DM_0009','kg','Peso Bruto Total ([1-9][.][0-9]{3}|[1-9][0-9]{2}) PESOS',2,1),
   ('DM_0010','kg','Capacidade de Carga [(]kg[)] ([1-9][.][0-9]{3}|[1-9][0-9]{2}) PESOS',2,1),
   ('PW_0005','L','Cilindrada [(]cm³[)] ([1-9][0-9]{3}) MOTOR',2,1000),
   ('PW_0011','cv','Potência máxima [(]Gas[.][)] - [(]cv - rpm[)] ([1-9][0-9]{1,2}) - ([1-9][.][0-9]{3}) MOTOR',2,1),
   ('PW_0014','RPM','Potência máxima [(]Gas[.][)] - [(]cv - rpm[)] ([1-9][0-9]{1,2}) - ([1-9][.][0-9]{3}) MOTOR',3,1),
   ('PW_0032','cv','Potência Combinada [(]cv - rpm[)] ([1-9][0-9]{1,2}) - ([1-9][.][0-9]{3}) MOTOR',2,1)
 ), parsed as (
 select k,u,replace(m[idx],'.','')::numeric/divisor val,m[1] evidence,count(*) over(partition by k) n
 from metrics cross join lateral regexp_matches(body,'('||pattern||' '||replace(tag,'.','[.]')||'[.]2627) ','g') m
 )
 select k,true,null::numeric,line,false from marks
 union all select k,null::boolean,val,evidence,false from parsed join public.specs s on s.code=k and s.unit=u where n=1;
end $$;
revoke all on function public.qa_s28i_sheet(public.products,jsonb),public.qa_s28i_extract(jsonb) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.qa_s28h_record_specs(pr products, panel jsonb, rid uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare d uuid; obs uuid; x record; n int:=0; conflicts text[]:='{}'; applied text[]:='{}';
begin
 insert into public.agent_spec_documents(source_family_key,source_document_key,content_sha256,source_authority,
 source_url,source_captured_at,import_agent_run_id)
 values('MODEL_PAGE',panel->>'source_url',panel->>'content_sha256','MANUFACTURER',panel->>'source_url',
 (panel->>'observed_at')::timestamptz,rid) on conflict do nothing;
 select id into strict d from public.agent_spec_documents where source_document_key=panel->>'source_url'
   and content_sha256=panel->>'content_sha256';
 for x in select s.id,s.unit,s.type,h.* from public.qa_s28i_extract(panel) h
 join public.specs s on s.code=h.code and s.is_active where (s.type='numeric')=(h.amount is not null)
 order by s.id loop
  if x.contradictory or exists(select from public.product_specs ps where ps.product_id=pr.id and ps.equipment_id=x.id
    and (ps.is_present,ps.value) is distinct from (x.present,x.amount))
    or exists(select from public.agent_spec_observations o where o.product_id=pr.id and o.spec_id=x.id
      and (o.confirmation_status<>'CONFIRMED' or o.numeric_value is distinct from x.amount
       or o.availability is distinct from case x.present when true then 'STANDARD' when false then 'NOT_AVAILABLE' end))
  then conflicts:=array_append(conflicts,x.code); continue;end if;
  if exists(select from public.product_specs where product_id=pr.id and equipment_id=x.id) then continue;end if;
  insert into public.agent_spec_observations(product_id,model_year,spec_id,source_document_id,source_locator,
    raw_label,raw_value,availability,numeric_value,input_unit,observed_at,confirmation_status)
  values(pr.id,pr.model_year,x.id,d,panel#>>'{v,locator}',x.code,x.proof,
    case x.present when true then 'STANDARD' when false then 'NOT_AVAILABLE' end,x.amount,x.unit,
    (panel->>'observed_at')::timestamptz,'CONFIRMED') on conflict do nothing returning id into obs;
  if obs is null then
   select id into strict obs from public.agent_spec_observations where product_id=pr.id and model_year=pr.model_year
   and spec_id=x.id and source_document_id=d and source_locator=panel#>>'{v,locator}';
  end if;
  insert into public.agent_spec_selected_values(product_id,model_year,spec_id,observation_id,is_confirmed)
   values(pr.id,pr.model_year,x.id,obs,true) on conflict do nothing;
  insert into public.product_specs(product_id,equipment_id,value,is_present,input_unit)
   values(pr.id,x.id,x.amount,x.present,x.unit);
  n:=n+1;applied:=array_append(applied,x.code);
 end loop;
 perform public.qa_s28b_refresh_spec_coverage(pr.id::int,rid);
 return jsonb_build_object('state',case when cardinality(conflicts)>0 then 'CONTRADICTORY'
  when n>0 then 'PARTIAL' else 'NOT_FOUND' end,'applied',n,'codes',applied,'conflicts',conflicts,'completeVehicle',false);
end $function$;
CREATE OR REPLACE FUNCTION public.qa_s28h_gap(p qa_execution_policy_revisions, pr products, stage text, panel jsonb, previous jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare reason text; quote jsonb; k text; attempt int:=0; receipt jsonb; current_amount numeric;
 spec_count int; prior_review text; scope jsonb; covered boolean;
begin
 reason:=public.qa_s28_brand_policy_reason(p,pr.brand,stage,false);
 if reason is distinct from 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
 then return jsonb_build_object('state',reason);end if;
 if p.profiles#>>array['agentSchedules',stage,'autoRun'] is distinct from 'true'
 and not exists(select from public.qa_s28e_windows where agent=stage and brand=public.qa_s28f_key(pr.brand)
 and scanned_at is not null and now()<last_at+interval '1 hour')
 then return '{"state":"WAIT_SCHEDULE"}';end if;
 if not exists(select from public.catalog_mmvs m join public.catalog_mmv_model_years y on y.mmv_id=m.id
   where m.id=pr.mmv_id and m.status='ACTIVE' and m.market='BR' and public.qa_s28f_key(m.brand)=public.qa_s28f_key(pr.brand) and upper(m.model)=upper(pr.model)
   and nullif(btrim(m.official_version_label),'') is not null and y.model_year=pr.model_year
   and y.production_year is not distinct from pr.production_year and y.status='ACTIVE')
 then return '{"state":"IDENTITY_OR_MY_REQUIRED"}';end if;
 if not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=pr.mmv_id and status='CONFIRMED'
    and not public.qa_s28g_niro_variant_conflict(mmv_id,fipe_code))
 then return '{"state":"FIPE_REQUIRED"}';end if;
 if stage='PRICE_INTELLIGENCE' then
  select amount into current_amount from public.vw_current_product_public_prices where product_id=pr.id limit 1;
  quote:=public.qa_s28h_msrp(panel#>>'{v,excerpt}',(now() at time zone 'America/Sao_Paulo')::date);
  if current_amount>0 and (quote is null or current_amount=(quote->>'amount')::numeric)
   then return '{"state":"RESOLVED"}';end if;
  select max(r.created_at)::text into prior_review from public.agent_reviews r join public.agent_findings f
   on f.id=r.finding_id where f.subject->>'productId'=pr.id::text and f.finding_type in ('NEW_PRICE','PRICE_CHANGE');
 else
  select count(*) into spec_count from public.product_specs where product_id=pr.id;
  select exists(select from public.agent_spec_coverage c where c.product_id=pr.id and c.model_year=pr.model_year
    and c.status='CONFIRMED' and c.pending_count=0 and c.confirmed_count>0
    and c.status_reason='VERIFIED_RASTER_ALL_PAGE_REGIONS' and c.confirmed_count=spec_count) into covered;
  if covered and panel is null then return '{"state":"RESOLVED"}';end if;
 end if;
 if panel is not null and not exists(select from public.catalog_mmvs m where m.id=pr.mmv_id and
   upper(m.official_version_label)=upper(panel#>>'{v,version}')) then panel:=null;end if;
 if panel is null or (stage='PRICE_INTELLIGENCE' and quote is null) then
   return public.qa_s28h_fallback(p,pr,stage)||jsonb_build_object('specs',spec_count,'local','NO_UNIQUE_CURRENT_PANEL');
 end if;
 scope:=public.qa_s28b_fipe_proposal(pr.mmv_id);
 if scope->>'reviewBlocked' is distinct from 'false' then return '{"state":"IDENTITY_REVIEW"}';end if;
 if exists(select from public.agent_jobs a where a.status in ('QUEUED','RUNNING') and a.job_type=stage
  and (a.input->>'mmvId'=pr.mmv_id::text or a.input#>>'{s28Planner,target,productId}'=pr.id::text))
 then return '{"state":"WAIT_ACTIVE_JOB"}';end if;
 if stage='SPEC_INTELLIGENCE' and upper(pr.brand)='KIA' and upper(pr.model)='NIRO'
 and not exists(select from public.qa_s28h_specs(panel#>>'{v,excerpt}') h
 join public.specs s on s.code=h.code and s.is_active
 where h.contradictory or not exists(select from public.product_specs ps where ps.product_id=pr.id
 and ps.equipment_id=s.id and (ps.value,ps.is_present) is not distinct from (h.amount,h.present)))
 then panel:=coalesce(public.qa_s28i_sheet(pr,panel),panel);end if;
 k:=md5(jsonb_build_array(stage,pr.id,pr.mmv_id,pr.model_year,panel->'v',panel->'source_url',
    scope->'evidenceVersion',prior_review,current_amount,quote)::text);
 if stage='SPEC_INTELLIGENCE' and not exists(
   select from public.qa_s28i_extract(panel) h join public.specs s on s.code=h.code and s.is_active
   where not exists(select from public.product_specs ps where ps.product_id=pr.id and ps.equipment_id=s.id)
   or h.contradictory or exists(select from public.product_specs ps where ps.product_id=pr.id
    and ps.equipment_id=s.id and (ps.value,ps.is_present) is distinct from (h.amount,h.present)))
 then return jsonb_build_object('state',case when covered then 'RESOLVED' else 'AWAITING_SOURCE' end,
  'specs',spec_count,'reason','NO_ADDITIONAL_CONFIRMED_FIELDS');end if;

 select r.summary into receipt from public.agent_jobs j join public.agent_runs r on r.id=j.run_id
 where j.job_type=stage and j.status='COMPLETED' and j.input->>'provider'='official-panel'
 and j.input#>>'{s28Planner,evidenceVersion}'=k order by j.created_at desc limit 1;
 if found then
   if stage='PRICE_INTELLIGENCE' or receipt->>'state'='CONTRADICTORY' then
     return receipt||jsonb_build_object('key',k);
   end if;
   -- A canonical value was removed after a successful run. Evaluate the changed gap once.
   k:=md5(k||coalesce((select string_agg(ps.equipment_id::text,',' order by ps.equipment_id)
     from public.product_specs ps where ps.product_id=pr.id),''));
   if exists(select from public.agent_jobs where input->>'provider'='official-panel'
      and input#>>'{s28Planner,evidenceVersion}'=k and status='COMPLETED')
   then return '{"state":"AWAITING_SOURCE","reason":"ALREADY_ATTEMPTED"}';end if;
 end if;
 if previous->>'key'=k and previous->>'policy'=p.version::text then
   attempt:=coalesce((previous->>'attempt')::int,0);
   if attempt>=3 or (previous->>'retryAt')::timestamptz>now() then return previous; end if;
 end if;
 begin
  receipt:=public.qa_s28h_apply(p,pr,stage,panel,k,quote);
  return receipt||jsonb_build_object('key',k);
 exception when others then
  attempt:=attempt+1;
  return jsonb_build_object('state',case when attempt>=3 then 'WAIT_CHANGED_EVIDENCE' else 'BACKOFF' end,
   'key',k,'policy',p.version,'attempt',attempt,'sqlstate',sqlstate,'retryAt',now()+interval '1 hour'*(2^(attempt-1)));
 end;
end $function$;
CREATE OR REPLACE FUNCTION public.qa_s28h_hour(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b text; pr public.products; panel jsonb; stage text; previous jsonb; report jsonb;
 result jsonb; gaps jsonb; slot timestamptz:=date_trunc('hour',now()); anchor text;
begin
 if p.paused or p.mode not in ('SUPERVISED','AUTONOMOUS') or p.actor_id is null
 or public.qa_s28_fipe_batch_open(p) or p.profiles#>>'{priceBatch,status}'='OPEN'
 or not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0))
 or exists(select from public.agent_jobs where status='RUNNING')
 or exists(select from public.watcher_schedule_jobs where status='RUNNING')
 then return;end if;
 for b in select key from jsonb_each(p.profiles->'brandControls') where value->>'enabled'='true'
 order by key loop
  select agent,enrichment into anchor,previous from public.qa_s28e_windows where brand=b
   order by agent limit 1 for update;
  if not found then
    anchor:='BRAND_CONNECTOR';
    insert into public.qa_s28e_windows(agent,brand) values(anchor,b) on conflict do nothing;
  end if;
  if (previous->>'hour')::timestamptz>=slot and (b<>'KIA' or previous->>'schema'='28I') then continue;end if;
  begin
   select coalesce(jsonb_agg(jsonb_build_object('mmv',m.id,'stage',
    case when nullif(btrim(m.official_version_label),'') is null then 'MMV_DISCOVERY'
      when not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=m.id and status='CONFIRMED')
      then 'FIPE_DISCOVERY' when y.model_year is null then 'PRODUCT_YEAR'
      when prod.id is null then 'PRODUCT_REQUIRED' else 'RESOLVED' end,
    'year',y.model_year,'product',prod.id,'destination',public.qa_s28h_destination(p,m.id,y.model_year,prod.id)) order by m.id,y.model_year,prod.id),'[]') into gaps
   from public.catalog_mmvs m left join public.catalog_mmv_model_years y on y.mmv_id=m.id and y.status='ACTIVE'
   left join public.products prod on prod.mmv_id=m.id and prod.is_active and prod.model_year=y.model_year
   where m.market='BR' and m.status='ACTIVE' and public.qa_s28f_key(m.brand)=b;
   report:=jsonb_build_object('schema','28I','hour',slot,'evaluatedAt',clock_timestamp(),'revision',p.version,
    'chain',gaps,'openSources',(select count(*) from public.agent_source_change_events ev
     where public.qa_s28f_key(ev.brand)=b and ev.market='BR' and ev.consumed_by_job_id is null
     and ev.handoff_status not in ('BASELINE','DISCARDED','EQUIVALENT')),
    'products','{}'::jsonb);
   for pr in select * from public.products where is_active and public.qa_s28f_key(brand)=b order by id loop
    begin
     panel:=case when pr.mmv_id is not null then public.qa_s28h_panel(pr) end;
     result:=jsonb_build_object('mmv',pr.mmv_id,'year',pr.model_year,
      'identity',case when pr.mmv_id is null then 'MMV_DISCOVERY_REQUIRED' else 'LINKED' end,
      'specRows',(select count(*) from public.product_specs where product_id=pr.id),
      'currentPrice',exists(select from public.vw_current_product_public_prices where product_id=pr.id and amount>0));
     foreach stage in array array['SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
      begin
       result:=result||jsonb_build_object(stage,public.qa_s28h_gap(p,pr,stage,panel,
          previous#>array['products',pr.id::text,stage]));
      exception when others then result:=result||jsonb_build_object(stage,jsonb_build_object('state','PLAN_ERROR','sqlstate',sqlstate));
      end;
     end loop;
    exception when others then result:=jsonb_build_object('state','PANEL_ERROR','sqlstate',sqlstate);
    end;
    report:=jsonb_set(report,array['products',pr.id::text],result);
   end loop;
   update public.qa_s28e_windows set enrichment=report where brand=b and agent=anchor;
  exception when others then
   update public.qa_s28e_windows set enrichment=coalesce(previous,'{}')||
    jsonb_build_object('hour',slot,'state','BRAND_ERROR','sqlstate',sqlstate) where brand=b and agent=anchor;
  end;
 end loop;
end $function$;
