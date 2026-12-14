-- Nine targeted official consultations. Only the observations below may authorize reuse.
-- The FIPE amount corroborates the valuation. It is never a public list price.
create or replace function public.qa_s28f_official() returns setof jsonb
language sql immutable set search_path='' as $$
 select value from jsonb_array_elements($receipts$[
{"product":1075,"mmv":"b285dee5-244a-491f-a330-95eb67f0ced7","model":"Tera","version":"Comfort 1.0 TGDI AT","trim":"Tera Comfort","year":2026,"production":2026,"engine":"170 TSI","cv":116,"gears":6,"litres":1,"fuel":"Flex","amountBRL":113726,"finding":"156c0780-5501-41e5-880e-81c7e7f57559","candidate":"9ec299bb-72e4-4b51-aaa5-15d80e36464b","fingerprint":"2004de97914ad2dc8231c60fac338d16","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005555-7","brand":"VW - VolksWagen","label":"Tera Comfort 1.0 170 TSI Flex 12V 5p Aut","my":"2026 Flex","amount":"R$ 113.726,00","captured":"2026-12-14T18:49:30.869Z","sha256":"4153ca6e36bdc9bcdc1faba7cce8ba4924b2e6bd31fa813e7def7e73f6f9ccaa"},
{"product":1076,"mmv":"b5d139dd-a7f7-4441-b957-fcd22eb28d37","model":"Tera","version":"High 1.0 TGDI AT","trim":"Tera High","year":2026,"production":2026,"engine":"170 TSI","cv":116,"gears":6,"litres":1,"fuel":"Flex","amountBRL":124644,"finding":"b0e1e05b-f9ec-4db4-a445-b53ebcac49dc","candidate":"f86947cb-74db-490e-9a39-93e5e6017456","fingerprint":"bbab2b2b74d8edf66dc4142a45baf857","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005556-5","brand":"VW - VolksWagen","label":"Tera High 1.0 170 TSI Flex 12V 5p Aut","my":"2026 Flex","amount":"R$ 124.644,00","captured":"2026-12-14T18:49:35.809Z","sha256":"ecab9eee6c6d1b9df0c683b4309dafa0de8534f945b34113f51682fbe4688b9d"},
{"product":1082,"mmv":"4673b3d8-f02c-4619-8d26-86506ff6dd52","model":"Taos","version":"Comfortline 1.4 TGDI AT","trim":"Comfortline 250 TSI","year":2026,"production":2026,"engine":"250 TSI","cv":150,"gears":8,"litres":1.4,"fuel":"Flex","amountBRL":168395,"finding":"7949fced-8a95-41dc-8c48-cde61d7c7c35","candidate":"538199b3-a913-46d2-aa76-d5334fb48f68","fingerprint":"fc4a95e54b77ecc37e6dc05dcd72e537","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005527-1","brand":"VW - VolksWagen","label":"TAOS Comfortline 1.4 250 TSI Flex Aut.","my":"2026 Flex","amount":"R$ 168.395,00","captured":"2026-12-14T18:49:40.734Z","sha256":"3431928767208594477328cc4ad194c729a141541298e92d5f721d6a40e09727"},
{"product":1083,"mmv":"6f9e03c2-fe30-4421-85b1-500c7b710624","model":"Taos","version":"Highline 1.4 TGDI AT","trim":"Highline 250 TSI","year":2026,"production":2026,"engine":"250 TSI","cv":150,"gears":8,"litres":1.4,"fuel":"Flex","amountBRL":180216,"finding":"1405f876-8318-4a37-8d29-eaf6ae288643","candidate":"d94f3fbf-c183-473e-a681-982bb3f79d1a","fingerprint":"e25268345f147a5b2b667eb1b962fac7","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005528-0","brand":"VW - VolksWagen","label":"TAOS Highline 1.4 250 TSI Flex Aut.","my":"2026 Flex","amount":"R$ 180.216,00","captured":"2026-12-14T18:49:45.629Z","sha256":"7dfae9172a93452da074141e590bea3cf870a2b9a39534ec6f01741a77a8a297"},
{"product":1143,"mmv":"85a70ae9-8a14-438c-aa9e-3d0e39d21f52","model":"Tiguan","version":"R-Line 2.0 TGDI AT","trim":"R-Line 350 TSI","year":2026,"production":2026,"engine":"350 TSI","cv":272,"gears":8,"litres":2,"fuel":"Gasolina","amountBRL":281525,"finding":"735a67c6-fdbd-4c02-813f-d6237bc7f9a7","candidate":"1e0f8d91-8cf0-4f3f-adf9-0077491cf25e","fingerprint":"afa4260dbc9c893d388b0c438df81c18","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005558-1","brand":"VW - VolksWagen","label":"TIGUAN R-Line 2.0 350 TSI 4Motion Aut.","my":"2026 Gasolina","amount":"R$ 281.525,00","captured":"2026-12-14T18:49:50.566Z","sha256":"817ca727ddec17d7d5007bf12b085101f532fd9da139f3bbeaa49436ee7e60e3"},
{"product":1220,"mmv":"eb4d8989-b144-47d7-88e6-1a22333becf1","model":"Nivus","version":"Sense 1.0 TGDI AT","trim":"Sense 200 TSI","year":2027,"production":2026,"engine":"200 TSI","cv":128,"gears":6,"litres":1,"fuel":"Flex","amountBRL":107274,"finding":"eba8cea6-62a1-4fae-9cf3-eaa4d5bcebe8","candidate":"8e5adbfb-014b-4632-9162-469882e18217","fingerprint":"765f91a9ba9345e5c40ad479fa9738d4","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005548-4","brand":"VW - VolksWagen","label":"Nivus Sense 1.0 200 TSI Flex Aut.","my":"2027 Flex","amount":"R$ 107.274,00","captured":"2026-12-14T18:49:55.562Z","sha256":"6afc74cc54620c2219422cd43ec48f58a65e0d311939870e8de5f730ec7d4478"},
{"product":1221,"mmv":"ff0bfca0-6b52-4cdd-a170-d91858712db8","model":"Nivus","version":"Comfortline 1.0 TGDI AT","trim":"Comfortline 200 TSI","year":2027,"production":2026,"engine":"200 TSI","cv":128,"gears":6,"litres":1,"fuel":"Flex","amountBRL":137113,"finding":"44155969-8383-4fbc-afe9-7024865ccf22","candidate":"29a037db-af25-48a4-84ba-f16a2a23aa59","fingerprint":"a97fb7053f8b30535aaa44b7ece98fe8","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005525-5","brand":"VW - VolksWagen","label":"Nivus Comfortline 1.0 200 TSI Flex Aut.","my":"2027 Flex","amount":"R$ 137.113,00","captured":"2026-12-14T18:50:00.487Z","sha256":"211d5f3d24e6ab2aa025851d07118dac3fd8f916f3dfaec4c4084f1c8fff0c1e"},
{"product":1222,"mmv":"a3a9d55c-01f7-4ae4-826c-6f56c7d4804c","model":"Nivus","version":"Highline 1.0 TGDI AT","trim":"Highline 200 TSI","year":2027,"production":2026,"engine":"200 TSI","cv":128,"gears":6,"litres":1,"fuel":"Flex","amountBRL":138881,"finding":"71c96a03-f2a4-4749-b903-888707ca092f","candidate":"c074e20d-2faa-4901-a8dd-8ae371d08c73","fingerprint":"597f3adb9351cd121eee7fb4e6078cc8","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005526-3","brand":"VW - VolksWagen","label":"Nivus Highline 1.0 200 TSI Flex Aut.","my":"2027 Flex","amount":"R$ 138.881,00","captured":"2026-12-14T18:50:05.396Z","sha256":"f8c961ad01ee6ded06910a770543f9921a00a5231bbbe585c5853e467be1675e"},
{"product":1223,"mmv":"fbd6edd9-7f59-4549-a1eb-b1edab623b33","model":"Nivus","version":"GTS 1.4 TGDI AT","trim":"GTS 250 TSI","year":2027,"production":2026,"engine":"250 TSI","cv":150,"gears":6,"litres":1.4,"fuel":"Flex","amountBRL":159759,"finding":"7c9460db-5f8a-47b5-89b7-1c6412a4f45e","candidate":"340f2900-8eb0-4a4a-86d3-4435a72b87af","fingerprint":"c68f97fb55343725c4333324a61c47ac","source":"https://veiculos.fipe.org.br/","reference":"dezembro de 2026","code":"005553-0","brand":"VW - VolksWagen","label":"Nivus GTS 1.4 250 TSI Flex Aut.","my":"2027 Flex","amount":"R$ 159.759,00","captured":"2026-12-14T18:50:10.315Z","sha256":"b5dda35466dafb14508052753b01490cfb600c1e0a191b868d5533c4780f6946"}
 ]$receipts$::jsonb)
$$;
revoke all on function public.qa_s28f_official() from public,anon,authenticated;

-- A confirmation in this pilot only stages the year observed for this one MMV.
-- Other paths retain their original staging logic.
CREATE OR REPLACE FUNCTION public.agent_fipe_on_confirmed_mapping()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
 IF NEW.status = 'CONFIRMED' AND (TG_OP='INSERT' OR OLD.status IS DISTINCT FROM 'CONFIRMED') THEN
   IF NEW.source_kind='FIPE' AND EXISTS (
     select from public.qa_s28f_official() o where o->>'mmv'=new.mmv_id::text
      and o->>'code'=new.fipe_code and o->>'finding'=new.source_finding_id::text
      and o->>'year'=new.model_year_hint::text and o->>'source'=new.source_url
   ) THEN
     insert into public.agent_fipe_model_year_candidates(mmv_id,fipe_code,model_year,reference_year,reference_month,source_url,valuation_brl)
       select new.mmv_id,new.fipe_code,new.model_year_hint,2026,12,new.source_url,(o->>'amountBRL')::numeric
       from public.qa_s28f_official() o where o->>'mmv'=new.mmv_id::text
       and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=new.mmv_id and y.model_year=new.model_year_hint)
       on conflict(mmv_id,model_year) do nothing;
   ELSE
     PERFORM public.s26_stage_fipe_model_years();
   END IF;
 END IF;
 RETURN NEW;
END $function$;


-- A rejected competing code is terminal only when the same MMV has a different confirmed code.
do $patch$
declare src text; anchor text;
begin
 src:=pg_get_functiondef('public.qa_s28b_fipe_proposal(uuid)'::regprocedure);
 anchor:='case when c.id is not null then c.status<>''APPROVED''';
 if strpos(src,anchor)=0 then raise exception 'FIPE_PROPOSAL_DRIFT';end if;
 execute replace(src,anchor,$code$case when c.status='REJECTED' and c.scope_key='s28f:variant-conflict:'||f.id::text
     and f.finding_type='FIPE_MAPPING_CANDIDATE' and m.brand='Volkswagen'
     and exists(select from public.agent_fipe_mapping_candidates alt
       join public.catalog_mmv_fipe_mappings current_map on current_map.mmv_id=alt.mmv_id
       where alt.id::text=f.subject->>'candidateId' and alt.decision='REJECT' and alt.mmv_id=m.id
       and current_map.status='CONFIRMED' and current_map.fipe_code<>alt.fipe_code) then false
     when c.id is not null then c.status<>'APPROVED'$code$);
 src:=pg_get_functiondef('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure);
 anchor:='c.scope_key=''s28d:fipe-reconciled:''||uf.id::text';
 if strpos(src,anchor)=0 then raise exception 'STAGE_PROPOSAL_DRIFT';end if;
 execute replace(src,anchor,$code$c.scope_key in ('s28d:fipe-reconciled:'||uf.id::text,'s28f:variant-conflict:'||uf.id::text)$code$);
end $patch$;

-- Validate the exact active product, manufacturer evidence, FIPE consultation and independent valuation.
create or replace function public.qa_s28f_target(stage text,mid uuid) returns jsonb
language plpgsql stable set search_path='' as $$
declare o jsonb; pid bigint; ev jsonb; yr int; code text; node text; proof jsonb;
begin
 select value into o from public.qa_s28f_official() value where value->>'mmv'=mid::text;
 if o is null then return null;end if;
 pid:=(o->>'product')::bigint;yr:=(o->>'year')::int;code:=o->>'code';node:='fipe-candidate:'||(o->>'candidate');
 select jsonb_build_object('official',o,'productCreated',p.created_at,'sourceFinding',m.source_finding_id,
    'valuation',h.id,'sourceEvidence',v->'sources') into ev
 from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
 join public.qa_s28f_candidates() v on v->>'id'=p.id::text and v->>'identity'=m.identity_key and v->>'finding'=m.source_finding_id::text
 join public.agent_fipe_mapping_candidates c on c.mmv_id=m.id and c.id::text=o->>'candidate'
 join public.agent_findings f on f.id::text=o->>'finding' and f.fingerprint=o->>'fingerprint'
 join public.agent_fipe_valuation_history h on h.fipe_code=c.fipe_code and h.model_year=p.model_year
 where m.id=mid and p.id=pid and p.is_active and m.market='BR' and m.status='ACTIVE' and m.brand='Volkswagen'
  and m.model=o->>'model' and m.official_version_label=o->>'trim' and p.version=o->>'version'
  and m.powertrain_label=o->>'engine' and m.engine_displacement=(o->>'litres')::numeric and m.body_style='SUV'
  and p.model_year=yr and p.production_year=(o->>'production')::int and c.fipe_code=code
  and c.fipe_model_label=o->>'label' and h.fipe_model_label=c.fipe_model_label and h.source_provider='parallelum-v2'
  and h.reference_year=2026 and h.reference_month=12 and h.valuation_brl=(o->>'amountBRL')::numeric
  and h.raw_payload->>'fuel'=o->>'fuel' and o->>'my'=yr::text||' '||(o->>'fuel')
  and f.subject->>'mmvId'=mid::text and f.subject->>'candidateId'=c.id::text and f.proposal->>'fipeCode'=code
  and f.finding_type='FIPE_MAPPING_CANDIDATE'
  and not exists(select from public.agent_reviews ar where ar.finding_id=f.id)
  and not exists(select from public.agent_fipe_mapping_candidates z where z.mmv_id=mid and z.id<>c.id and z.decision<>'REJECT')
  and not exists(select from public.catalog_mmv_fipe_mappings z where (z.mmv_id=mid or z.fipe_code=code)
    and (z.mmv_id<>mid or z.fipe_code<>code or z.status<>'CONFIRMED'))
  and not exists(select from public.product_fipe_map z where z.product_id=pid and z.codigo_fipe is distinct from code)
  and (select count(distinct e.code)=6 from public.product_specs s join public.specs e on e.id=s.equipment_id
    where s.product_id=pid and e.is_active and case e.code
     when 'PW_0005' then s.value=m.engine_displacement when 'PW_0011' then s.value=(o->>'cv')::numeric
     when 'PW_0020' then s.value=(o->>'gears')::int when 'PW_1045' then s.is_present
     when 'OW_0002' then s.value>0 when 'OW_0003' then s.value>0 else false end)
  and (select count(distinct e.code) from public.product_specs s join public.specs e on e.id=s.equipment_id
    where s.product_id=pid and e.code in ('OW_0004','OW_0005') and s.value>0)=case o->>'fuel' when 'Flex' then 2 when 'Gasolina' then 0 end
  and not exists(select from public.product_specs s join public.specs e on e.id=s.equipment_id
    where s.product_id=pid and s.is_present and e.code like 'PW_FUEL_%' and e.code<>case o->>'fuel' when 'Flex' then 'PW_FUEL_003' else 'PW_FUEL_001' end);
 if ev is null then return null;end if;
 if stage='FIPE_DISCOVERY' then
  if exists(select from public.agent_fipe_mapping_candidates where id::text=o->>'candidate' and decision='PENDING'
    and reviewed_by is null and reviewed_at is null)
    and exists(select from public.agent_dependency_nodes where node_key=node and state='READY')
    and not exists(select from public.agent_review_cases where source_kind='AGENT_PLATFORM' and source_ref=o->>'finding')
    and not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=mid)
    and not exists(select from public.agent_fipe_model_year_candidates where mmv_id=mid and model_year=yr)
  then return ev;end if;
  return null;
 end if;
 if not exists(select from public.catalog_mmv_fipe_mappings m where m.mmv_id=mid and m.fipe_code=code
    and m.status='CONFIRMED' and m.source_kind='FIPE' and m.model_year_hint=yr and m.source_finding_id::text=o->>'finding')
   or (public.qa_s28b_fipe_proposal(mid)->>'reviewBlocked') is distinct from 'false' then return null;end if;
 if stage='PRODUCT_YEAR' then
   if exists(select from public.catalog_mmv_model_years y where y.mmv_id=mid and y.model_year=yr)
    or not exists(select from public.agent_dependency_nodes where node_key='my:mmv:'||mid and state='READY') then return null;end if;
   select to_jsonb(c.id) into proof from public.agent_fipe_model_year_candidates c where c.mmv_id=mid and c.model_year=yr
    and c.fipe_code=code and c.decision='PENDING' and c.reviewed_by is null and c.source_url=o->>'source'
    and c.valuation_brl=(o->>'amountBRL')::numeric;
 else
   if not exists(select from public.catalog_mmv_model_years y where y.mmv_id=mid and y.model_year=yr
       and y.production_year=(o->>'production')::int and y.status='ACTIVE') then return null;end if;
   if stage='SPEC_INTELLIGENCE' then
    select jsonb_build_object('count',count(*),'hash',md5(string_agg(s::text,'' order by s.id)))
    into proof from public.product_specs s join public.specs e on e.id=s.equipment_id where s.product_id=pid
    having count(*)>0 and count(*)=count(distinct s.equipment_id) and bool_and(e.is_active and (s.value is not null or s.is_present is not null));
   elsif stage='PRICE_INTELLIGENCE' then
    select jsonb_build_object('id',vp.id,'BRL',vp.amount,'from',vp.starts_on,'source',pr.source_type)
     into proof from public.vw_current_product_public_prices vp join public.product_public_prices pr on pr.id=vp.id
     where vp.product_id=pid and pr.currency_code='BRL' and pr.status='published' and pr.price_type='msrp'
       and vp.amount>0 and (select count(*) from public.vw_current_product_public_prices z where z.product_id=pid)=1;
   end if;
 end if;
 if proof is not null then return ev||jsonb_build_object('receipt',proof);end if;
 return null;
end $$;
revoke all on function public.qa_s28f_target(text,uuid) from public,anon,authenticated;


create or replace function public.qa_s28f_scoped_input(stage text,mid uuid) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('provider','vw-catalog-evidence','mmvId',mid,
  'productId',e#>'{official,product}','modelYear',e#>'{official,year}',
  's28Planner',jsonb_build_object('origin','S28F_CATALOG','priority','P2','maximumProviderCalls',0,'maximumUsd',0,
   'scopeKey',encode(sha256(convert_to('BR:VOLKSWAGEN:'||stage||':'||e::text,'UTF8')),'hex')))
 from (select public.qa_s28f_target(stage,mid) e) s where e is not null
$$;
revoke all on function public.qa_s28f_scoped_input(text,uuid) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION public.qa_s28f_allowed(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(j.market='BR' and j.brand='Volkswagen' and p.mode='SUPERVISED' and not p.paused
   and p.global_slots=1 and p.brand_slots=1 and not public.qa_s28_fipe_batch_open(p)
   and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
   and j.job_type in ('FIPE_DISCOVERY','BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
   and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and public.qa_s28e_open(p,j)
   and exists(select from public.qa_budget_policy where singleton and not enabled)
   and not exists(select from public.agent_spend_reservations where job_id=j.id)
   and not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
   and j.input=case when j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY')
      then public.qa_s28f_input(j.job_type)
      else public.qa_s28f_scoped_input(j.job_type,(j.input->>'mmvId')::uuid) end,false)
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28f_plan(p qa_execution_policy_revisions)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare j public.agent_jobs; stage text; target uuid;
begin
 if p.mode<>'SUPERVISED' or p.paused or p.profiles#>>'{brandControls,VOLKSWAGEN,enabled}' is distinct from 'true'
    or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 foreach stage in array array['BRAND_CONNECTOR','MMV_DISCOVERY','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  if public.qa_s28_brand_policy_reason(p,'Volkswagen',stage,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  j.id:=gen_random_uuid();j.brand:='Volkswagen';j.job_type:=stage;j.market:='BR';j.status:='QUEUED';
  if not public.qa_s28e_open(p,j) then continue;end if;
  for target in
    select null::uuid where stage in ('BRAND_CONNECTOR','MMV_DISCOVERY')
    union all
    select (o->>'mmv')::uuid from public.qa_s28f_official() o
    where stage not in ('BRAND_CONNECTOR','MMV_DISCOVERY')
  loop
   j.input:=case when target is null then public.qa_s28f_input(stage)
     else public.qa_s28f_scoped_input(stage,target) end;
  if j.input is null or exists(select from public.agent_jobs old where old.job_type=stage
    and old.input#>>'{s28Planner,scopeKey}'=j.input#>>'{s28Planner,scopeKey}') then continue;end if;
  if public.qa_s28f_allowed(p,j) then
    insert into public.agent_jobs(id,brand,market,job_type,status,input,created_by) values(j.id,j.brand,j.market,stage,j.status,j.input,p.actor_id);
    return;
  end if;
  end loop;
 end loop;
end $function$;


CREATE OR REPLACE FUNCTION public.qa_s28f_execute(p_job uuid, p_claimed timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j public.agent_jobs; p public.qa_execution_policy_revisions; e jsonb; item jsonb;
 rid uuid:=gen_random_uuid(); mid uuid; result jsonb:='[]'; pid bigint; o jsonb; fid uuid; cid uuid; node text; method text; applied uuid;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed
  and input->>'provider'='vw-catalog-evidence' for update;
 if public.qa_s28f_allowed(p,j) is not true then raise exception 'STALE_VW_EVIDENCE';end if;
 if j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY') then
 e:=public.qa_s28f_evidence(j.job_type);
 for item in select value from jsonb_array_elements(e->'items') loop
  pid:=(item->>'id')::bigint;
  if j.job_type='MMV_DISCOVERY' then
   perform 1 from public.products where id=pid and is_active and model=item->>'model' and version=item->>'version'
    and model_year=(item->>'model_year')::int and mmv_id is null for update;
   if not found then continue;end if;
   if exists(select from public.catalog_mmvs where market='BR' and public.qa_s28f_key(brand)='VOLKSWAGEN'
      and lower(model)=lower(item->>'model') and lower(official_version_label)=lower(item->>'label')) then continue;end if;
   insert into public.catalog_mmvs(market,identity_key,brand,model,official_version_label,body_style,powertrain_label,
    propulsion,engine_displacement,status,visibility,source_finding_id,last_confirmed_finding_id,created_by)
   values('BR',item->>'identity','Volkswagen',item->>'model',item->>'label','SUV',item->>'tsi','ICE',
    (item->>'litres')::numeric,'ACTIVE','PRIVATE',(item->>'finding')::uuid,(item->>'finding')::uuid,j.created_by)
   on conflict(market,identity_key) do nothing returning id into mid;
   if mid is null then continue;end if;
   update public.products set mmv_id=mid where id=pid and mmv_id is null;
   if not found then raise exception 'VW_LINK_CONFLICT';end if;
  end if;
  result:=result||jsonb_build_array(jsonb_build_object('productId',pid,'mmvId',mid));
 end loop;
  method:='DETERMINISTIC_CATALOG_REUSE';
 else
  mid:=(j.input->>'mmvId')::uuid;
  pid:=(j.input->>'productId')::bigint;
  perform 1 from public.products where id=pid and mmv_id=mid and is_active for share;
  if not found then raise exception 'VW_PRODUCT_CHANGED';end if;
  perform 1 from public.catalog_mmvs where id=mid for update;
  perform 1 from public.agent_fipe_mapping_candidates where mmv_id=mid for update;
  if public.qa_s28f_allowed(p,j) is not true then raise exception 'VW_SCOPE_CHANGED';end if;
  e:=public.qa_s28f_target(j.job_type,mid);
  o:=e->'official'; fid:=(o->>'finding')::uuid; cid:=(o->>'candidate')::uuid;
  if j.job_type='FIPE_DISCOVERY' then
   method:='OFFICIAL_FIPE_EXACT_MATCH';
   node:='fipe-candidate:'||cid;
   perform 1 from public.agent_findings where id=fid for update;
   if public.agent_dependency_recalculate(node)<>'READY' then raise exception 'FIPE_DEPENDENCY_NOT_READY';end if;
   insert into public.catalog_mmv_fipe_mappings(mmv_id,fipe_code,fipe_model_label,model_year_hint,
    reference_period,source_kind,source_url,confidence,status,source_finding_id,confirmed_at)
    values(mid,o->>'code',o->>'label',(o->>'year')::int,'2026-12','FIPE',o->>'source',1,'CONFIRMED',fid,now())
    returning id into applied;
   update public.agent_fipe_mapping_candidates set decision='ACCEPT',reviewed_at=now()
    where id=cid and decision='PENDING' and reviewed_by is null;
   if not found then raise exception 'STALE_CANDIDATE';end if;
   insert into public.agent_review_cases(scope_key,case_kind,source_kind,source_ref,source_snapshot_fingerprint,source_observed_at,status)
    select 's28f:official-fipe:'||id,'MMV_AMBIGUOUS','AGENT_PLATFORM',id::text,fingerprint,created_at,'APPROVED'
    from public.agent_findings where id=fid and fingerprint=o->>'fingerprint';
   if not found then raise exception 'FIPE_EVIDENCE_CHANGED';end if;
   update public.agent_dependency_nodes set state='APPLIED',revision=revision+1,updated_at=now() where node_key=node;
   insert into public.agent_dependency_nodes(node_key,entity_kind,entity_ref,state)
     values('my:mmv:'||mid,'MODEL_YEAR',mid::text,'BLOCKED') on conflict(node_key) do nothing;
   insert into public.agent_dependency_edges(predecessor_key,successor_key)
     values(node,'my:mmv:'||mid) on conflict do nothing;
   if public.agent_dependency_recalculate('my:mmv:'||mid)='READY' then
    insert into public.agent_dependency_events(event_key,node_key,event_type,payload)
     values('my-ready:fipe:'||cid,'my:mmv:'||mid,'DEPENDENCY_READY',
      jsonb_build_object('mmvId',mid,'fipeCode',o->>'code','source',method));
   end if;
  elsif j.job_type='PRODUCT_YEAR' then
   method:='OFFICIAL_FIPE_AND_EXISTING_PRODUCT';
   node:='my:mmv:'||mid;
   if public.agent_dependency_recalculate(node)<>'READY' then raise exception 'MY_DEPENDENCY_NOT_READY';end if;
   insert into public.catalog_mmv_model_years(mmv_id,production_year,model_year,status,source_finding_id,last_confirmed_finding_id)
    values(mid,(o->>'production')::int,(o->>'year')::int,'ACTIVE',fid,fid) returning id into applied;
   update public.agent_fipe_model_year_candidates set decision='ACCEPT',reviewed_at=now()
    where id::text=e->>'receipt' and decision='PENDING' and reviewed_by is null;
   if not found then raise exception 'STALE_MY_CANDIDATE';end if;
   update public.agent_dependency_nodes set state='APPLIED',revision=revision+1,updated_at=now() where node_key=node;
  elsif j.job_type='PRICE_INTELLIGENCE' then method:='REUSED_PUBLISHED_MSRP';
  elsif j.job_type='SPEC_INTELLIGENCE' then method:='REUSED_ACTIVE_PRODUCT_SPECS';
  else raise exception 'VW_STAGE_INVALID';end if;
  if applied is not null then
   insert into public.agent_dependency_events(event_key,node_key,event_type,payload)
   values('s28f:applied:'||applied,node,'CANONICAL_APPLIED',jsonb_build_object('mmvId',mid,'method',method,
    'jobId',j.id,'runId',rid,'canonicalId',applied,'findingId',fid,'humanDecision',false,'proofHash',o->>'sha256'));
  end if;
  result:=jsonb_build_array(jsonb_build_object('productId',pid,'mmvId',mid,'modelYear',o->'year','canonicalId',applied,'receipt',e->'receipt'));
 end if;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,created_by)
 values(rid,j.job_type,'COMPLETED','BR',j.brand,'vw-catalog-evidence',method,'S28F-2',
  j.claimed_at,clock_timestamp(),jsonb_build_object('jobId',j.id,'evidence',e),
  jsonb_build_object('products',result,'aiCalls',0,'estimatedCostUsd',0,'humanDecision',false,
   'officialSources',case when o is not null then 1 else jsonb_array_length(e->'sources') end),j.created_by);
 perform public.complete_agent_job(j.id,rid);
 return rid;
end $function$;
