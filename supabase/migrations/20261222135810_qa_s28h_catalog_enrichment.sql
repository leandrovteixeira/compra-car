-- Staging. Use the existing windows for durable per-brand evaluation receipts.
alter table public.qa_s28e_windows add column enrichment jsonb;

-- Exact, positive version-panel statements only. Missing lines are not negative evidence.
create function public.qa_s28h_specs(body text)
returns table(code text, present boolean, amount numeric, proof text, contradictory boolean)
language sql immutable set search_path='' as $$
 with rules(key,pattern) as (values
 ('PW_0002','Sistema Híbrido HEV de alta tensão'),
 ('PW_0017','Transmissão automática com [0-9]+ velocidades e dupla embreagem \(DCT'),
 ('PW_0020','Transmissão automática com ([0-9]+) velocidades'),
 ('PW_0039','Transmissão automática com .*tração dianteira'),
 ('CO_0001','Comando do câmbio com seletor rotativo elétrico \(SBW'),
 ('CO_0035','Ar-condicionado digital automático'),
 ('CO_0036','Ar-condicionado digital automático .*Dual Zone'),
 ('CO_0039','Ar-condicionado .*com filtro antipólen'),
 ('CO_0040','Ar-condicionado .*com filtro antipólen e ionizador'),
 ('IN_0008','Banco do motorista com ajustes elétricos'),
 ('IN_0012','Banco do motorista com ajustes elétricos, incluindo ajuste lombar'),
 ('EX_0001','Rodas de liga leve'),
 ('EX_0002','Rodas de liga leve aro ([0-9]+)"'),
 ('EX_0003','Rodas de liga leve .*pneus ([0-9]{3})/[0-9]{2}R[0-9]{2}'),
 ('EX_0015','Luzes de condução diurna .*com assinatura em LED'),
 ('EX_0041','Tampa do porta malas com acionamento elétrico e abertura programável'),
 ('CO_0017','Painel digital de instrumentos .*tela LCD de ([0-9]+,[0-9]+)"'),
 ('CO_0019','Sistema Multimídia com tela LCD de ([0-9]+,[0-9]+)" sensível ao toque'),
 ('CO_0022','Sistema Multimídia .*conectividade USB e wireless para Apple CarPlay e Android Auto'),
 ('CO_0023','Sistema Multimídia .*conectividade USB e wireless para Apple CarPlay e Android Auto'),
 ('AD_0015','Assistente de centralização na faixa de rodagem \(LFA'),
 ('AD_0004','Assistente para prevenção de colisão frontal .*com frenagem de emergência'),
 ('AD_0019','Assistente ativo para prevenção de colisão por ponto cego \(BCA'),
 ('AD_0008','Assistente ativo de prevenção de colisão traseira em tráfego cruzado \(RCCA'),
 ('SF_0034','Câmera de ré com guias dinâmicas')
 ), lines as (
 select btrim(line) ln from unnest(string_to_array(split_part(body,'Preço Público Sugerido não vinculativo',1),'•')) line
 where line !~* '\m(opcional|opcionais|pacote|exceto|não incluído)\M'
 ), hits as (
 select key,ln,ln !~* '^sem ' yes,
   case when pattern like '%([%' then replace((regexp_match(ln,'^'||pattern,'i'))[1],',','.')::numeric end n
 from rules cross join lines where regexp_replace(ln,'^sem ','','i') ~* ('^'||pattern||'(\M|[[:space:]]|$)')
 )
 select key,case when max(n) is null then bool_and(yes) end,max(n),min(ln),
    count(distinct yes)>1 or count(distinct n)>1 or (not bool_and(yes) and bool_or(n is not null))
 from hits group by key
$$;

create function public.qa_s28h_msrp(body text, asof date)
returns jsonb language plpgsql immutable set search_path='' as $$
declare prices text[]; dates text[]; d1 date; d2 date; amount numeric;
begin
 -- Never substitute a bonus, paint surcharge, FIPE valuation or discounted price.
 if body !~* 'Preço Público Sugerido' or body ~* '(a partir de|financiamento|parcelas)' then return null; end if;
 select array_agg(m[1]) into prices from regexp_matches(body,
   '(?:De |Preço Público Sugerido )R\$ *([1-9][0-9]{0,2}(?:\.[0-9]{3})+,[0-9]{2})(?: Por R\$| Código:| Principais Características)','gi') m;
 dates:=regexp_match(body,'válido de ([0-9]{2}/[0-9]{2}/[0-9]{4}) até ([0-9]{2}/[0-9]{2}/[0-9]{4})','i');
 if cardinality(prices) is distinct from 1 or dates is null or regexp_count(body,'válido de ',1,'i')<>1 then return null;end if;
 d1:=to_date(dates[1],'DD/MM/YYYY'); d2:=to_date(dates[2],'DD/MM/YYYY');
 if asof between d1 and d2 then
   amount:=replace(replace(prices[1],'.',''),',','.')::numeric;
   return jsonb_build_object('amount',amount,'currencyCode','BRL','startsOn',d1,'endsOn',d2,'priceType','msrp');
 end if;
 return null;
exception when datetime_field_overflow or invalid_datetime_format then return null;
end $$;

-- Only the latest response from an active official source may identify a variant.
create function public.qa_s28h_panel(pr public.products)
returns jsonb language sql stable set search_path='' as $$
 with urls as (
 select distinct entry->>'url' url from public.brand_connector_targets t
 join public.brand_connectors c on c.target_id=t.id cross join lateral jsonb_array_elements(c.source_entries) entry
 where t.market='BR' and t.enabled and c.status='ACTIVE' and public.qa_s28f_key(t.brand)=public.qa_s28f_key(pr.brand)
 and entry->>'type'='MODEL_PAGE' and entry->>'url' like 'https://%'
 ), panels as (
 select s.id,s.source_url,s.content_sha256,s.observed_at,v
 from urls u cross join lateral (select * from public.agent_source_snapshots ss
  where ss.market='BR' and ss.source_url=u.url and public.qa_s28f_key(ss.brand)=public.qa_s28f_key(pr.brand)
  order by ss.observed_at desc,ss.id desc limit 1) s
 cross join lateral jsonb_array_elements(s.semantic_document->'vehicles') v
 where s.http_status=200 and s.content_sha256 ~ '^[a-f0-9]{64}$'
 and upper(v->>'model')=upper(pr.model) and upper(v->>'version')=upper(pr.version)
 and v->>'productionYear'=pr.production_year::text and v->>'modelYear'=pr.model_year::text
 and v->>'locator' is not null and length(v->>'excerpt')>0
 and position(upper(pr.version) in upper(split_part(v->>'excerpt',' Ano ',1)))>0
 and (v->>'excerpt' !~* 'Rio Limited' or pr.version ~* 'Rio Limited')
 )
 select case when count(*)=1 then (jsonb_agg(to_jsonb(panels))->0) end from panels
$$;

-- Keep original findings and human decisions. Attach corroboration to a matching open proposal.
create function public.qa_s28h_record_price(pr public.products, panel jsonb, rid uuid, quote jsonb)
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
 values(gen_random_uuid(),f.id,'MODEL_PAGE',panel->>'source_url',panel#>>'{v,excerpt}',fp,
 quote||jsonb_build_object('snapshot',panel->>'id','locator',panel#>>'{v,locator}','runId',rid),
 (panel->>'observed_at')::timestamptz) on conflict(finding_id,evidence_fingerprint) do nothing;
 return quote||jsonb_build_object('state','AWAITING_REVIEW','finding',f.id,'published',false);
end $$;

create function public.qa_s28h_record_specs(pr public.products, panel jsonb, rid uuid)
returns jsonb language plpgsql set search_path='' as $$
declare d uuid; obs uuid; x record; n int:=0; conflicts text[]:='{}'; applied text[]:='{}';
begin
 insert into public.agent_spec_documents(source_family_key,source_document_key,content_sha256,source_authority,
 source_url,source_captured_at,import_agent_run_id)
 values('MODEL_PAGE',panel->>'source_url',panel->>'content_sha256','MANUFACTURER',panel->>'source_url',
 (panel->>'observed_at')::timestamptz,rid) on conflict do nothing;
 select id into strict d from public.agent_spec_documents where source_document_key=panel->>'source_url'
   and content_sha256=panel->>'content_sha256';
 for x in select s.id,s.unit,s.type,h.* from public.qa_s28h_specs(panel#>>'{v,excerpt}') h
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
end $$;

-- The new path is local to the security-definer claim transaction. Never hand
-- this provider to an external executor or accept a user-supplied execution plan.
create or replace function public.qa_s28_job_start_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select case when j.input->>'provider'='official-panel' then coalesce(
   current_user=pg_get_userbyid((select proowner from pg_proc where oid='public.claim_next_agent_job()'::regprocedure))
   and j.market='BR' and j.job_type in ('SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
   and j.created_by=p.actor_id and j.input#>>'{s28Planner,policyRevision}'=p.version::text
   and j.input#>>'{s28Planner,maximumProviderCalls}'='0' and j.input#>>'{s28Planner,maximumUsd}'='0'
   and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and public.qa_s28e_open(p,j) and p.mode in ('SUPERVISED','AUTONOMOUS') and not p.paused
   and not public.qa_s28_fipe_batch_open(p) and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
   and not exists(select from public.agent_jobs where status='RUNNING')
   and not exists(select from public.watcher_schedule_jobs where status='RUNNING'),false)
 when j.input->>'provider'='semantic-evidence' then public.qa_s28g_job_allowed(p,j)
 else public.qa_s28g_previous_job_start_allowed(p,j) end
$$;

create function public.qa_s28h_apply(p public.qa_execution_policy_revisions, pr public.products,
 stage text, panel jsonb, k text, quote jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare j public.agent_jobs; rid uuid:=gen_random_uuid(); result jsonb;
begin
 perform 1 from public.qa_budget_policy where singleton for update nowait;
 if p.version is distinct from (select max(version) from public.qa_execution_policy_revisions)
 then raise exception 'STALE_POLICY';end if;
 perform 1 from public.products product where product.id=pr.id and product=pr for update nowait;
 if not found then raise exception 'STALE_PRODUCT'; end if;
 insert into public.agent_jobs(job_type,status,market,brand,input,created_by)
 values(stage,'QUEUED','BR',pr.brand,jsonb_build_object('provider','official-panel','productId',pr.id::text,
 'mmvId',pr.mmv_id,'modelYear',pr.model_year,'snapshotId',panel->>'id','s28Planner',jsonb_build_object(
 'origin','S28B_BRAND_PLANNER','reason','HOURLY_CATALOG_GAP','policyRevision',p.version,
 'evidenceVersion',k,'maximumProviderCalls',0,'maximumUsd',0,'target',jsonb_build_object(
 'mmvId',pr.mmv_id,'modelYear',pr.model_year,'productId',pr.id::text))),p.actor_id) returning * into j;
 update public.agent_jobs set status='RUNNING',claimed_at=now() where id=j.id;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,
 started_at,completed_at,input,summary,created_by)
 values(rid,stage,'COMPLETED','BR',pr.brand,'official-panel','OFFICIAL_VERSION_FEATURES','28H.1',
 now(),now(),j.input||jsonb_build_object('jobId',j.id),'{}',j.created_by);
 if stage='SPEC_INTELLIGENCE' then result:=public.qa_s28h_record_specs(pr,panel,rid);
 else result:=public.qa_s28h_record_price(pr,panel,rid,quote); end if;
 result:=result||jsonb_build_object('job',j.id,'run',rid,'source',panel->>'source_url',
   'snapshot',panel->>'id','locator',panel#>>'{v,locator}','aiCalls',0,'costUsd',0,'humanDecision',false);
 update public.agent_runs set summary=result where id=rid;
 perform public.complete_agent_job(j.id,rid);
 return result;
end $$;

create function public.qa_s28h_gap(p public.qa_execution_policy_revisions,pr public.products,stage text,
 panel jsonb,previous jsonb)
returns jsonb language plpgsql set search_path='' as $$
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
   where m.id=pr.mmv_id and m.status='ACTIVE' and m.market='BR' and m.brand=pr.brand and m.model=pr.model
   and upper(m.official_version_label)=upper(pr.version) and y.model_year=pr.model_year
   and y.production_year=pr.production_year and y.status='ACTIVE')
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
 if panel is null or (stage='PRICE_INTELLIGENCE' and quote is null) then
   return jsonb_build_object('state','AWAITING_SOURCE','specs',spec_count,'reason','NO_UNIQUE_CURRENT_PANEL');
 end if;
 scope:=public.qa_s28b_fipe_proposal(pr.mmv_id);
 if scope->>'reviewBlocked' is distinct from 'false' then return '{"state":"IDENTITY_REVIEW"}';end if;
 if exists(select from public.agent_jobs a where a.status in ('QUEUED','RUNNING') and a.job_type=stage
  and (a.input->>'mmvId'=pr.mmv_id::text or a.input#>>'{s28Planner,target,productId}'=pr.id::text))
 then return '{"state":"WAIT_ACTIVE_JOB"}';end if;
 k:=md5(jsonb_build_array(stage,pr.id,pr.mmv_id,pr.model_year,panel->'v',panel->'source_url',
    scope->'evidenceVersion',prior_review,current_amount,quote)::text);
 if stage='SPEC_INTELLIGENCE' and not exists(
   select from public.qa_s28h_specs(panel#>>'{v,excerpt}') h join public.specs s on s.code=h.code and s.is_active
   where not exists(select from public.product_specs ps where ps.product_id=pr.id and ps.equipment_id=s.id)
   or h.contradictory or exists(select from public.product_specs ps where ps.product_id=pr.id
    and ps.equipment_id=s.id and (ps.value,ps.is_present) is distinct from (h.amount,h.present)))
 then return jsonb_build_object('state',case when covered then 'RESOLVED' else 'AWAITING_SOURCE' end,
  'specs',spec_count,'reason','NO_ADDITIONAL_CONFIRMED_FIELDS');end if;
 if previous->>'key'=k then
   attempt:=coalesce((previous->>'attempt')::int,0);
   if attempt>=3 or (previous->>'retryAt')::timestamptz>now() then return previous; end if;
 end if;
 select r.summary into receipt from public.agent_jobs j join public.agent_runs r on r.id=j.run_id
 where j.job_type=stage and j.status='COMPLETED' and j.input->>'provider'='official-panel'
 and j.input#>>'{s28Planner,evidenceVersion}'=k order by j.created_at desc limit 1;
 if found then return receipt||jsonb_build_object('key',k);end if;
 begin
  receipt:=public.qa_s28h_apply(p,pr,stage,panel,k,quote);
  return receipt||jsonb_build_object('key',k);
 exception when others then
  attempt:=attempt+1;
  return jsonb_build_object('state',case when attempt>=3 then 'WAIT_CHANGED_EVIDENCE' else 'BACKOFF' end,
   'key',k,'attempt',attempt,'sqlstate',sqlstate,'retryAt',now()+interval '1 hour'*(2^(attempt-1)));
 end;
end $$;

-- The checkpoint is independent of source monitor timing and external content hashes.
create function public.qa_s28h_hour(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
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
  if not found or (previous->>'hour')::timestamptz>=slot then continue;end if;
  begin
   select coalesce(jsonb_agg(jsonb_build_object('mmv',m.id,'stage',
    case when nullif(btrim(m.official_version_label),'') is null then 'MMV_DISCOVERY'
      when not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=m.id and status='CONFIRMED')
      then 'FIPE_DISCOVERY' when y.model_year is null then 'PRODUCT_YEAR'
      when prod.id is null then 'PRODUCT' else 'RESOLVED' end,
    'year',y.model_year,'product',prod.id) order by m.id,y.model_year,prod.id),'[]') into gaps
   from public.catalog_mmvs m left join public.catalog_mmv_model_years y on y.mmv_id=m.id and y.status='ACTIVE'
   left join public.products prod on prod.mmv_id=m.id and prod.is_active and prod.model_year=y.model_year
   where m.market='BR' and m.status='ACTIVE' and public.qa_s28f_key(m.brand)=b;
   report:=jsonb_build_object('hour',slot,'evaluatedAt',clock_timestamp(),'revision',p.version,
    'chain',gaps,'openSources',(select count(*) from public.agent_source_change_events ev
     where public.qa_s28f_key(ev.brand)=b and ev.market='BR' and ev.consumed_by_job_id is null
     and ev.handoff_status not in ('BASELINE','DISCARDED','EQUIVALENT')),
    'products','{}'::jsonb);
   for pr in select * from public.products where is_active and public.qa_s28f_key(brand)=b order by id loop
    begin
     panel:=case when pr.mmv_id is not null then public.qa_s28h_panel(pr) end;
     result:=jsonb_build_object('mmv',pr.mmv_id,'year',pr.model_year);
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
end $$;

do $acl$
declare f regprocedure;
begin
 for f in select oid::regprocedure from pg_proc where pronamespace='public'::regnamespace and proname like 'qa\_s28h\_%'
 loop execute format('revoke all on function %s from public,anon,authenticated,service_role',f);end loop;
end $acl$;
