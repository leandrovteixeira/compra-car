-- BR only. Preserve source spelling in all historical rows.
create or replace function public.qa_s28f_key(b text) returns text
language sql immutable strict set search_path='' as $$
 select case upper(btrim(b)) when 'VW' then 'VOLKSWAGEN' else upper(btrim(b)) end
$$;

do $guard$
begin
 if not exists(select from public.brand_identities i join public.brand_aliases a on a.brand_identity_id=i.id
   where i.market='BR' and a.market='BR' and i.status='ACTIVE' and i.canonical_name='Volkswagen'
   and a.alias_key='vw' and a.status='CONFIRMED') then raise exception 'VW_ALIAS_NOT_CONFIRMED'; end if;
 if (select profiles#>'{brandControls,VW}' from public.qa_execution_policy_revisions order by version desc limit 1) is not null then
   raise exception 'VW_POLICY_CONFLICT';end if;
end $guard$;

CREATE OR REPLACE FUNCTION public.qa_s28_flight_brands()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with names as (
    select public.qa_s28f_key(brand) as key,case when public.qa_s28f_key(brand)='VOLKSWAGEN' then 'Volkswagen' else min(btrim(brand)) end as name
    from (select brand from public.catalog_mmvs where market='BR'
      union all select brand from public.brand_connector_targets where market='BR'
      union all select canonical_name as brand from public.brand_identities where market='BR' and status='ACTIVE') b
    where nullif(btrim(brand),'') is not null group by public.qa_s28f_key(brand)
  ) select coalesce(jsonb_agg(jsonb_build_object('key',n.key,'name',n.name,
    'lastDiscovery',(select max(updated_at) from public.brand_connector_targets t where public.qa_s28f_key(t.brand)=n.key),
    'lastExecution',(select max(coalesce(completed_at,created_at)) from public.agent_jobs j where public.qa_s28f_key(j.brand)=n.key),
    'pending',(select count(*) from public.agent_jobs j where public.qa_s28f_key(j.brand)=n.key and status in ('QUEUED','RUNNING')),
    'completed',(select count(*) from public.agent_jobs j where public.qa_s28f_key(j.brand)=n.key and status='COMPLETED'),
    'reviews',(
      select count(*) from (
        select 'finding:'||f.id::text as ref
        from public.agent_findings f join public.agent_runs r on r.id=f.run_id
        where f.requires_review and public.qa_s28f_key(r.brand)=n.key
          and not exists(select from public.agent_reviews ar where ar.finding_id=f.id)
          and (not exists(select from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text)
            or exists(select from public.agent_review_cases c where c.source_kind='AGENT_PLATFORM' and c.source_ref=f.id::text and c.status='WAITING'))
        union
        select 'case:'||c.id::text
        from public.agent_review_cases c join public.agent_spec_source_validities sv on sv.source_review_case_id=c.id
        join public.catalog_mmvs m on m.id=sv.mmv_id
        where c.status='WAITING' and public.qa_s28f_key(m.brand)=n.key
      ) pending
    )
  ) order by n.key),'[]'::jsonb) from names n;
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28_edit_brand_control(p_expected bigint, p_actor uuid, p_brand text, p_enabled boolean, p_mode text, p_agents text[])
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; k text:=public.qa_s28f_key(p_brand); cfg jsonb; prior jsonb; v bigint;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_enabled is null or p_mode is null or p_mode not in ('DISABLED','SHADOW','WATCH','SUPERVISED','AUTONOMOUS')
    or p_agents is null or exists(select from unnest(p_agents) a where a is null or public.qa_s28_controlled_agent(a) is distinct from a)
    or not exists(select from jsonb_array_elements(public.qa_s28_flight_brands()) b where b->>'key'=k)
  then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  select jsonb_build_object('enabled',p_enabled,'mode',p_mode,'agents',coalesce(jsonb_object_agg(a,a=any(p_agents)),'{}'::jsonb)) into cfg
    from unnest(array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) a;
  prior:=p.profiles#>array['brandControls',k];
  if prior=cfg then return p.version; end if;
  insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
    values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
      p.profiles||jsonb_build_object('brandControls',coalesce(p.profiles->'brandControls','{}'::jsonb)||jsonb_build_object(k,cfg),
        'operationalChange',jsonb_build_object('previousRevision',p.version,'brand',k,'before',prior,'after',cfg)),
      p_actor,'Flight Control: configuração de marca confirmada na UX') returning version into v;
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_toggle_flight_control(p_expected bigint, p_actor uuid, p_kind text, p_key text, p_enabled boolean)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; cfg jsonb; agents text[]; mode text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
  if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
  if p_enabled is null or p_key is null or p_kind is null then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
  if p_kind='agent' then
    return public.qa_s28_edit_agent_control(p_expected,p_actor,'Flight Control: switch de agente salvo diretamente',p_key,p_enabled);
  elsif p_kind='brand' then
    cfg:=p.profiles#>array['brandControls',public.qa_s28f_key(p_key)];
    select array_agg(a) into agents from unnest(array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']) a
      where cfg#>>array['agents',a]='true';
    -- A previously unconfigured/off-only form is not an invisible second OFF switch.
    if agents is null then agents:=array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE']; end if;
    mode:=coalesce(cfg->>'mode','SUPERVISED');
    if mode in ('DISABLED','SHADOW') then mode:='SUPERVISED'; end if;
    return public.qa_s28_edit_brand_control(p_expected,p_actor,p_key,p_enabled,mode,agents);
  end if;
  raise exception 'COST_POLICY_EDIT_INVALID';
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28_brand_policy_reason(p qa_execution_policy_revisions, p_brand text, p_agent text, p_paid boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare b jsonb:=p.profiles#>array['brandControls',public.qa_s28f_key(p_brand)];
begin
  if p.paused then return 'GLOBAL_PAUSED'; end if;
  if p.mode='DISABLED' then return 'GLOBAL_DISABLED'; end if;
  if p.mode='SHADOW' then return 'SHADOW_PLAN_ONLY'; end if;
  if b is null or b->>'enabled' is distinct from 'true' then return 'BRAND_DISABLED'; end if;
  if b->>'mode' in ('DISABLED','SHADOW') or b->>'mode' is null then return 'BRAND_PLAN_ONLY'; end if;
  if not public.qa_s28_agent_enabled(p.profiles,p_agent) then return 'AGENT_DISABLED'; end if;
  if b#>>array['agents',p_agent] is distinct from 'true' then return 'BRAND_AGENT_DISABLED'; end if;
  if b->>'mode'='WATCH' and p_paid then return 'WATCH_DETERMINISTIC_ONLY'; end if;
  return 'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK';
end $function$;

CREATE OR REPLACE FUNCTION public.qa_s28e_open(p qa_execution_policy_revisions, j agent_jobs)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(p.profiles#>>array['agentSchedules',a,'autoRun']='true',false)
 or exists(select from public.qa_s28e_windows w where w.agent=a and w.brand=public.qa_s28f_key(j.brand)
    and w.scanned_at is not null and now()<w.last_at+interval '1 hour')
 from (select case when j.job_type='SOURCE_MONITOR' then 'BRAND_CONNECTOR' else public.qa_s28_controlled_agent(j.job_type) end a) s
$function$;


-- Exact variant, MY and generation-specific dimensions. Never merge retired versions.
create or replace function public.qa_s28f_candidates() returns setof jsonb
language sql stable set search_path='' as $$
 with cohort(model,my,wb,litres,power,gears,tsi,traction,reference) as (values
  ('Tera',2026,2566,1.0,116,6,'170 TSI',49,'https://www.vwnews.com.br/news/2428'),
  ('Taos',2026,2680,1.4,150,8,'250 TSI',49,'https://www.vwnews.com.br/news/2705'),
  ('Tiguan',2026,2792,2.0,272,8,'350 TSI',896,'https://www.vwnews.com.br/news/2798'),
  ('Nivus',2027,2566,1.0,128,6,'200 TSI',49,null),
  ('Nivus',2027,2566,1.4,150,6,'250 TSI',49,null)
 ), latest as (
  select r.id from public.agent_runs r where r.market='BR' and public.qa_s28f_key(r.brand)='VOLKSWAGEN'
    and r.status='COMPLETED' and r.agent_type='MMV_DISCOVERY' and r.run_mode='dry-run'
  order by r.created_at desc,r.id limit 1
 ), verified as (
  select p.id,p.model,p.version,p.model_year,p.production_year,c.litres,c.tsi,c.reference,
    f.id finding,f.fingerprint,x.sc->>'officialVersionLabel' label,ev.sources,
    count(*) over(partition by p.id) matches,
    count(*) over(partition by p.model,x.sc->>'officialVersionLabel') products
  from public.products p join cohort c on c.model=p.model and c.my=p.model_year
  join public.agent_findings f on f.run_id=(select id from latest) and f.finding_type='MMV_MATCHED'
    and not f.requires_review and f.subject->>'model'=p.model
    and public.qa_s28f_key(f.subject->>'brand')='VOLKSWAGEN'
    and jsonb_array_length(f.subject->'canonicalMmv')=1
    and f.subject#>>'{canonicalMmv,0,canonicalVersionLabel}'=p.version
    and f.subject#>>'{canonicalMmv,0,model}'=p.model
    and public.qa_s28f_key(f.subject#>>'{canonicalMmv,0,brand}')='VOLKSWAGEN'
  cross join lateral (select f.payload->'structuredCandidate' sc) x
  cross join lateral (select jsonb_agg(jsonb_build_array(e.id,e.source_url,e.evidence_fingerprint) order by e.id) sources
    from public.agent_evidence e where e.finding_id=f.id and e.source_url like 'https://www.vw.com.br/%'
      and nullif(btrim(e.excerpt),'') is not null) ev
  where p.is_active and p.production_year=2026 and public.qa_s28f_key(p.brand)='VOLKSWAGEN'
    and ev.sources is not null and x.sc->>'model'=p.model and x.sc->>'bodyStyle'='SUV' and x.sc->>'propulsion'='ICE'
    and x.sc->>'powertrainLabel'=c.tsi and x.sc->>'transmission' in ('Automático','Automática de '||c.gears||' velocidades')
    and p.version=(x.sc->>'trim')||' '||c.litres::text||' TGDI AT'
    and x.sc->>'officialVersionLabel'=f.subject->>'officialVersionLabel'
    and coalesce(x.sc->>'modelYear',p.model_year::text)=p.model_year::text
    and coalesce(x.sc->>'productionYear',p.production_year::text)=p.production_year::text
    and coalesce((x.sc->>'engineDisplacement')::numeric,c.litres)=c.litres
    and not exists(select from public.agent_reviews where finding_id=f.id and decision<>'ACCEPT')
    and not exists(select from public.products q where q.id<>p.id and q.is_active and q.model=p.model and q.version=p.version
       and q.model_year=p.model_year and public.qa_s28f_key(q.brand)='VOLKSWAGEN')
    and (select count(*)=6 and count(distinct s.equipment_id)=6 and bool_and(coalesce(case s.equipment_id
       when 4 then s.value=c.wb when 17 then s.value=c.litres when 24 then s.value=c.power when 33 then s.value=c.gears
       else s.is_present end,false)) from public.product_specs s where s.product_id=p.id and s.equipment_id in (4,17,20,24,33,c.traction))
 )
 select to_jsonb(v)||jsonb_build_object('identity',array_to_json(array['mmv-current:v2','volkswagen',lower(model),lower(label),null])::text)
 from verified v where matches=1 and products=1
$$;
revoke all on function public.qa_s28f_candidates() from public,anon,authenticated;


-- Immutable source receipts for deterministic reuse. No fallback to a paid path.
create or replace function public.qa_s28f_evidence(stage text) returns jsonb
language plpgsql stable set search_path='' as $$
declare doc jsonb; parent uuid;
begin
 if stage='BRAND_CONNECTOR' then
  select jsonb_build_object('identity',i.id,'alias',a.id,'legal',a.source_url,
   'connector',c.id,'fingerprint',c.fingerprint,'sources',c.source_entries)
   into doc from public.brand_identities i join public.brand_aliases a on a.brand_identity_id=i.id
   join public.brand_connector_targets t on t.brand_identity_id=i.id and t.enabled and t.market='BR'
   join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
   where i.canonical_name='Volkswagen' and i.market='BR' and i.status='ACTIVE'
   and a.status='CONFIRMED' and a.market='BR' and a.alias_key='vw'
   and exists(select from jsonb_array_elements(c.source_entries) e where e->>'type'='CONFIGURATOR'
     and e->>'url' like 'https://www.vw.com.br/%') order by c.version desc limit 1;
  return doc;
 end if;
 if stage='MMV_DISCOVERY' then
  select r.id into parent from public.agent_runs r where r.agent_type='BRAND_CONNECTOR'
    and r.provider='vw-catalog-evidence' and r.status='COMPLETED' and r.brand='Volkswagen'
    and r.input->'evidence'=public.qa_s28f_evidence('BRAND_CONNECTOR') order by r.created_at desc limit 1;
  if parent is null then return null;end if;
  select jsonb_agg(v order by v->>'id') into doc from public.qa_s28f_candidates() v;
  if doc is not null then return jsonb_build_object('parent',parent,'items',doc);end if;
  return null;
 end if;
 -- Use dated product evidence only after an actual FIPE attempt and the existing review checks.
 with linked as (
   select p.id,p.model_year,p.production_year,m.id mmv,m.source_finding_id finding,
     public.qa_s28b_fipe_proposal(m.id) fp
   from public.products p join public.catalog_mmvs m on m.id=p.mmv_id
   join public.qa_s28f_candidates() v on v->>'id'=p.id::text and m.identity_key=v->>'identity'
    and m.source_finding_id::text=v->>'finding'
   where m.market='BR' and m.brand='Volkswagen' and m.status='ACTIVE' and p.is_active
 ), inputs as (
  select l.*,case stage
   when 'PRODUCT_YEAR' then (select to_jsonb(j.run_id) from public.agent_jobs j join public.agent_runs r on r.id=j.run_id
    where j.status='COMPLETED' and j.job_type='FIPE_DISCOVERY' and j.input->>'mmvId'=l.mmv::text
    and r.status='COMPLETED' and r.provider='parallelum-v2' and (r.summary->>'requests')::int>0
    and j.completed_at>now()-interval '30 days' order by j.completed_at desc limit 1)
   when 'SPEC_INTELLIGENCE' then (select jsonb_build_object('values',count(*),'hash',md5(string_agg(s::text,'' order by s.id)))
    from public.product_specs s where s.product_id=l.id and (s.is_present is not null or s.value is not null)
    having count(*)>0 and count(*)=count(distinct s.equipment_id))
   when 'PRICE_INTELLIGENCE' then (select jsonb_agg(to_jsonb(pp) order by pp.id) from public.product_public_prices pp
    where pp.product_id=l.id and pp.status='published' and pp.currency_code='BRL' and pp.amount>0
    and pp.starts_on<=current_date and (pp.ends_on is null or pp.ends_on>=current_date)
    and exists(select from public.vw_current_product_public_prices vp where vp.product_id=l.id))
   end receipt
  from linked l where l.fp->>'reviewBlocked'='false' and
   case when stage='PRODUCT_YEAR' then
    (public.qa_s28b_stage_proposal('PRODUCT_YEAR','Volkswagen',l.fp->'target',null)->>'eligibility')='true'
   else exists(select from public.catalog_mmv_model_years y where y.mmv_id=l.mmv and y.model_year=l.model_year and y.status='ACTIVE') end
 )
 select jsonb_agg(to_jsonb(i)-'fp' order by i.id) into doc from inputs i where receipt is not null;
 if doc is not null then return jsonb_build_object('items',doc);end if;
 return null;
end $$;
revoke all on function public.qa_s28f_evidence(text) from public,anon,authenticated;

create or replace function public.qa_s28f_input(stage text) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('provider','vw-catalog-evidence','s28Planner',jsonb_build_object(
 'origin','S28F_CATALOG','priority','P2','maximumProviderCalls',0,'maximumUsd',0,
 'scopeKey',encode(sha256(convert_to('BR:VOLKSWAGEN:'||stage||':'||e::text,'UTF8')),'hex')))
 from (select public.qa_s28f_evidence(stage) e) s where e is not null
$$;
revoke all on function public.qa_s28f_input(text) from public,anon,authenticated;

create or replace function public.qa_s28f_allowed(p public.qa_execution_policy_revisions,j public.agent_jobs)
returns boolean language sql stable set search_path='' as $$
 select coalesce(j.market='BR' and j.brand='Volkswagen' and p.mode='SUPERVISED' and not p.paused
   and p.global_slots=1 and p.brand_slots=1 and not public.qa_s28_fipe_batch_open(p)
   and p.profiles#>>'{priceBatch,status}' is distinct from 'OPEN'
   and j.job_type in ('BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE')
   and public.qa_s28_brand_policy_reason(p,j.brand,j.job_type,false)='ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK'
   and public.qa_s28e_open(p,j)
   and exists(select from public.qa_budget_policy where singleton and not enabled)
   and not exists(select from public.agent_spend_reservations where job_id=j.id)
   and not exists(select from public.agent_jobs other where other.status='RUNNING' and other.id<>j.id)
   and j.input=public.qa_s28f_input(j.job_type),false)
$$;
revoke all on function public.qa_s28f_allowed(public.qa_execution_policy_revisions,public.agent_jobs) from public,anon,authenticated;

create or replace function public.qa_s28f_plan(p public.qa_execution_policy_revisions)
returns void language plpgsql set search_path='' as $$
declare j public.agent_jobs; stage text;
begin
 if p.mode<>'SUPERVISED' or p.paused or p.profiles#>>'{brandControls,VOLKSWAGEN,enabled}' is distinct from 'true'
    or exists(select from public.agent_jobs where status in ('RUNNING','QUEUED')) then return;end if;
 foreach stage in array array['BRAND_CONNECTOR','MMV_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
  if public.qa_s28_brand_policy_reason(p,'Volkswagen',stage,false)<>'ELIGIBLE_FOR_DEPENDENCY_AND_FINANCIAL_CHECK' then continue;end if;
  j.id:=gen_random_uuid();j.brand:='Volkswagen';j.job_type:=stage;j.market:='BR';j.status:='QUEUED';
  if not public.qa_s28e_open(p,j) then continue;end if;
  j.input:=public.qa_s28f_input(stage);
  if j.input is null or exists(select from public.agent_jobs old where old.job_type=stage
    and old.input#>>'{s28Planner,scopeKey}'=j.input#>>'{s28Planner,scopeKey}') then continue;end if;
  if public.qa_s28f_allowed(p,j) then
    insert into public.agent_jobs(id,brand,market,job_type,status,input,created_by) values(j.id,j.brand,j.market,stage,j.status,j.input,p.actor_id);
    return;
  end if;
 end loop;
end $$;
revoke all on function public.qa_s28f_plan(public.qa_execution_policy_revisions) from public,anon,authenticated;


-- Preserve batch, slot and financial admission for every other provider.
do $patch$
declare src text; anchor text;
begin
 src:=pg_get_functiondef('public.qa_s28_job_start_allowed(public.qa_execution_policy_revisions,public.agent_jobs)'::regprocedure);
 anchor:='select coalesce((not exists(select from public.agent_jobs running';
 if strpos(src,anchor)=0 or strpos(src,'qa_s28f_allowed')>0 then raise exception 'ADMISSION_DRIFT';end if;
 src:=replace(src,anchor,$code$select case when j.input->>'provider'='vw-catalog-evidence'
     then public.qa_s28f_allowed(p,j) else (select coalesce((not exists(select from public.agent_jobs running$code$);
 src:=replace(src,'else true end),false)','else true end),false)) end');
 execute src;
 src:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 anchor:='if checkpoint is not null and not exists(select from public.agent_jobs where updated_at>=now()) then';
 if strpos(src,anchor)=0 or strpos(src,'qa_s28f_plan')>0 then raise exception 'CLAIM_DRIFT';end if;
 execute replace(src,anchor,'perform public.qa_s28f_plan(p);'||chr(10)||'  '||anchor);
end $patch$;


-- Commit domain updates, evidence, and the job acknowledgement together.
create or replace function public.qa_s28f_execute(p_job uuid,p_claimed timestamptz)
returns uuid language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs; p public.qa_execution_policy_revisions; e jsonb; item jsonb;
 rid uuid:=gen_random_uuid(); mid uuid; result jsonb:='[]'; pid bigint;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into strict j from public.agent_jobs where id=p_job and status='RUNNING' and claimed_at=p_claimed
  and input->>'provider'='vw-catalog-evidence' for update;
 if public.qa_s28f_allowed(p,j) is not true then raise exception 'STALE_VW_EVIDENCE';end if;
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
  else
   mid:=(item->>'mmv')::uuid;
   if j.job_type='PRODUCT_YEAR' then
    insert into public.catalog_mmv_model_years(mmv_id,production_year,model_year,status,source_finding_id,last_confirmed_finding_id,created_by)
     select mid,q.production_year,q.model_year,'ACTIVE',(item->>'finding')::uuid,(item->>'finding')::uuid,j.created_by
      from public.products q where q.id=pid and q.mmv_id=mid and q.is_active and q.model_year=(item->>'model_year')::int
      and q.production_year=(item->>'production_year')::int
      and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=mid and y.model_year=q.model_year)
     on conflict do nothing;
    if not found then continue;end if;
   end if;
  end if;
  result:=result||jsonb_build_array(jsonb_build_object('productId',pid,'mmvId',mid));
 end loop;
 insert into public.agent_runs(id,agent_type,status,market,brand,provider,run_mode,schema_version,started_at,completed_at,input,summary,created_by)
 values(rid,j.job_type,'COMPLETED','BR',j.brand,'vw-catalog-evidence','DETERMINISTIC_CATALOG_REUSE','S28F-1',
  j.claimed_at,clock_timestamp(),jsonb_build_object('jobId',j.id,'evidence',e),
  jsonb_build_object('products',result,'aiCalls',0,'estimatedCostUsd',0,'officialSources',jsonb_array_length(e->'sources')),j.created_by);
 perform public.complete_agent_job(j.id,rid);
 return rid;
end $$;
revoke all on function public.qa_s28f_execute(uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.qa_s28f_execute(uuid,timestamptz) to service_role;
