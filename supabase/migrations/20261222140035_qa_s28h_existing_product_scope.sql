create or replace function public.qa_s28h_gap(p public.qa_execution_policy_revisions,pr public.products,stage text,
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
end $$;
-- The checkpoint is independent of source monitor timing and external content hashes.
create or replace function public.qa_s28h_hour(p public.qa_execution_policy_revisions)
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
  if not found then
    anchor:='BRAND_CONNECTOR';
    insert into public.qa_s28e_windows(agent,brand) values(anchor,b) on conflict do nothing;
  end if;
  if (previous->>'hour')::timestamptz>=slot then continue;end if;
  begin
   select coalesce(jsonb_agg(jsonb_build_object('mmv',m.id,'stage',
    case when nullif(btrim(m.official_version_label),'') is null then 'MMV_DISCOVERY'
      when not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=m.id and status='CONFIRMED')
      then 'FIPE_DISCOVERY' when y.model_year is null then 'PRODUCT_YEAR'
      when prod.id is null then 'PRODUCT_REQUIRED' else 'RESOLVED' end,
    'year',y.model_year,'product',prod.id,'destination',case when prod.id is not null then 'CHECK_PRODUCT' when public.qa_s28b_fipe_proposal(m.id)->>'reviewBlocked'='true' then 'AWAITING_REVIEW' when y.model_year is not null then 'AWAITING_PRODUCT_IDENTITY' else 'BRAND_PLANNER' end) order by m.id,y.model_year,prod.id),'[]') into gaps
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
end $$;
