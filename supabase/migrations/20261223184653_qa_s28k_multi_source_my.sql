do $patch$
declare src text:=pg_get_functiondef('public.qa_s28b_fipe_proposal(uuid)'::regprocedure);
begin
 if strpos(src,$old$  select jsonb_build_object($old$)=0 then raise exception 'DRIFT qa_s28b_fipe_proposal(uuid)';end if;
 src:=replace(src,$old$  select jsonb_build_object($old$,$new$  with original as (select jsonb_build_object($new$);
 if strpos(src,$old$  from public.catalog_mmvs m$old$)=0 then raise exception 'DRIFT qa_s28b_fipe_proposal(uuid)';end if;
 src:=replace(src,$old$  from public.catalog_mmvs m$old$,$new$  as proposal from public.catalog_mmvs m$new$);
 if strpos(src,$old$  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';$old$)=0 then raise exception 'DRIFT qa_s28b_fipe_proposal(uuid)';end if;
 src:=replace(src,$old$  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE';$old$,$new$  where m.id=p_mmv and m.market='BR' and m.status='ACTIVE')
  select case when slot is null then proposal else proposal||jsonb_build_object(
    'baseEvidenceVersion',proposal->>'evidenceVersion','fipeWindow',slot,
    'evidenceVersion',md5((proposal->>'evidenceVersion')||':'||extract(epoch from slot)::text))
    end from original
  left join lateral (
    select w.last_at slot from public.qa_s28e_windows w
    where w.brand=public.qa_s28f_key(proposal->>'brand') and w.agent='FIPE_DISCOVERY'
     and w.scanned_at is not null and w.last_at<=now()
     and proposal->>'eligibility'='ELIGIBLE' and proposal->>'reviewBlocked'='false'
     and not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=p_mmv and status='CONFIRMED')
     and not exists(select from public.agent_fipe_mapping_candidates where mmv_id=p_mmv and decision in ('PENDING','DEFER'))
     and exists(select from public.agent_jobs j join public.agent_runs ar on ar.id=j.run_id
       where j.job_type='FIPE_DISCOVERY' and j.status='COMPLETED' and j.market='BR'
        and j.input->>'mmvId'=p_mmv::text and j.completed_at<w.last_at
        and ar.status='COMPLETED' and ar.provider='parallelum-v2' and ar.summary->>'candidatesObserved'='0'
        and ar.summary->>'requests' ~ '^[1-9][0-9]*$')
    limit 1) checkpoint on true;$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
begin
 if strpos(src,$old$recent.completed_at>now()-interval '30 days'$old$)=0 then raise exception 'DRIFT claim_next_agent_job()';end if;
 src:=replace(src,$old$recent.completed_at>now()-interval '30 days'$old$,$new$recent.completed_at>=coalesce((fp.receipt->>'fipeWindow')::timestamptz,now()-interval '30 days')$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)'::regprocedure);
begin
 if strpos(src,$old$and j.completed_at>now()-interval '30 days'$old$)=0 then raise exception 'DRIFT qa_s28b_materialize_work(bigint,jsonb,uuid,boolean)';end if;
 src:=replace(src,$old$and j.completed_at>now()-interval '30 days'$old$,$new$and j.completed_at>=coalesce((scope->>'fipeWindow')::timestamptz,now()-interval '30 days')$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28b_stage_proposal(text,text,jsonb,uuid)'::regprocedure);
begin
 if strpos(src,$old$    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));$old$)=0 then raise exception 'DRIFT qa_s28b_stage_proposal(text,text,jsonb,uuid)';end if;
 src:=replace(src,$old$    evidence:=jsonb_build_array(canonical->'evidenceVersion',receipt,public.qa_s28b_my_reuse_snapshot(mmv));$old$,$new$    -- Repeated negative FIPE probes must not reopen the same official MY finding.
    if canonical ? 'fipeWindow' and receipt#>>'{3,candidatesObserved}'='0' then
      select jsonb_build_array(j.id,j.completed_at,ar.id,ar.summary) into receipt
       from public.agent_jobs j join public.agent_runs ar on ar.id=j.run_id
       where j.job_type='FIPE_DISCOVERY' and j.status='COMPLETED' and j.market='BR'
       and j.input->>'mmvId'=mmv::text and ar.status='COMPLETED' and ar.provider='parallelum-v2'
       and ar.summary->>'candidatesObserved'='0' and ar.summary->>'requests' ~ '^[1-9][0-9]*$'
       order by j.completed_at,j.id limit 1;
    end if;
    evidence:=jsonb_build_array(coalesce(canonical->'baseEvidenceVersion',canonical->'evidenceVersion'),receipt,public.qa_s28b_my_reuse_snapshot(mmv));$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28e_checkpoint(public.qa_execution_policy_revisions)'::regprocedure);
begin
 if strpos(src,$old$select md5(jsonb_build_array(p.version,$old$)=0 then raise exception 'DRIFT qa_s28e_checkpoint(public.qa_execution_policy_revisions)';end if;
 src:=replace(src,$old$select md5(jsonb_build_array(p.version,$old$,$new$select md5(jsonb_build_array('28K.2',p.version,
  (select max(confirmed_at) from public.agent_source_change_events where confirmation_status='CONFIRMED'),$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_dispatch_fipe_my(text,uuid,boolean)'::regprocedure);
begin
 if strpos(src,$old$and j.completed_at>now()-interval '30 days'$old$)=0 then raise exception 'DRIFT qa_dispatch_fipe_my(text,uuid,boolean)';end if;
 src:=replace(src,$old$and j.completed_at>now()-interval '30 days'$old$,$new$and j.completed_at>=coalesce((public.qa_s28b_fipe_proposal(v_target.id)->>'fipeWindow')::timestamptz,now()-interval '30 days')$new$);
 execute src;
end $patch$;
-- Reuse the approved-domain and confirmation checks, expanding only MY's allowed documents.
CREATE OR REPLACE FUNCTION public.qa_s28k_sources(b text, a text)
 RETURNS SETOF public.agent_source_snapshots
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with urls as (
  select distinct entry->>'url' url from public.brand_connector_targets t
  join public.brand_connectors c on c.target_id=t.id and c.status='ACTIVE'
  cross join lateral jsonb_array_elements(c.source_entries) entry
  where t.enabled and t.market='BR' and public.qa_s28f_key(t.brand)=b and (entry->>'type'='MODEL_PAGE' or (a='PRODUCT_YEAR' and entry->>'type' in ('TECHNICAL_SHEET','OTHER_OFFICIAL','MEDIA_CENTER','PRICE_LIST','CONFIGURATOR')))
   and exists(select from unnest(c.allowed_domains) d where lower(split_part(entry->>'url','/',3))=lower(d)
      or right(lower(split_part(entry->>'url','/',3)),length(d)+1)='.'||lower(d))
 )
 select s.* from urls u cross join lateral (
  select * from public.agent_source_snapshots x where x.market='BR' and public.qa_s28f_key(x.brand)=b
   and x.source_url=u.url and x.source_url like 'https://%' order by observed_at desc,id desc limit 1
 ) s where s.http_status=200 and s.content_sha256 ~ '^[a-f0-9]{64}$' and s.semantic_document->>'revision'='28G.1'
 and not exists(select from public.agent_source_change_events ev where ev.current_snapshot_id=s.id
  and ev.confirmation_status is distinct from 'CONFIRMED')
 order by s.source_url
$function$
;
revoke all on function public.qa_s28k_sources(text,text) from public,anon,authenticated;
grant execute on function public.qa_s28k_sources(text,text) to service_role;
create or replace function public.qa_s28j_sources(b text) returns setof public.agent_source_snapshots
language sql stable set search_path='' as $$select * from public.qa_s28k_sources(b,'BRAND_CONNECTOR')$$;

-- Only literal, unique identity headings. Campaign and production dates are not model years.
create function public.qa_s28k_heading(body text, model text, trim_name text)
returns jsonb language sql immutable strict set search_path='' as $$
 with identity_label as (select lower(model||' '||trim_name) label),
 occurrence as (select label,strpos(lower(body),label) pos from identity_label),
 matched as (select label,pos,regexp_match(substr(body,pos+length(label),70),
  '^[ ,:–-]*(ano[ -]?modelo|MY|linha modelo|linha)[ :–-]+(20[0-9]{2})(?![0-9]| */ *[0-9]| *- *[0-9]| *ou +[0-9])','i') m
  from occurrence where pos>0 and length(trim_name)>0 and (pos=1 or substr(body,pos-1,1) !~ '[[:alnum:]]')
   and strpos(lower(substr(body,pos+length(label))),label)=0
   and substr(body,greatest(1,pos-30),least(30,pos-1)) !~* '(usado|seminovo|opcional|exemplo)')
 select jsonb_build_object('model',model,'version',trim_name,'locator','text:'||pos,
   'excerpt',substr(body,pos,length(label)+strpos(substr(body,pos+length(label)),m[2])+3),
   'modelYear',case when m[1] ~* '^ano' then m[2]::int end,'year',m[2]::int)
 from matched where m is not null
$$;
revoke all on function public.qa_s28k_heading(text,text,text) from public,anon,authenticated;
grant execute on function public.qa_s28k_heading(text,text,text) to service_role;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28b_my_reuse_snapshot(uuid)'::regprocedure);
begin
 if strpos(src,$old$coalesce(classified.sources,'[]'::jsonb)$old$)=0 then raise exception 'DRIFT qa_s28b_my_reuse_snapshot(uuid)';end if;
 src:=replace(src,$old$coalesce(classified.sources,'[]'::jsonb)$old$,$new$coalesce(classified.sources,'[]'::jsonb)||coalesce(literal.sources,'[]'::jsonb)$new$);
 if strpos(src,$old$  ) classified on true$old$)=0 then raise exception 'DRIFT qa_s28b_my_reuse_snapshot(uuid)';end if;
 src:=replace(src,$old$  ) classified on true$old$,$new$  ) classified on true
  left join lateral (
   select case when count(distinct opt->>'year')=1 then jsonb_agg(jsonb_build_object(
    'findingId',f.id,'runId',f.run_id,'candidate',jsonb_build_object('brand',m.brand,'model',m.model,
     'officialVersionLabel',m.official_version_label,'modelYear',opt->'year','resolvedMmvId',m.id),
    'evidence',jsonb_build_array(jsonb_build_object('url',s.source_url,'title','Ano-modelo oficial',
      'excerpt',opt->>'excerpt','sourceKind','MANUFACTURER','evidenceType','OTHER_OFFICIAL')))
     order by s.source_url) end sources
   from public.qa_s28k_sources(public.qa_s28f_key(m.brand),'PRODUCT_YEAR') s
   join public.agent_findings f on f.id=m.source_finding_id
   cross join lateral public.qa_s28k_heading(regexp_replace(s.semantic_document->>'text','[[:space:]]+',' ','g'),m.model,m.official_version_label) opt
   where opt->>'modelYear' is not null and (opt->>'year')::int between 2001 and extract(year from now())+1
    and not exists(select from public.catalog_mmv_fipe_mappings a join public.agent_fipe_valuation_history h on h.fipe_code=a.fipe_code
     where a.mmv_id=m.id and a.status='CONFIRMED' and h.model_year between 2001 and 2100)
    and not exists(select from public.agent_fipe_model_year_candidates c where c.mmv_id=m.id and c.model_year::text=opt->>'year')
    and not exists(select from public.catalog_mmv_model_years y where y.mmv_id=m.id and y.model_year::text=opt->>'year')
  ) literal on true$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28j_candidates(text,text)'::regprocedure);
begin
 if strpos(src,$old$from public.qa_s28j_sources(b) s$old$)=0 then raise exception 'DRIFT qa_s28j_candidates(text,text)';end if;
 src:=replace(src,$old$from public.qa_s28j_sources(b) s$old$,$new$from public.qa_s28k_sources(b,a) s$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28j_options(text,text,jsonb,text)'::regprocedure);
begin
 if strpos(src,$old$  for v in select value from jsonb_array_elements(doc->'vehicles') loop$old$)=0 then raise exception 'DRIFT qa_s28j_options(text,text,jsonb,text)';end if;
 src:=replace(src,$old$  for v in select value from jsonb_array_elements(doc->'vehicles') loop$old$,$new$  for v in select value from jsonb_array_elements(doc->'vehicles')
   union select o from public.catalog_mmvs cm
    cross join lateral public.qa_s28k_heading(regexp_replace(body,'[[:space:]]+',' ','g'),cm.model,cm.official_version_label) o
    where cm.market='BR' and cm.status='ACTIVE' and public.qa_s28f_key(cm.brand)=b and o is not null
  loop$new$);
 if strpos(src,$old$    or not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=m.id and status='CONFIRMED'
     and not public.qa_s28g_niro_variant_conflict(m.id,fipe_code)) then continue;end if;$old$)=0 then raise exception 'DRIFT qa_s28j_options(text,text,jsonb,text)';end if;
 src:=replace(src,$old$    or not exists(select from public.catalog_mmv_fipe_mappings where mmv_id=m.id and status='CONFIRMED'
     and not public.qa_s28g_niro_variant_conflict(m.id,fipe_code)) then continue;end if;$old$,$new$    or exists(select from public.catalog_mmv_fipe_mappings a join public.agent_fipe_valuation_history h on h.fipe_code=a.fipe_code
      where a.mmv_id=m.id and a.status='CONFIRMED' and h.model_year between 2001 and 2100)
    or not exists(select from public.agent_jobs probe join public.agent_runs ar on ar.id=probe.run_id
      where probe.job_type='FIPE_DISCOVERY' and probe.status='COMPLETED' and probe.input->>'mmvId'=m.id::text
       and ar.status='COMPLETED' and ar.provider='parallelum-v2' and ar.summary->>'requests' ~ '^[1-9][0-9]*$')
    then continue;end if;$new$);
 if strpos(src,$old$decision in ('PENDING','REJECT')$old$)=0 then raise exception 'DRIFT qa_s28j_options(text,text,jsonb,text)';end if;
 src:=replace(src,$old$decision in ('PENDING','REJECT')$old$,$new$decision in ('PENDING','REJECT','DEFER')$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28j_result(public.agent_jobs,uuid,text)'::regprocedure);
begin
 if strpos(src,$old$values(gen_random_uuid(),f,'MODEL_PAGE',s.source_url$old$)=0 then raise exception 'DRIFT qa_s28j_result(public.agent_jobs,uuid,text)';end if;
 src:=replace(src,$old$values(gen_random_uuid(),f,'MODEL_PAGE',s.source_url$old$,$new$values(gen_random_uuid(),f,s.source_type,s.source_url$new$);
 execute src;
end $patch$;
do $patch$
declare src text:=pg_get_functiondef('public.qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)'::regprocedure);
begin
 if strpos(src,$old$ then return '{"state":"FIPE_REQUIRED"}';end if;$old$)=0 then raise exception 'DRIFT qa_s28h_gap(public.qa_execution_policy_revisions,public.products,text,jsonb,jsonb)';end if;
 src:=replace(src,$old$ then return '{"state":"FIPE_REQUIRED"}';end if;$old$,$new$ and not exists(select from public.catalog_mmv_model_years y join public.agent_findings f on f.id=y.source_finding_id
    join public.agent_runs r on r.id=f.run_id join public.agent_reviews d on d.finding_id=f.id and d.decision='ACCEPT'
    where y.mmv_id=pr.mmv_id and y.status='ACTIVE' and y.model_year=pr.model_year and r.agent_type='PRODUCT_YEAR'
     and f.finding_type='NEW_PRODUCT_YEAR' and f.proposal->>'mmvId'=pr.mmv_id::text
     and f.proposal->>'modelYear'=pr.model_year::text and exists(select from public.agent_evidence e where e.finding_id=f.id and e.source_url like 'https://%')
     and not exists(select from public.agent_reviews newer where newer.finding_id=f.id and (newer.created_at,newer.id)>(d.created_at,d.id)))
 then return '{"state":"FIPE_REQUIRED"}';end if;$new$);
 execute src;
end $patch$;
